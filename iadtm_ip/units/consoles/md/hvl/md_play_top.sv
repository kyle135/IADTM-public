//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md_play_top.sv
//  Module:      md_play_top
//  Description:
//      A console with a cartridge in it: md and md_cart, wired as a board would, without
//      the ROM's memory. md_gate9_tb and the player (sw/md_play.cpp) run it. md stays in
//      reset until md_cart has read the header.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module md_play_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_run,                // md is out of reset
    //------------------------------------------//---------------------------------------
    // ROM memory                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [21:1]   i_rom_mask,           // ROM words - 1
    output logic          o_rom_rd,             // Read (level)
    output logic [21:1]   o_rom_adr,            // Word address
    input  wire  [15:0]   i_rom_dat,            // Its word
    input  wire           i_rom_ready,          // The word is ready
    //------------------------------------------//---------------------------------------
    // Battery RAM                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bat_present,        // The cartridge has battery RAM
    input  wire  [15:1]   i_bat_adr,            // Word address
    input  wire           i_bat_wr,             // Write
    input  wire  [15:0]   i_bat_dat,            // Write data
    output logic [15:0]   o_bat_dat,            // Read data
    output logic          o_bat_dirty,          // md has written the RAM
    input  wire           i_bat_clean,          // Clear o_bat_dirty
    //------------------------------------------//---------------------------------------
    // Video, sound and controllers             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Pixel clock enable
    output logic          o_vsync_n,            // Vertical sync
    output logic          o_de,                 // Picture area
    output logic          o_h40,                // Line mode: 1 H40, 0 H32
    output logic [ 3:0]   o_r,                  // Pixel colour (0-14)
    output logic [ 3:0]   o_g,
    output logic [ 3:0]   o_b,
    output logic          o_snd_tick,           // A new sample
    output logic signed [15:0] o_snd_l,         // Left
    output logic signed [15:0] o_snd_r,         // Right
    input  wire  [ 1:0]   i_pad1_type,          // Port 1: 0 none, 1 3-button, 2 6-button
    input  wire  [11:0]   i_pad1,               // {MODE,X,Y,Z,START,A,C,B,R,L,D,U}
    input  wire  [ 1:0]   i_pad2_type,          // Port 2
    input  wire  [11:0]   i_pad2,
    //------------------------------------------//---------------------------------------
    // Bus monitor                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ce_68k,             // 68000 bus state
    output logic          o_mon_as_n,           // /AS
    output logic          o_mon_rd_wr_n,        // R/W
    output logic [23:1]   o_mon_adr,            // A23-A1
    output logic [ 2:0]   o_mon_fc,             // FC2-FC0
    output logic [15:0]   o_mon_dat,            // Data bus
    output logic          o_halted              // The 68000 halted
);

    wire          w_cart_rd, w_cart_wr, w_cart_ready, w_dev_wr, w_ready;
    wire  [21:1]  w_cart_adr;
    wire  [15:0]  w_cart_dat, w_dev_dat;
    wire  [ 4:0]  w_dev_sel;
    wire  [15:1]  w_dev_adr;
    wire  [ 1:0]  w_dev_be;
    logic         r_run;                        // md's reset

    always_ff @(posedge i_clk) begin : RUN
        r_run <= i_rst_n && w_ready;
    end : RUN
    assign o_run = r_run;

    md_cart u_md_cart (
        .i_clk         ( i_clk         ), .i_rst_n       ( i_rst_n       ),
        .o_ready       ( w_ready       ),
        .i_rd          ( w_cart_rd     ), .i_wr          ( w_cart_wr     ),
        .i_adr         ( w_cart_adr    ), .i_be          ( w_dev_be      ),
        .i_dat         ( w_dev_dat     ), .o_dat         ( w_cart_dat    ),
        .o_dat_ready   ( w_cart_ready  ),
        .i_time_wr     ( w_dev_wr && w_dev_sel[3] ), .i_time_adr ( w_dev_adr[7:1] ),
        .i_rom_mask    ( i_rom_mask    ), .o_rom_rd      ( o_rom_rd      ),
        .o_rom_adr     ( o_rom_adr     ), .i_rom_dat     ( i_rom_dat     ),
        .i_rom_ready   ( i_rom_ready   ),
        .o_bat_present ( o_bat_present ), .i_bat_adr     ( i_bat_adr     ),
        .i_bat_wr      ( i_bat_wr      ), .i_bat_dat     ( i_bat_dat     ),
        .o_bat_dat     ( o_bat_dat     ), .o_bat_dirty   ( o_bat_dirty   ),
        .i_bat_clean   ( i_bat_clean   ));

    /* verilator lint_off PINCONNECTEMPTY */
    md u_md (
        .i_clk         ( i_clk         ), .i_rst_n       ( r_run         ),
        .o_ce_68k      ( o_ce_68k      ), .o_ce_fm       (               ),
        .o_ce_z80      (               ), .o_ce_psg      (               ),
        .o_cart_rd     ( w_cart_rd     ), .o_cart_wr     ( w_cart_wr     ),
        .o_cart_adr    ( w_cart_adr    ), .i_cart_dat    ( w_cart_dat    ),
        .i_cart_ready  ( w_cart_ready  ),
        .o_dev_sel     ( w_dev_sel     ), .o_dev_rd      (               ),
        .o_dev_wr      ( w_dev_wr      ), .o_dev_adr     ( w_dev_adr     ),
        .o_dev_be      ( w_dev_be      ), .o_dev_dat     ( w_dev_dat     ),
        .i_dev_ready   ( 1'b1          ), .i_time_dat    ( 16'hFFFF      ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd (   ),
        .o_pix_ce      ( o_pix_ce      ), .o_hsync_n     (               ),
        .o_vsync_n     ( o_vsync_n     ), .o_de          ( o_de          ),
        .o_h40         ( o_h40         ), .o_r           ( o_r           ),
        .o_g           ( o_g           ), .o_b           ( o_b           ),
        .o_psg_wr      (               ), .o_psg_dat     (               ),
        .o_snd_tick    ( o_snd_tick    ), .o_snd_l       ( o_snd_l       ),
        .o_snd_r       ( o_snd_r       ),
        .i_pad1_type   ( i_pad1_type   ), .i_pad1        ( i_pad1        ),
        .i_pad2_type   ( i_pad2_type   ), .i_pad2        ( i_pad2        ),
        .i_th          ( 3'b111        ),
        .o_mon_as_n    ( o_mon_as_n    ), .o_mon_rd_wr_n ( o_mon_rd_wr_n ),
        .o_mon_uds_n   (               ), .o_mon_lds_n   (               ),
        .o_mon_adr     ( o_mon_adr     ), .o_mon_fc      ( o_mon_fc      ),
        .o_mon_dat     ( o_mon_dat     ), .o_mon_dtack_n (               ),
        .o_mon_region  (               ), .o_mon_ipl_n   (               ),
        .o_halted      ( o_halted      ));
    /* verilator lint_on PINCONNECTEMPTY */

endmodule : md_play_top
`default_nettype wire
