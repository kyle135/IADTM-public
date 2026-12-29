//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_save.sv
//  Module:      ps1_qk7_save
//  Description:
//      A PS1 memory card (ps1_memory_card, 128 KB) kept in a file on the SD card.
//
//      Load: the card image's file at SAVE_ADR (make sd_card) goes into the memory card
//      instead of the DDR (o_we is the loader's o_we less its bytes), and its first block is
//      remembered. o_valid rises once the whole file is in and the image loaded without an
//      error. Without such a file it stays low and nothing is ever written to the SD card.
//
//      Save: a game writes a few sectors, and the file is 256 blocks, so each block has a
//      dirty bit and only those are written, by zedboard_sd_saver, one at a time. Between
//      two of them o_want falls for a moment, so the disc reader never waits for more than
//      one block. A save starts 2^QUIET clocks after the game's last write, or at once with
//      i_flush (the console is in reset). The file must not be loaded again while o_pend is
//      high, or the older contents would come back.
//
//      A block the card refuses is tried TRIES times in all. Then o_err rises and o_valid
//      falls until the next load: the board takes the memory card out, so that the game says
//      so instead of saving to nowhere.
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_qk7_save
#(  parameter logic [31:0] SAVE_ADR = 32'h0200_0000,    // The file's address in the image
    parameter int          HALF     = 3,                // The SD card's clock: i_clk / (2 x HALF)
    parameter int          QUIET    = 23,               // log2 clocks without a write before a save
    parameter int          TRIES    = 3
)
(   input  wire           i_clk,
    // zedboard_sd_loader
    input  wire           i_ld_rst_n,           // Its reset; low between two loads
    input  wire           i_ld_busy,
    input  wire           i_ld_loaded,
    input  wire           i_ld_we,
    input  wire  [31:0]   i_ld_wadr,
    input  wire  [7:0]    i_ld_wdat,
    input  wire  [31:0]   i_ld_blk,
    input  wire           i_ld_hc,
    output wire           o_we,                 // The loader's bytes less the file's
    // ps1_memory_card
    output wire  [15:0]   o_madr,               // Halfword address
    output logic          o_mwr = 1'b0,
    output logic [15:0]   o_mdat,
    input  wire  [15:0]   i_mrdat,              // A clock after o_madr
    input  wire           i_wr,                 // The console is writing
    input  wire  [9:0]    i_wr_sector,          // this sector, of 128 bytes
    // The SD card
    output wire           o_cs,
    output wire           o_sclk,
    output wire           o_mosi,
    input  wire           i_miso,
    input  wire           i_flush,              // Don't wait for a quiet time
    output wire           o_want,               // The SD card is needed, or being written
    input  wire           i_free,               // Nobody else is using it
    // Status
    output logic          o_valid = 1'b0,       // The memory card has a file
    output wire           o_pend,               // Something is still to be written
    output wire           o_busy,               // The saver has the SD card's pins
    output logic          o_err = 1'b0,         // Given up
    output logic [7:0]    o_count = '0          // Blocks written (wraps)
);
    localparam logic [31:0] SAVE_LEN = 32'h0002_0000;

    //-----------------------------------------------------------------------------------
    // Load
    //-----------------------------------------------------------------------------------
    wire          w_in  = (i_ld_wadr >= SAVE_ADR) && (i_ld_wadr < SAVE_ADR + SAVE_LEN);
    wire  [16:0]  w_off = 17'(i_ld_wadr - SAVE_ADR);
    logic [7:0]   r_even;
    logic [15:0]  r_wadr = '0;
    logic [31:0]  r_blk0 = '0;
    logic         r_hc = 1'b0, r_full = 1'b0, r_ld_q = 1'b0;
    wire          w_new_load = i_ld_rst_n && !r_ld_q;
    logic         r_giveup = 1'b0;

    assign o_we = i_ld_we && !w_in;

    always_ff @(posedge i_clk) begin : LOAD
        r_ld_q <= i_ld_rst_n;
        o_mwr  <= 1'b0;
        if (i_ld_we && w_in) begin
            if (w_off == '0) begin r_blk0 <= i_ld_blk; r_hc <= i_ld_hc; end
            if (&w_off) r_full <= 1'b1;
            if (!w_off[0]) r_even <= i_ld_wdat;
            else begin
                o_mwr  <= 1'b1;
                r_wadr <= w_off[16:1];
                o_mdat <= {r_even, i_ld_wdat};
            end
        end
        if (i_ld_rst_n && !i_ld_busy && r_full) begin   // The end of a load
            o_valid <= i_ld_loaded;
            r_full  <= 1'b0;
        end
        if (r_giveup || w_new_load) o_valid <= 1'b0;
        if (w_new_load) r_full <= 1'b0;
    end : LOAD

    //-----------------------------------------------------------------------------------
    // Save
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { S_IDLE, S_FIND, S_WANT, S_START, S_WRITE, S_GAP } state_t;
    state_t         r_st = S_IDLE;
    logic [255:0]   r_dirty = '0;
    logic [7:0]     r_n = '0;                   // The block looked at, or being written
    logic [QUIET:0] r_quiet = '0;
    logic [2:0]     r_gap = '0;
    logic [3:0]     r_try = '0;
    logic           r_start = 1'b0, r_rst_n = 1'b0;
    wire            w_err;
    wire  [7:0]     w_radr;
    wire            w_any = |r_dirty;

    always_ff @(posedge i_clk) begin : SAVE
        r_rst_n  <= 1'b1;                       // The saver's: once, after configuration
        r_start  <= 1'b0;
        r_giveup <= 1'b0;
        if (i_wr)                r_quiet <= '0;
        else if (!r_quiet[QUIET]) r_quiet <= r_quiet + 1'b1;

        case (r_st)
            S_IDLE: if (w_any && (r_quiet[QUIET] || i_flush)) r_st <= S_FIND;
            S_FIND:
                if (!w_any)            r_st <= S_IDLE;
                else if (r_dirty[r_n]) r_st <= S_WANT;
                else                   r_n  <= r_n + 8'd1;
            S_WANT: if (i_free) begin
                r_dirty[r_n] <= 1'b0;           // Before its bytes are read: a write from
                r_start      <= 1'b1;           // now on makes it dirty again
                r_st         <= S_START;
            end
            S_START: r_st <= S_WRITE;           // The saver's busy rises
            S_WRITE: if (!o_busy) begin
                r_gap <= '0;
                r_st  <= S_GAP;
                if (!w_err) begin
                    r_try   <= '0;
                    o_count <= o_count + 8'd1;
                end else begin
                    r_dirty[r_n] <= 1'b1;
                    r_try        <= r_try + 4'd1;
                    if (r_try == 4'(TRIES - 1)) begin
                        r_try    <= '0;
                        r_dirty  <= '0;
                        r_giveup <= 1'b1;
                        o_err    <= 1'b1;
                    end
                end
            end
            S_GAP: begin                        // A waiting sector of the disc goes first
                r_gap <= r_gap + 3'd1;
                if (&r_gap) r_st <= S_FIND;
            end
            default: r_st <= S_IDLE;
        endcase

        if (i_wr && o_valid && !r_giveup) r_dirty[i_wr_sector[9:2]] <= 1'b1;
        if (w_new_load) o_err <= 1'b0;
    end : SAVE

    assign o_want = r_st == S_WANT || r_st == S_START || r_st == S_WRITE;
    assign o_pend = w_any || i_wr || r_st != S_IDLE;
    assign o_madr = o_want ? {r_n, w_radr} : r_wadr;

    zedboard_sd_saver #( .HALF ( HALF ), .AW ( 8 ) ) u_saver (
        .i_clk ( i_clk ), .i_rst_n ( r_rst_n ),
        .i_start ( r_start ), .i_hc ( r_hc ), .i_blk0 ( r_blk0 + 32'(r_n) ), .i_nblk ( 8'd1 ),
        .o_cs ( o_cs ), .o_sclk ( o_sclk ), .o_mosi ( o_mosi ), .i_miso ( i_miso ),
        .o_radr ( w_radr ), .i_rdat ( i_mrdat ),
        .o_busy ( o_busy ), .o_err ( w_err ), .o_err_code ( ), .o_count ( ));
endmodule : ps1_qk7_save
`default_nettype wire
