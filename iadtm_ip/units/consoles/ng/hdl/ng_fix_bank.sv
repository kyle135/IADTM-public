//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_fix_bank.sv
//  Module:      ng_fix_bank
//  Description:
//      The S ROM bank of each fix layer line, for a cartridge whose S ROM has four banks
//      of 128 KiB chosen by map row (Metal Slug 3, FEAT-092). The game writes a list into
//      VRAM words that are off the screen's right edge; this follows MAME 0.242's reading
//      of it (neogeo_spr.cpp, bank type 1), which comes from the games, not from a chip.
//
//      The list has 32 entries. Entry k is the pair of words $7500 + 2k and $7580 + 2k,
//      and sets a bank when the first is $0200 and the second is $FFxx; the bank is the
//      second's D1-D0. From map row 2 (the first on screen) down, an entry that sets a
//      bank gives it to two rows, and any other keeps the bank before it for one row. Rows
//      before the first bank set have 0. The S ROM bank is the complement of the number,
//      so a row with no list entry shows bank 3.
//
//      ng_lspc's VRAM port is not read, so ng_sprite loses no slots: the bits that matter
//      are copied as the 68000 writes them. The copy has no reset, like the VRAM. At pixel
//      START of each line the list is walked, an entry a clock, 28 at most, and o_bank is
//      steady from 29 clocks later, before ng_fix's first S ROM request, to the next
//      line's walk. With i_ena low o_bank is 0.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_fix_bank
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ena,                // The cartridge has a banked S ROM
    input  wire           i_ce_pix,             // Pixel clock enable
    //------------------------------------------//---------------------------------------
    // Raster (ng_lspc)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 8:0]   i_hcnt,               // Pixel in the line, 0-383
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [ 8:0]   i_line,               // Line counter (D7-D3: the map row)
    /* verilator lint_on UNUSEDSIGNAL */
    //------------------------------------------//---------------------------------------
    // Slow VRAM writes (ng_lspc)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vw_wr,              // Pulse: a write
    input  wire  [14:0]   i_vw_adr,             // Word address
    input  wire  [15:0]   i_vw_dat,             // Word
    //------------------------------------------//---------------------------------------
    // To the S ROM                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 1:0]   o_bank                // S ROM bank of this line
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0]  START   = 9'd4;         // After the line count, before pixel 22
    localparam logic [8:0]  LIST_A  = 9'(15'h7500 >> 6);
    localparam logic [8:0]  LIST_B  = 9'(15'h7580 >> 6);
    localparam logic [15:0] KEY_A   = 16'h0200;
    localparam logic [7:0]  KEY_B   = 8'hFF;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    /* verilator lint_off PROCASSINIT */        // Memories: power-up values, no reset
    logic         r_key  [0:31] = '{default: 1'b0};     // First word is $0200
    logic [ 2:0]  r_val  [0:31] = '{default: 3'd0};     // {second word is $FFxx, its D1-D0}
    /* verilator lint_on PROCASSINIT */
    logic         r_walk;                       // Walking the list
    logic [ 4:0]  r_k;                          // Entry
    logic [ 4:0]  r_left;                       // Rows from this entry's first to the line's
    logic [ 1:0]  r_num;                        // Bank number so far

    // Combinational signals
    logic         c_sets;                       // Entry r_k sets a bank
    logic [ 4:0]  c_row;                        // Map row of the line, less 2

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_sets = r_key[r_k] && r_val[r_k][2];
    assign c_row  = i_line[7:3] - 5'd2;
    assign o_bank = i_ena ? ~r_num : 2'd0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COPY
        if (i_vw_wr && !i_vw_adr[0]) begin
            if (i_vw_adr[14:6] == LIST_A) r_key[i_vw_adr[5:1]] <= (i_vw_dat == KEY_A);
            if (i_vw_adr[14:6] == LIST_B) r_val[i_vw_adr[5:1]] <= {i_vw_dat[15:8] == KEY_B, i_vw_dat[1:0]};
        end
    end : COPY

    always_ff @(posedge i_clk) begin : WALK
        if (!i_rst_n) begin
            r_walk <= 1'b0;
            r_k    <= 5'd0;
            r_left <= 5'd0;
            r_num  <= 2'd0;
        end
        else if (i_ce_pix && (i_hcnt == START)) begin
            r_walk <= 1'b1;
            r_k    <= 5'd0;
            r_left <= c_row;
            r_num  <= 2'd0;
        end
        else if (r_walk) begin
            if (c_sets) r_num <= r_val[r_k][1:0];
            if (r_left <= {4'd0, c_sets}) r_walk <= 1'b0;
            r_left <= r_left - (c_sets ? 5'd2 : 5'd1);
            r_k    <= r_k + 5'd1;
        end
    end : WALK

endmodule : ng_fix_bank
`default_nettype wire
