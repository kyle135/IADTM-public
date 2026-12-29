//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_card.sv
//  Module:      ps1_qk7_card
//  Description:
//      The PS1's SD card on the XC7K325T, for three users that take turns:
//        * zedboard_sd_loader reads the image at each reset (the BIOS, FEAT-084; the memory
//          card's file, FEAT-040);
//        * ps1_qk7_save writes the memory card's changed blocks back, at any time;
//        * tg16_sd_disc reads the disc, after the image on the card, or from block 0 when
//          there is no PS1 image.
//      The disc reader is held between two commands, and says so (o_parked), before either
//      of the others gets the pins; a sector asked for meanwhile is read afterwards.
//
//      The memory port is not reset by SW2, so nothing may cut a burst short: the loader
//      starts only once ps1_ddr has finished its last one, and a reset during a load waits
//      until the writer's has been answered. It also waits until the memory card's last
//      writes are on the SD card, or it would read the older ones back.
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_qk7_card
#(  parameter logic [31:0] SAVE_ADR  = 32'h0200_0000,   // The memory card's file
    parameter int          HALF_SLOW = 68,              // i_clk / (2 x HALF_SLOW) <= 400 kHz
    parameter int          HALF_FAST = 3,               // The card's clock: i_clk / (2 x HALF_FAST)
    parameter int          QUIET     = 23               // log2 clocks without a write before a save
)
(   input  wire           i_clk,
    input  wire           i_sys_rst_n,          // SW2, and the DDR3 not ready
    input  wire           i_ps1_rst_n,          // The console's
    input  wire           i_ddr_busy,           // ps1_ddr still uses the memory port
    input  wire           i_wr_busy,            // zedboard_ddr_writer does
    output logic          o_ld_rst_n = 1'b0,    // The writer's reset
    output logic          o_boot = 1'b0,        // The card has been read: the PS1 may start
    // The SD card
    output wire           o_cs,
    output wire           o_sclk,
    output wire           o_mosi,
    input  wire           i_miso,
    // The image: bytes for the DDR3
    output wire           o_we,
    output wire  [31:0]   o_wadr,
    output wire  [7:0]    o_wdat,
    output wire           o_ld_own,             // The loader has the pins
    output wire           o_ld_loaded,
    output wire           o_ld_none,
    output wire           o_ld_wrong,
    output wire           o_ld_err,
    output wire  [2:0]    o_ld_err_code,
    // ps1_memory_card
    output wire  [15:0]   o_madr,
    output wire           o_mwr,
    output wire  [15:0]   o_mdat,
    input  wire  [15:0]   i_mrdat,
    input  wire           i_wr,
    input  wire  [9:0]    i_wr_sector,
    output wire           o_sv_valid,           // It has a file: plug it in
    output wire           o_sv_pend,
    output wire           o_sv_busy,
    output wire           o_sv_err,
    output wire  [7:0]    o_sv_count,
    // The disc (tg16_sd_disc's image port)
    output wire           o_disc_present,
    input  wire           i_disc_req,
    input  wire           i_disc_hdr,
    input  wire  [19:0]   i_disc_lba,
    output wire           o_disc_valid,
    output wire  [7:0]    o_disc_data,
    output wire           o_disc_busy,
    output wire           o_disc_err,
    output wire  [2:0]    o_disc_err_code,
    output wire           o_disc_v2,
    output wire           o_disc_hc
);
    wire          w_ld_cs, w_ld_sclk, w_ld_mosi, w_ld_we, w_ld_busy, w_ld_hc;
    wire  [31:0]  w_ld_blk, w_ld_next;
    wire          w_sv_cs, w_sv_sclk, w_sv_mosi, w_sv_want;
    wire          w_dc_cs, w_dc_sclk, w_dc_mosi, w_parked;
    logic [31:0]  r_base = '0;                  // The disc's first block on the card

    // The loader starts once the disc reader has parked (no block of its open), then the
    // PS1 may start, with the disc after the loaded image or, with no PS1 image, from block 0
    always_ff @(posedge i_clk) begin
        o_ld_rst_n <= o_ld_rst_n ? (i_sys_rst_n || i_wr_busy || w_ld_we)
                                 : (i_sys_rst_n && w_parked && !i_ddr_busy && !o_sv_pend);
        o_boot     <= i_sys_rst_n && (o_boot || (o_ld_rst_n && !w_ld_busy && !i_wr_busy));
        if (o_ld_rst_n && !w_ld_busy && !o_boot)
            r_base <= o_ld_loaded ? w_ld_next : 32'd0;
    end

    zedboard_sd_loader #(
        .TAG            ( "PS1     "        ),
        .HALF_SLOW      ( HALF_SLOW         ),
        .HALF_FAST      ( HALF_FAST         ),
        .FILES          ( 4                 )   // the image has two: the BIOS, the memory card
    ) u_loader (
        .i_clk ( i_clk ), .i_rst_n ( o_ld_rst_n ),
        .o_cs ( w_ld_cs ), .o_sclk ( w_ld_sclk ), .o_mosi ( w_ld_mosi ), .i_miso ( i_miso ),
        .o_we ( w_ld_we ), .o_wadr ( o_wadr ), .o_wdat ( o_wdat ), .o_busy ( w_ld_busy ),
        .o_loaded ( o_ld_loaded ), .o_none ( o_ld_none ), .o_wrong ( o_ld_wrong ),
        .o_err ( o_ld_err ), .o_err_code ( o_ld_err_code ), .o_len0 ( ),
        .o_next_blk ( w_ld_next ), .o_blk ( w_ld_blk ), .o_hc ( w_ld_hc ));
    assign o_ld_own = o_ld_rst_n && w_ld_busy;

    ps1_qk7_save #(
        .SAVE_ADR ( SAVE_ADR ), .HALF ( HALF_FAST ), .QUIET ( QUIET )
    ) u_save (
        .i_clk ( i_clk ), .i_ld_rst_n ( o_ld_rst_n ), .i_ld_busy ( w_ld_busy ),
        .i_ld_loaded ( o_ld_loaded ), .i_ld_we ( w_ld_we ), .i_ld_wadr ( o_wadr ),
        .i_ld_wdat ( o_wdat ), .i_ld_blk ( w_ld_blk ), .i_ld_hc ( w_ld_hc ), .o_we ( o_we ),
        .o_madr ( o_madr ), .o_mwr ( o_mwr ), .o_mdat ( o_mdat ), .i_mrdat ( i_mrdat ),
        .i_wr ( i_wr ), .i_wr_sector ( i_wr_sector ),
        .o_cs ( w_sv_cs ), .o_sclk ( w_sv_sclk ), .o_mosi ( w_sv_mosi ), .i_miso ( i_miso ),
        .i_flush ( !o_boot ), .o_want ( w_sv_want ), .i_free ( w_parked && !o_ld_own ),
        .o_valid ( o_sv_valid ), .o_pend ( o_sv_pend ), .o_busy ( o_sv_busy ),
        .o_err ( o_sv_err ), .o_count ( o_sv_count ));

    tg16_sd_disc #(
        .HALF_SLOW ( HALF_SLOW ), .HALF_FAST ( HALF_FAST ), .HALF_ALT ( 2 * HALF_FAST )
    ) u_disc (
        .i_clk ( i_clk ), .i_rst_n ( i_ps1_rst_n ),
        .o_cs ( w_dc_cs ), .o_sclk ( w_dc_sclk ), .o_mosi ( w_dc_mosi ), .i_miso ( i_miso ),
        .i_slow ( 1'b0 ), .i_base ( r_base ), .i_hold ( !o_boot || w_sv_want ), .o_parked ( w_parked ),
        .o_present ( o_disc_present ), .i_req ( i_disc_req ), .i_hdr ( i_disc_hdr ),
        .i_lba ( i_disc_lba ), .o_valid ( o_disc_valid ), .o_data ( o_disc_data ),
        .o_busy ( o_disc_busy ), .o_err ( o_disc_err ), .o_err_code ( o_disc_err_code ),
        .o_v2 ( o_disc_v2 ), .o_hc ( o_disc_hc ));

    assign o_cs   = o_ld_own ? w_ld_cs   : o_sv_busy ? w_sv_cs   : w_dc_cs;
    assign o_sclk = o_ld_own ? w_ld_sclk : o_sv_busy ? w_sv_sclk : w_dc_sclk;
    assign o_mosi = o_ld_own ? w_ld_mosi : o_sv_busy ? w_sv_mosi : w_dc_mosi;
endmodule : ps1_qk7_card
`default_nettype wire
