//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_backup.sv
//  Module:      ss_backup
//  Description:
//      The Saturn's backup RAM, 32 KB in block RAM (Saturn Gate 9, doc/SS_GATE9.md).
//
//      Port A is a C-bus memory port as ss's o_cmem_*, for SS_RGN_BACKUP: the bytes are at
//      the odd addresses of 64 KB. Ready comes for one clock, two clocks after the request;
//      reads give H'FF at the even addresses, and writes there do nothing (VERIFY: what a
//      console gives there).
//
//      Port B is the board's, to keep the memory on the SD card: word w is the two bytes
//      of the longword at 4w, the lower address in bits 15:8 (zedboard_sd_save's order), so
//      a saved file is the 32 KB in order. Its data comes one clock after the address.
//      o_dirty rises when the console writes and falls on i_clean, unless it writes in
//      that same clock. The console's reset doesn't clear the memory.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_backup
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // The console's reset
    // The C-bus
    input  wire           i_req,                // Held until o_ready
    input  wire  [15:2]   i_ofs,
    input  wire           i_we,
    input  wire  [3:0]    i_be,                 // [2] and [0]: the odd addresses
    input  wire  [31:0]   i_wdat,
    output logic          o_ready,
    output logic [31:0]   o_rdat,
    // The board
    input  wire  [13:0]   i_b_adr,
    input  wire           i_b_we,
    input  wire  [15:0]   i_b_wdat,
    output logic [15:0]   o_b_rdat,
    output logic          o_dirty,
    input  wire           i_clean
);
    (* ram_style = "block" *) logic [15:0] r_mem [16384];
    logic [15:0] r_rd;
    logic        r_on;                          // the access is in the memory
    wire         w_go = i_req && !r_on && !o_ready;
    wire  [1:0]  w_we = {i_be[2], i_be[0]} & {2{w_go && i_we}};

    always_ff @(posedge i_clk) begin
        if (w_we[1]) r_mem[i_ofs][15:8] <= i_wdat[23:16];
        if (w_we[0]) r_mem[i_ofs][7:0]  <= i_wdat[7:0];
        r_rd <= r_mem[i_ofs];
    end
    always_ff @(posedge i_clk) begin
        if (i_b_we) r_mem[i_b_adr] <= i_b_wdat;
        o_b_rdat <= r_mem[i_b_adr];
    end
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_on <= 1'b0; o_ready <= 1'b0;
        end else begin
            r_on    <= w_go;
            o_ready <= r_on;
        end
        o_rdat <= {8'hFF, r_rd[15:8], 8'hFF, r_rd[7:0]};
    end

    // not reset: a write just before the console's reset is still to be saved
    logic r_dirty = 1'b0;
    always_ff @(posedge i_clk)
        if (|w_we)        r_dirty <= 1'b1;
        else if (i_clean) r_dirty <= 1'b0;
    assign o_dirty = r_dirty;

    wire unused = &{1'b0, i_be[3], i_be[1], i_wdat[31:24], i_wdat[15:8]};
endmodule
`default_nettype wire
