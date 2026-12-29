//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdxfer.sv
//  Module:      ss_qk7_cdxfer
//  Description:
//      The data port of the Saturn CD block (Saturn Gate 10 step 5, doc/SS_GATE10.md): one
//      transfer between the host (ss_cdblock's o_cdb_rd_*, o_cdb_wr_*) and the slots of
//      ss_qk7_cdbuf, without the firmware's help once it has started.
//
//      The firmware lists up to 256 pieces, i_pc = {slot, first word, words} in 32-bit words
//      (i_pc_we each), and starts:
//        i_get     their data go to the host, 16 bits at a time, the high half first.
//                  o_rd_more until the last has been taken: a read then waits for o_rd_valid.
//        i_put     what the host writes goes into them; what it writes beyond them, or
//                  without a transfer, is dropped.
//        i_own     as i_put, but the words are the firmware's own (i_own_we, when o_own_ready):
//                  data that are not from the disc, such as the TOC, get into a slot that way.
//      i_stop ends it at any point and empties the list; a last beat not full is written.
//      Then wait for o_idle before a slot is read or the next list begun. o_count: the 16-bit
//      words moved, until the next start.
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_cdxfer
(   input  wire                 i_clk,
    input  wire                 i_rst_n,
    // The firmware
    input  wire                 i_pc_we,
    input  wire  [27:0]         i_pc,
    input  wire                 i_get,          // One clock each
    input  wire                 i_put,
    input  wire                 i_own,
    input  wire                 i_stop,
    input  wire                 i_own_we,
    input  wire  [15:0]         i_own_data,
    output wire                 o_own_ready,
    output wire                 o_idle,
    output logic [18:0]         o_count,
    // The host
    output wire                 o_rd_more,
    output wire                 o_rd_valid,
    output wire  [15:0]         o_rd_data,
    input  wire                 i_rd_take,
    input  wire                 i_wr_valid,
    input  wire  [15:0]         i_wr_data,
    output wire                 o_wr_ready,
    // ss_qk7_cdbuf: a channel, and writing
    output wire                 o_ch_valid,
    output wire  [27:0]         o_ch,           // {slot, first word, words}
    input  wire                 i_ch_ready,
    output logic                o_ch_stop,
    input  wire                 i_ch_valid,
    input  wire  [31:0]         i_ch_data,
    output wire                 o_ch_ready,
    output wire                 o_wr_valid,
    output logic [7:0]          o_wr_slot,
    output logic [8:0]          o_wr_beat,
    output logic [63:0]         o_wr_data,
    input  wire                 i_wr_ready,
    input  wire                 i_wr_busy
);
    logic                 r_get, r_put, r_own;
    logic [27:0]          r_list [256];
    logic [8:0]           r_n, r_i;             // Pieces listed, and taken from the list
    logic [27:0]          r_pc;                 // The piece now
    logic                 r_pv;                 // It is there
    logic [18:0]          r_all;                // 16-bit words of all pieces
    logic                 r_low;                // Get: the longword's second half is next
    logic [10:0]          r_k;                  // Put: 16-bit words of the piece so far
    logic                 r_part, r_beat;       // A beat has something in it; it is to be written

    // Get
    assign o_ch_valid = r_get && r_pv;
    assign o_ch       = r_pc;
    assign o_rd_more  = r_get && o_count != r_all;
    assign o_rd_valid = r_get && i_ch_valid;
    assign o_rd_data  = r_low ? i_ch_data[15:0] : i_ch_data[31:16];
    assign o_ch_ready = r_get && i_rd_take && r_low;

    // Put: a word goes into its place in the beat. The host's are dropped when all is written.
    wire         w_can   = r_pv && !r_beat;
    wire         w_done  = !r_pv && r_i == r_n;
    wire         w_in    = w_can && (r_own ? i_own_we : (r_put && i_wr_valid));
    wire  [15:0] w_word  = r_own ? i_own_data : i_wr_data;
    wire  [10:0] w_at    = {r_pc[19:10], 1'b0} + r_k;
    wire         w_last  = r_k == {r_pc[9:0], 1'b0} - 11'd1;
    assign o_wr_ready  = !r_put || w_can || w_done;
    assign o_own_ready = r_own && w_can;
    assign o_wr_valid  = r_beat;
    assign o_idle      = !r_beat && !i_wr_busy;

    always_ff @(posedge i_clk) if (i_pc_we) r_list[r_n[7:0]] <= i_pc;

    always_ff @(posedge i_clk) begin : TRANSFER
        o_ch_stop <= i_stop;
        if (i_pc_we) begin
            r_n   <= r_n + 9'd1;
            r_all <= r_all + {8'd0, i_pc[9:0], 1'b0};
        end
        if (i_get || i_put || i_own) begin
            r_get <= i_get; r_put <= i_put; r_own <= i_own;
            o_count <= '0; r_low <= 1'b0; r_k <= '0;
        end
        if (!r_pv && r_i != r_n && (r_get || r_put || r_own)) begin
            r_pc <= r_list[r_i[7:0]]; r_pv <= 1'b1; r_i <= r_i + 9'd1;
        end
        // Get
        if (o_ch_valid && i_ch_ready) r_pv <= 1'b0;
        if (r_get && i_rd_take) begin r_low <= !r_low; o_count <= o_count + 19'd1; end
        // Put
        if (r_beat && i_wr_ready) begin r_beat <= 1'b0; o_wr_data <= '0; end
        if (w_in) begin
            o_wr_data[16 * w_at[1:0] +: 16] <= {w_word[7:0], w_word[15:8]};
            o_wr_slot <= r_pc[27:20];
            o_wr_beat <= w_at[10:2];
            o_count   <= o_count + 19'd1;
            r_part    <= !(w_last || w_at[1:0] == 2'd3);
            r_beat    <= w_last || w_at[1:0] == 2'd3;
            r_k       <= w_last ? '0 : r_k + 11'd1;
            if (w_last) r_pv <= 1'b0;
        end
        if (i_stop) begin
            r_get <= 1'b0; r_put <= 1'b0; r_own <= 1'b0;
            r_n <= '0; r_i <= '0; r_pv <= 1'b0; r_all <= '0;
            if (r_part) r_beat <= 1'b1;
            r_part <= 1'b0;
        end
        if (!i_rst_n) begin
            r_get <= 1'b0; r_put <= 1'b0; r_own <= 1'b0; r_n <= '0; r_i <= '0; r_pv <= 1'b0; r_all <= '0;
            r_part <= 1'b0; r_beat <= 1'b0; o_wr_data <= '0; o_count <= '0; r_low <= 1'b0; r_k <= '0;
            o_ch_stop <= 1'b1;
        end
    end : TRANSFER
endmodule : ss_qk7_cdxfer
`default_nettype wire
