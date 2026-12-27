//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_card.sv
//  Module:      ss_qk7_card
//  Description:
//      The Saturn's SD card on the XC7K325T (Saturn Gates 9 and 10, doc/SS_GATE10.md). One
//      card has, from block 0, the image with the BIOS and backup RAM's file
//      (zedboard_sd_image.py), then the disc (ss_disc_image.py). Three modules take turns:
//        * zedboard_sd_loader reads the image each time i_run rises, unless i_no_card;
//        * zedboard_sd_save writes backup RAM's file, at any time once it was loaded;
//        * tg16_sd_disc reads the disc, whose first block is the one after the image.
//      The disc reader is held between two commands, and says so, before either of the others
//      gets the pins; a sector asked for meanwhile is read afterwards. A save of 64 blocks
//      holds the disc up for about 42 ms with a card that writes at once.
//
//      With i_no_card (a start over JTAG) the image isn't read and nothing is saved. The disc
//      is then where the last image read said, or at block 0 if none was.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_card
#(  parameter logic [31:0] SAVE_ADR  = 32'h0230_0000,  // Backup RAM's file
    parameter int          HALF_SLOW = 100,             // i_clk / (2 x HALF_SLOW) <= 400 kHz
    parameter int          HALF_FAST = 4,               // The card's clock: i_clk / (2 x HALF_FAST)
    parameter int          QUIET     = 25               // log2 clocks without a write before a save
)
(   input  wire           i_clk,
    input  wire           i_rst_n,              // Power-on reset only
    input  wire           i_run,                // Low: everything starts again (SW2)
    input  wire           i_no_card,            // The image isn't read (stable while i_run is high)
    // The card
    output wire           o_cs,
    output wire           o_sclk,
    output wire           o_mosi,
    input  wire           i_miso,
    // The image: bytes for the DDR3
    output wire           o_we,
    output wire  [31:0]   o_wadr,
    output wire  [7:0]    o_wdat,
    output wire           o_ld_busy,            // The image is being read, or will be
    output wire           o_ld_loaded,
    output wire           o_ld_none,
    output wire           o_ld_wrong,
    output wire           o_ld_err,
    output wire  [2:0]    o_ld_err_code,
    // Backup RAM's second port
    output wire  [13:0]   o_bk_adr,
    output wire           o_bk_we,
    output wire  [15:0]   o_bk_wdat,
    input  wire  [15:0]   i_bk_rdat,
    input  wire           i_bk_dirty,
    output wire           o_bk_clean,
    output wire  [7:0]    o_sv_nblk,
    output wire           o_sv_pend,
    output wire           o_sv_busy,
    output wire           o_sv_err,
    output wire  [7:0]    o_sv_count,
    // The disc (tg16_sd_disc's image port)
    output wire           o_disc_present,       // The card is set up; the header says if a disc is there
    input  wire           i_disc_rst_n,         // Low: drop the request, ask the card again if it is ready
    input  wire           i_disc_req,           // One clock: read the header or a sector
    input  wire           i_disc_hdr,           // With i_disc_req: the header (512 bytes)
    input  wire  [19:0]   i_disc_lba,           // With i_disc_req: the sector (2352 bytes)
    output wire           o_disc_valid,
    output wire  [7:0]    o_disc_data,
    output wire           o_disc_busy,
    output wire           o_disc_err
);
    wire         w_ld_cs, w_ld_sclk, w_ld_mosi, w_ld_we, w_ld_hc, w_ld_rst_n, w_ld_raw_busy;
    wire [31:0]  w_ld_blk, w_ld_next;
    wire         w_sv_cs, w_sv_sclk, w_sv_mosi, w_sv_want, w_clean;
    wire         w_dc_cs, w_dc_sclk, w_dc_mosi, w_parked;

    // The loader starts once the disc reader has left the card
    logic        r_ld_go = 1'b0, r_disc_go = 1'b0;
    logic [31:0] r_base = '0;
    always_ff @(posedge i_clk) begin
        r_ld_go   <= i_rst_n && i_run && !i_no_card && (r_ld_go || w_parked);
        r_disc_go <= i_rst_n && i_run && (i_no_card || (w_ld_rst_n && !w_ld_raw_busy && o_ld_loaded));
        if (w_ld_rst_n && !w_ld_raw_busy) r_base <= o_ld_loaded ? w_ld_next : 32'd0;
    end

    zedboard_sd_loader #( .TAG ( "SATURN  " ), .HALF_SLOW ( HALF_SLOW ), .HALF_FAST ( HALF_FAST ) ) u_loader
    (   .i_clk ( i_clk ), .i_rst_n ( w_ld_rst_n ), .o_cs ( w_ld_cs ), .o_sclk ( w_ld_sclk ),
        .o_mosi ( w_ld_mosi ), .i_miso ( i_miso ), .o_we ( w_ld_we ), .o_wadr ( o_wadr ),
        .o_wdat ( o_wdat ), .o_busy ( w_ld_raw_busy ), .o_loaded ( o_ld_loaded ),
        .o_none ( o_ld_none ), .o_wrong ( o_ld_wrong ), .o_err ( o_ld_err ),
        .o_err_code ( o_ld_err_code ), .o_len0 ( ), .o_next_blk ( w_ld_next ), .o_blk ( w_ld_blk ),
        .o_hc ( w_ld_hc ));
    assign o_ld_busy = w_ld_raw_busy && !i_no_card;     // It is busy in its reset too

    zedboard_sd_save #( .SAVE_ADR ( SAVE_ADR ), .AW ( 14 ), .HALF ( HALF_FAST ), .QUIET ( QUIET ) ) u_save
    (   .i_clk ( i_clk ), .i_rst_n ( i_rst_n ), .i_ld_req_n ( r_ld_go ), .o_ld_rst_n ( w_ld_rst_n ),
        .i_ld_we ( w_ld_we ), .i_ld_wadr ( o_wadr ), .i_ld_wdat ( o_wdat ), .i_ld_blk ( w_ld_blk ),
        .i_ld_hc ( w_ld_hc ), .i_ld_busy ( w_ld_raw_busy ), .i_ld_loaded ( o_ld_loaded ),
        .i_ld_cs ( w_ld_cs ), .i_ld_sclk ( w_ld_sclk ), .i_ld_mosi ( w_ld_mosi ), .o_we ( o_we ),
        .o_cs ( w_sv_cs ), .o_sclk ( w_sv_sclk ), .o_mosi ( w_sv_mosi ), .i_miso ( i_miso ),
        .o_madr ( o_bk_adr ), .o_mwr ( o_bk_we ), .o_mdat ( o_bk_wdat ), .i_mrdat ( i_bk_rdat ),
        .i_dirty ( i_bk_dirty && !i_no_card ), .o_clean ( w_clean ), .o_want ( w_sv_want ),
        .i_free ( w_parked ), .o_nblk ( o_sv_nblk ), .o_pend ( o_sv_pend ), .o_busy ( o_sv_busy ),
        .o_err ( o_sv_err ), .o_err_code ( ), .o_count ( o_sv_count ));
    assign o_bk_clean = w_clean || i_no_card;

    tg16_sd_disc #( .HALF_SLOW ( HALF_SLOW ), .HALF_FAST ( HALF_FAST ), .HALF_ALT ( 2 * HALF_FAST ) ) u_disc
    (   .i_clk ( i_clk ), .i_rst_n ( i_run && i_disc_rst_n ), .o_cs ( w_dc_cs ), .o_sclk ( w_dc_sclk ),
        .o_mosi ( w_dc_mosi ), .i_miso ( i_miso ), .i_slow ( 1'b0 ), .i_base ( r_base ),
        .i_hold ( !r_disc_go || w_sv_want || o_sv_busy ), .o_parked ( w_parked ),
        .o_present ( o_disc_present ), .i_req ( i_disc_req ), .i_hdr ( i_disc_hdr ),
        .i_lba ( i_disc_lba ), .o_valid ( o_disc_valid ), .o_data ( o_disc_data ),
        .o_busy ( o_disc_busy ), .o_err ( o_disc_err ), .o_err_code ( ), .o_v2 ( ), .o_hc ( ));

    // The pins: the loader's and the save writer's (one of them at a time) while the disc
    // reader is parked, else the disc reader's
    wire   w_image = o_sv_busy || (w_ld_rst_n && w_ld_raw_busy);
    assign o_cs    = w_image ? w_sv_cs   : w_dc_cs;
    assign o_sclk  = w_image ? w_sv_sclk : w_dc_sclk;
    assign o_mosi  = w_image ? w_sv_mosi : w_dc_mosi;
endmodule : ss_qk7_card
`default_nettype wire
