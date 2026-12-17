//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_ddr_arb.sv
//  Module:      ss_ddr_arb
//  Description:
//      Three memory ports onto ss_ddr's one: ss's C-bus memory port, sound RAM (ss's
//      o_smem_*, from ss_scsp) and VDP1's VRAM and framebuffers (ss's o_v1mem_*, from
//      ss_vdp1). With it, all the Saturn's large memories live in one external DDR
//      behind one AXI master.
//
//      A 16-bit cycle becomes a C-bus cycle on the longword that holds it: region
//      SS_RGN_SNDRAM (sound) or SS_RGN_VDP1_VRAM (VDP1, its whole 1 MB address as the
//      offset), the halfword's byte enables on lanes 31-16 (address bit 1 = 0) or
//      15-0 (bit 1 = 1), the write data on both halves, the read data from the same
//      half. ss_ddr keeps each byte at its address, so the memories keep the Saturn's
//      byte order.
//
//      One cycle at a time, round robin: when ss_ddr is free, the first requester after
//      the last one served (C-bus, sound, VDP1, in that ring) goes straight through on
//      the same clock, so a lone C-bus cycle takes exactly as long as without the
//      arbiter. The owner is kept until ss_ddr's ready, which goes to the owner only.
//      Every requester holds its cycle until its ready and drops or changes it on the
//      next clock, which is ss_ddr's S_DONE, so a cycle is never taken twice.
//      A 16-bit cycle between the reads of a C-bus line fill empties ss_ddr's line
//      buffer; the fill's next read then reads the line again (slower, never wrong).
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_ddr_arb
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // ss's C-bus memory port                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_c_req,
    input  wire  [4:0]    i_c_rgn,
    input  wire  [19:0]   i_c_ofs,
    input  wire           i_c_we,
    input  wire  [3:0]    i_c_be,
    input  wire  [31:0]   i_c_wdat,
    input  wire           i_c_burst,
    output logic          o_c_ready,
    output logic [31:0]   o_c_rdat,
    //------------------------------------------//---------------------------------------
    // Sound RAM port (16 bits)                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_req,
    input  wire  [18:0]   i_s_adr,              // Byte address (bit 0 is 0)
    input  wire           i_s_we,
    input  wire  [1:0]    i_s_be,               // [1] = bits 15-8, the even byte
    input  wire  [15:0]   i_s_wdat,
    output logic          o_s_ready,
    output logic [15:0]   o_s_rdat,
    //------------------------------------------//---------------------------------------
    // VDP1 memory port (16 bits)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_v_req,
    input  wire  [19:0]   i_v_adr,              // Byte address (bit 0 is 0)
    input  wire           i_v_we,
    input  wire  [1:0]    i_v_be,
    input  wire  [15:0]   i_v_wdat,
    output logic          o_v_ready,
    output logic [15:0]   o_v_rdat,
    //------------------------------------------//---------------------------------------
    // To ss_ddr                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,
    output logic [4:0]    o_rgn,
    output logic [19:0]   o_ofs,
    output logic          o_we,
    output logic [3:0]    o_be,
    output logic [31:0]   o_wdat,
    output logic          o_burst,
    input  wire           i_ready,
    input  wire  [31:0]   i_rdat
);
    `include "ss_defs.svh"

    localparam logic [1:0] P_C = 2'd0, P_S = 2'd1, P_V = 2'd2;

    logic       r_busy;                         // a cycle is in ss_ddr
    logic [1:0] r_own;                          // its owner
    logic [1:0] r_last;                         // the last one granted

    // The round robin: the first requester after r_last
    logic       w_any;
    logic [1:0] w_pick, w_sel;
    always_comb begin
        w_any  = i_c_req || i_s_req || i_v_req;
        w_pick = P_C;
        unique case (r_last)
            P_C:     w_pick = i_s_req ? P_S : i_v_req ? P_V : P_C;
            P_S:     w_pick = i_v_req ? P_V : i_c_req ? P_C : P_S;
            default: w_pick = i_c_req ? P_C : i_s_req ? P_S : P_V;
        endcase
        w_sel = r_busy ? r_own : w_pick;
    end

    always_comb begin
        o_burst = 1'b0;
        unique case (w_sel)
            P_S: begin
                o_req  = r_busy || w_any;
                o_rgn  = SS_RGN_SNDRAM;
                o_ofs  = {1'b0, i_s_adr};
                o_we   = i_s_we;
                o_be   = i_s_adr[1] ? {2'b00, i_s_be} : {i_s_be, 2'b00};
                o_wdat = {i_s_wdat, i_s_wdat};
            end
            P_V: begin
                o_req  = r_busy || w_any;
                o_rgn  = SS_RGN_VDP1_VRAM;
                o_ofs  = i_v_adr;
                o_we   = i_v_we;
                o_be   = i_v_adr[1] ? {2'b00, i_v_be} : {i_v_be, 2'b00};
                o_wdat = {i_v_wdat, i_v_wdat};
            end
            default: begin
                o_req   = r_busy || w_any;
                o_rgn   = i_c_rgn;
                o_ofs   = i_c_ofs;
                o_we    = i_c_we;
                o_be    = i_c_be;
                o_wdat  = i_c_wdat;
                o_burst = i_c_burst;
            end
        endcase
    end

    assign o_c_ready = i_ready && r_busy && r_own == P_C;
    assign o_s_ready = i_ready && r_busy && r_own == P_S;
    assign o_v_ready = i_ready && r_busy && r_own == P_V;
    assign o_c_rdat  = i_rdat;
    assign o_s_rdat  = i_s_adr[1] ? i_rdat[15:0] : i_rdat[31:16];
    assign o_v_rdat  = i_v_adr[1] ? i_rdat[15:0] : i_rdat[31:16];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_busy <= 1'b0;
            r_own  <= P_C;
            r_last <= P_V;                      // the C-bus first after reset
        end else if (r_busy) begin
            if (i_ready) r_busy <= 1'b0;
        end else if (w_any) begin
            r_busy <= 1'b1;
            r_own  <= w_pick;
            r_last <= w_pick;
        end
    end
endmodule
`default_nettype wire
