//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_fbram.sv
//  Module:      ss_vdp1_fbram
//  Description:
//      A copy of VDP1's two framebuffers in block RAM, for the rotated framebuffer (Saturn
//      Gate 8 step 6, doc/SS_GATE8.md). A turned line has its dots in up to 352 different
//      words, more than the DDR can give in a line's time. Here a word comes every clock.
//
//        write    every write that VDP1's memory port takes for a framebuffer: i_len + 1
//                 words of the same data. o_hold keeps the next one waiting while a longer
//                 one is written; a word alone never holds.
//        read     word i_radr, three clocks later
//
//      512 KB: 128 block RAMs of 36 Kbit.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_fbram
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // The memory's reset (power-on)
    input  wire           i_we,                 // A write (one clock), not while o_hold
    input  wire  [18:3]   i_adr,                // {framebuffer, byte address}
    input  wire  [3:0]    i_len,                // Words - 1
    input  wire  [63:0]   i_wdat,
    input  wire  [7:0]    i_wstrb,
    output logic          o_hold,
    input  wire  [18:3]   i_radr,
    output logic [63:0]   o_rdat
);
    logic        r_on;                          // a word is written
    logic [3:0]  r_left;                        // words after it
    logic [15:0] r_wadr;
    logic [63:0] r_wdat;
    logic [7:0]  r_wstrb;
    assign o_hold = (r_left != 4'd0);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_on <= 1'b0; r_left <= '0;
        end else if (o_hold) begin
            r_left <= r_left - 4'd1;
        end else begin
            r_on   <= i_we;
            r_left <= i_we ? i_len : 4'd0;
        end
        if (o_hold) r_wadr <= r_wadr + 16'd1;
        else begin
            r_wadr  <= i_adr;
            r_wdat  <= i_wdat;
            r_wstrb <= i_wstrb;
        end
    end

    (* ram_style = "block" *) logic [63:0] r_mem [65536];
    logic [15:0] r_radr;
    logic [63:0] r_rd;
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 8; b++)
            if (r_on && r_wstrb[b]) r_mem[r_wadr][8*b +: 8] <= r_wdat[8*b +: 8];
        r_radr <= i_radr;
        r_rd   <= r_mem[r_radr];
        o_rdat <= r_rd;
    end
endmodule
`default_nettype wire
