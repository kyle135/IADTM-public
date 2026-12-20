//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_play_top.sv
//  Module:      s32x_play_top
//  Description:
//      A console with a cartridge in it, for the player (sw/s32x_play.cpp): s32x and
//      md_cart, wired as a board would, with the Saturn's model of the PS DDR behind the
//      SDRAM port at the latency measured on the ZedBoard. The ROM's memory is outside:
//      it answers one clock after the address. s32x stays in reset until md_cart has read
//      the header.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_play_top
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_reset_btn,          // The reset button
    //------------------------------------------//---------------------------------------
    // ROM memory                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [21:1]   i_rom_mask,           // ROM words - 1
    output logic [21:1]   o_rom_adr,            // Word address
    input  wire  [15:0]   i_rom_dat,            // Its word
    //------------------------------------------//---------------------------------------
    // Video, sound and controller              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Pixel clock enable
    output logic          o_de,                 // Picture area
    output logic          o_h40,                // 1: 320 pixels in this line, 0: 256
    output logic [ 4:0]   o_r,                  // Pixel colour (0-31)
    output logic [ 4:0]   o_g,
    output logic [ 4:0]   o_b,
    output logic          o_snd_tick,           // A new sample
    output logic signed [15:0] o_snd_l,         // Left
    output logic signed [15:0] o_snd_r,         // Right
    input  wire  [ 1:0]   i_pad1_type,          // 0 none, 1 3-button, 2 6-button
    input  wire  [11:0]   i_pad1,               // {MODE,X,Y,Z,START,A,C,B,R,L,D,U}
    //------------------------------------------//---------------------------------------
    // Monitor                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_aden,               // The 32X is on
    output logic [ 1:0]   o_sh2_retire,         // SH-2 instructions {slave, master}
    output logic [31:0]   o_pc_m,               // Master SH-2's PC
    output logic [31:0]   o_pc_s,               // Slave's
    output logic          o_ddr_err,            // AXI error, or a request the PS would refuse
    output logic          o_halted              // The 68000 halted
);

    localparam logic [31:0] DDR_BASE = 32'h0180_0000;

    logic         r_run;                        // s32x's reset
    logic         c_ready, c_cart_rd, c_cart_wr, c_cart_ready, c_time_wr, c_err;
    logic [21:1]  c_cart_adr;
    logic [ 1:0]  c_cart_be, c_time_be;
    logic [15:0]  c_cart_wdat, c_cart_dat, c_time_dat;
    logic [ 7:1]  c_time_adr;
    logic         r_time_wr;                    // A /TIME write, when no cartridge write is
    logic [ 7:1]  r_time_adr;
    logic [ 1:0]  r_time_be;
    logic [15:0]  r_time_dat;
    logic         c_time_go;
    logic [31:0]  c_pc [2];
    logic [31:0]  araddr, awaddr;
    logic [ 3:0]  arlen;
    logic         arvalid, arready, rvalid, rready, rlast, awvalid, awready, wvalid, wready, bvalid, bready;
    logic [63:0]  rdata, wdata;
    logic [ 7:0]  wstrb;
    logic [ 1:0]  rresp, bresp;

    assign o_pc_m    = c_pc[0];
    assign o_pc_s    = c_pc[1];
    assign o_ddr_err = c_err || (u_ddr.n_bad != 0) || (u_ddr.n_proto != 0);
    assign c_time_go = r_time_wr && !c_cart_wr;

    always_ff @(posedge i_clk) begin : RUN
        r_run <= i_rst_n && c_ready;
        if (c_time_wr) begin
            r_time_wr  <= 1'b1;
            r_time_adr <= c_time_adr;
            r_time_be  <= c_time_be;
            r_time_dat <= c_time_dat;
        end
        else if (!i_rst_n || c_time_go) r_time_wr <= 1'b0;
    end : RUN

    /* verilator lint_off PINCONNECTEMPTY */
    md_cart u_md_cart (
        .i_clk         ( i_clk       ), .i_rst_n       ( i_rst_n      ), .o_ready       ( c_ready      ),
        .i_rd          ( c_cart_rd   ), .i_wr          ( c_cart_wr    ), .i_adr         ( c_cart_adr   ),
        .i_be          ( c_time_go ? r_time_be : c_cart_be ), .i_dat ( c_time_go ? r_time_dat : c_cart_wdat ),
        .o_dat         ( c_cart_dat  ), .o_dat_ready   ( c_cart_ready ),
        .i_time_wr     ( c_time_go   ), .i_time_adr    ( r_time_adr   ),
        .i_rom_mask    ( i_rom_mask  ), .o_rom_rd      (              ), .o_rom_adr     ( o_rom_adr    ),
        .i_rom_dat     ( i_rom_dat   ), .i_rom_ready   ( 1'b1         ),
        .o_bat_present (             ), .i_bat_adr     ( 15'd0        ), .i_bat_wr      ( 1'b0         ),
        .i_bat_dat     ( 16'd0       ), .o_bat_dat     (              ), .o_bat_dirty   (              ),
        .i_bat_clean   ( 1'b0        ) );

    s32x #( .SDRAM_BASE ( DDR_BASE ) ) u_s32x (
        .i_clk ( i_clk ), .i_rst_n ( r_run ), .i_reset_btn ( i_reset_btn ),
        .i_rom_wr ( 1'b0 ), .i_rom_adr ( 11'd0 ), .i_rom_dat ( 16'd0 ),
        .i_cart_n ( 1'b0 ), .o_cart_rd ( c_cart_rd ), .o_cart_wr ( c_cart_wr ), .o_cart_adr ( c_cart_adr ),
        .o_cart_be ( c_cart_be ), .o_cart_dat ( c_cart_wdat ), .i_cart_dat ( c_cart_dat ), .i_cart_ready ( c_cart_ready ),
        .o_time_wr ( c_time_wr ), .o_time_adr ( c_time_adr ), .o_time_be ( c_time_be ), .o_time_dat ( c_time_dat ),
        .i_ddr_rst_n ( i_rst_n ), .o_ddr_err ( c_err ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready ), .o_arlen ( arlen ),
        .i_rdata ( rdata ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wstrb ( wstrb ), .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_pix_ce ( o_pix_ce ), .o_hsync_n ( ), .o_vsync_n ( ), .o_de ( o_de ), .o_h40 ( o_h40 ),
        .o_r ( o_r ), .o_g ( o_g ), .o_b ( o_b ),
        .o_snd_tick ( o_snd_tick ), .o_snd_l ( o_snd_l ), .o_snd_r ( o_snd_r ),
        .i_pad1_type ( i_pad1_type ), .i_pad1 ( i_pad1 ), .i_pad2_type ( 2'd0 ), .i_pad2 ( 12'h000 ), .i_th ( 3'b111 ),
        .o_aden ( o_aden ), .o_sh2_retire ( o_sh2_retire ), .o_sh2_pc ( c_pc ), .o_halted ( o_halted ) );

    ss_axi_ddr_model #( .BASE ( DDR_BASE ), .BYTES ( 1 << 18 ), .RLAT ( 14 ), .RGAP ( 1 ), .WLAT ( 8 ) ) u_ddr (
        .i_clk ( i_clk ), .i_rst_n ( i_rst_n ),
        .i_araddr ( araddr ), .i_arid ( 6'd0 ), .i_arlen ( arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0 ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( 6'd0 ), .i_wstrb ( wstrb ), .i_wlast ( 1'b1 ), .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ) );
    /* verilator lint_on PINCONNECTEMPTY */

endmodule : s32x_play_top
`default_nettype wire
