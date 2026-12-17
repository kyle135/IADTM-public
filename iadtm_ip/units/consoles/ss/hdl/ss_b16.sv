//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_b16.sv
//  Module:      ss_b16
//  Description:
//      A B-bus cycle (32 bits, byte enables, big-endian lanes: i_be[3] is the byte at
//      offset 0, on i_wdat[31:24]) onto a 16-bit memory port, for the memories that sit
//      behind a B-bus device (sound RAM behind ss_scsp, VDP1 VRAM and framebuffers
//      behind ss_vdp1). Saturn Gate 3 step 5 (doc/SS_GATE3.md): the BIOS writes and
//      reads back sound RAM, so these memories must keep what is written before their
//      devices work.
//
//      One memory cycle per half that has a byte enabled: the even half (offset 0,
//      i_be[3:2], lanes 31-16) first, then the odd half (offset 2, i_be[1:0], lanes
//      15-0). o_mem_be[1] is the even byte of the half (bits 15-8). The memory holds
//      each cycle until i_mem_ready; o_ready rises the clock after the last one and
//      stays while i_req does. The requester drops i_req for at least one clock between
//      cycles (ss_cbus's o_req is registered), which ends the cycle here.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_b16
#(  parameter int AW = 19                       // Memory port byte address width
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    // The B-bus side
    input  wire           i_req,                // Cycle request (held until o_ready)
    input  wire  [AW-1:0] i_adr,                // Byte address (bits 1-0 ignored)
    input  wire           i_we,
    input  wire  [3:0]    i_be,
    input  wire  [31:0]   i_wdat,
    output logic          o_ready,
    output logic [31:0]   o_rdat,
    // The memory port
    output logic          o_mem_req,
    output logic [AW-1:0] o_mem_adr,
    output logic          o_mem_we,
    output logic [1:0]    o_mem_be,
    output logic [15:0]   o_mem_wdat,
    input  wire           i_mem_ready,
    input  wire  [15:0]   i_mem_rdat
);
    logic        r_odd;                         // the even half is done
    logic        r_fin;                         // every half is done
    logic [15:0] r_even, r_oddd;

    wire w_even = |i_be[3:2];
    wire w_oddn = |i_be[1:0];
    wire w_on_odd = r_odd || !w_even;           // the half being done now

    assign o_mem_req  = i_req && !r_fin && |i_be;
    assign o_mem_adr  = {i_adr[AW-1:2], w_on_odd, 1'b0};
    assign o_mem_we   = i_we;
    assign o_mem_be   = w_on_odd ? i_be[1:0] : i_be[3:2];
    assign o_mem_wdat = w_on_odd ? i_wdat[15:0] : i_wdat[31:16];
    assign o_ready    = r_fin;
    assign o_rdat     = {r_even, r_oddd};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n || !i_req) begin
            r_odd <= 1'b0;
            r_fin <= 1'b0;
            if (!i_rst_n) begin r_even <= '0; r_oddd <= '0; end
        end else if (o_mem_req && i_mem_ready) begin
            if (!w_on_odd) begin
                r_even <= i_mem_rdat;
                if (w_oddn) r_odd <= 1'b1;
                else        r_fin <= 1'b1;
            end else begin
                r_oddd <= i_mem_rdat;
                r_fin  <= 1'b1;
            end
        end else if (i_be == 4'b0000)           // nothing enabled: done at once
            r_fin <= 1'b1;
    end

    wire unused = &{1'b0, i_adr[1:0]};
endmodule
`default_nettype wire
