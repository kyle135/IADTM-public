//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_bbus.sv
//  Module:      snes_bbus
//  Description:
//      B-bus devices that sit between the 5A22 and the PPU/APU:
//        $2140-$217F  APU I/O ports 0-3, mirrored every four addresses. A write latches
//                     the byte for the APU (o_apu_to); a read returns the byte the APU
//                     last drove (i_apu_from). The two directions are separate latches.
//        $2137        a read latches the H and V counters (the $4201 bit 7 gate is not
//                     modelled)
//        $213C/$213D  latched H / V counter, low byte then bit 0 of the high byte on the
//                     second read
//        $213F        status: bit 7 = field, bit 6 = counters latched, bits 3:0 = PPU2 version 3; a read
//                     clears the flag and both low/high toggles
//      Everything else on the B-bus belongs to the PPU outside this module. i_adr is the
//      current B-bus address; i_rd_stb/i_wr_stb pulse once per access. o_dat/o_hit are
//      combinational for the address on i_adr; o_rd_own/o_wr_own tell the system which
//      accesses stay inside this module (and must not reach the external B-bus).
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_bbus
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] 21.477 MHz master clock
    input  wire          i_rst_n,               // [/RST] Active-low synchronous reset
    input  wire  [7:0]   i_adr,                 // B-bus address ($21xx low byte)
    input  wire  [7:0]   i_dat,                 // Write data
    input  wire          i_wr_stb,              // Write strobe (once per access)
    input  wire          i_rd_stb,              // Read strobe (once per access)
    input  wire  [8:0]   i_h,                   // H counter (dot)
    input  wire  [8:0]   i_v,                   // V counter (line)
    input  wire          i_field,               // Interlace field, read in $213F bit 7
    input  wire  [31:0]  i_apu_from,            // APU port outputs {port3..port0}
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]  o_apu_to,              // Bytes written for the APU {port3..port0}
    output logic [3:0]   o_apu_wr,              // Pulses after a write to that APU port
    output logic [7:0]   o_dat,                 // Read data for i_adr
    output logic         o_rd_own,              // A read of i_adr is served here
    output logic         o_wr_own               // A write of i_adr is served here
);

    logic       w_apu;
    logic       r_latched;
    logic       r_h_hi_next, r_v_hi_next;
    logic [8:0] r_h_lat, r_v_lat;

    assign w_apu    = (i_adr[7:6] == 2'b01);
    assign o_wr_own = w_apu;
    assign o_rd_own = w_apu || (i_adr == 8'h3C) || (i_adr == 8'h3D) || (i_adr == 8'h3F);

    always_comb begin : READ
        o_dat = 8'h00;
        if (w_apu) o_dat = i_apu_from[{i_adr[1:0], 3'b000} +: 8];
        else if (i_adr == 8'h3C) o_dat = r_h_hi_next ? {7'd0, r_h_lat[8]} : r_h_lat[7:0];
        else if (i_adr == 8'h3D) o_dat = r_v_hi_next ? {7'd0, r_v_lat[8]} : r_v_lat[7:0];
        else if (i_adr == 8'h3F) o_dat = {i_field, r_latched, 2'b00, 4'd3};
    end : READ

    always_ff @(posedge i_clk) begin : STATE
        if (!i_rst_n) begin
            o_apu_to    <= 32'd0;
            o_apu_wr    <= 4'b0000;
            r_latched   <= 1'b0;
            r_h_hi_next <= 1'b0;
            r_v_hi_next <= 1'b0;
            r_h_lat     <= 9'd0;
            r_v_lat     <= 9'd0;
        end
        else begin
            // The strobe follows the byte, so o_apu_to is valid while o_apu_wr is high.
            o_apu_wr <= (i_wr_stb && w_apu) ? (4'b0001 << i_adr[1:0]) : 4'b0000;
            if (i_wr_stb && w_apu) o_apu_to[{i_adr[1:0], 3'b000} +: 8] <= i_dat;
            if (i_rd_stb) begin
                if (i_adr == 8'h37) begin
                    r_h_lat   <= i_h;
                    r_v_lat   <= i_v;
                    r_latched <= 1'b1;
                end
                else if (i_adr == 8'h3C) r_h_hi_next <= !r_h_hi_next;
                else if (i_adr == 8'h3D) r_v_hi_next <= !r_v_hi_next;
                else if (i_adr == 8'h3F) begin
                    r_latched   <= 1'b0;
                    r_h_hi_next <= 1'b0;
                    r_v_hi_next <= 1'b0;
                end
            end
        end
    end : STATE

endmodule : snes_bbus
`default_nettype wire
