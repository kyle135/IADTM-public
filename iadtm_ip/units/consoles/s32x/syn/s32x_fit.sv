//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_fit.sv
//  Module:      s32x_fit, s32x_fit_console
//  Description:
//      The 32X's fit trial (doc/S32X_SCOPE.md, section 5), for `make s32x_fit` only, out
//      of context: does the console fit the XC7Z020, and does it meet timing?
//
//        u_core          md_zed_core, the Mega Drive's whole board core. The Makefile
//                        builds it from a copy in which `md` is s32x_fit_console.
//          u_md          s32x_fit_console
//            u_s32x      the 32X as far as it is built: at Gate 2 all but its VDP, the
//                        PWM sound and the mixing
//            m_fb0, 1    the two frame buffers (128 KB each), which Gate 4 will connect
//
//      What has no place to go yet (the SDRAM's AXI port, the frame buffers) ends in
//      registers that the tools must keep, so that its paths are timed and nothing is
//      removed. MD_ONLY takes md_zed_core as it ships: the baseline for the same flow.
//
//      Gate 0's trial, before there was an `s32x`, is in the history of this file.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
`ifndef MD_ONLY
// The ports that md_zed_core connects on md, around an s32x
module s32x_fit_console
(
    input  wire           i_clk,
    input  wire           i_rst_n,
    output logic          o_ce_68k, o_ce_fm, o_ce_z80, o_ce_psg,
    output logic          o_cart_rd, o_cart_wr,
    output logic [21:1]   o_cart_adr,
    input  wire  [15:0]   i_cart_dat,
    input  wire           i_cart_ready,
    output logic [ 4:0]   o_dev_sel,
    output logic          o_dev_rd, o_dev_wr,
    output logic [15:1]   o_dev_adr,
    output logic [ 1:0]   o_dev_be,
    output logic [15:0]   o_dev_dat,
    input  wire           i_dev_ready,
    input  wire  [15:0]   i_time_dat,
    input  wire           i_exp_mem_en, i_exp_reg_en,
    output logic          o_exp_rd, o_exp_wr,
    output logic [23:1]   o_exp_adr,
    input  wire  [15:0]   i_exp_dat,
    input  wire           i_exp_ready,
    output logic          o_bd,
    output logic          o_pix_ce, o_hsync_n, o_vsync_n, o_de, o_h40,
    output logic [ 3:0]   o_r, o_g, o_b,
    output logic          o_psg_wr,
    output logic [ 7:0]   o_psg_dat,
    output logic          o_snd_tick,
    output logic signed [15:0] o_snd_l, o_snd_r,
    input  wire  [ 1:0]   i_pad1_type,
    input  wire  [11:0]   i_pad1,
    input  wire  [ 1:0]   i_pad2_type,
    input  wire  [11:0]   i_pad2,
    input  wire  [ 2:0]   i_th,
    output logic          o_mon_as_n, o_mon_rd_wr_n, o_mon_uds_n, o_mon_lds_n,
    output logic [23:1]   o_mon_adr,
    output logic [ 2:0]   o_mon_fc,
    output logic [15:0]   o_mon_dat,
    output logic          o_mon_dtack_n,
    output logic [ 3:0]   o_mon_region,
    output logic [ 2:0]   o_mon_ipl_n,
    output logic          o_halted
);
    // Registers in place of pins: a chain drives the inputs, the outputs end in r_out
    localparam int NI = 80 + 2*17 + 32 + 4 + 3;
    localparam int NO = 152 + 64;
    (* dont_touch = "yes" *) logic [NI-1:0] r_in;
    (* dont_touch = "yes" *) logic [NO-1:0] r_out;
    logic [152-1:0] w_axi;
    logic [63:0]    w_scan;
    always_ff @(posedge i_clk) begin
        r_in  <= {r_in[NI-2:0], i_cart_ready};
        r_out <= {w_scan, w_axi};
    end

    logic        w_time_wr;
    logic [ 7:1] w_time_adr;
    logic [ 1:0] w_time_be, w_cart_be;
    logic [15:0] w_time_dat, w_cart_dat;
    s32x u_s32x (
        .i_clk        ( i_clk        ), .i_rst_n      ( i_rst_n      ), .i_reset_btn  ( r_in[0]     ),
        .i_rom_wr     ( 1'b0         ), .i_rom_adr    ( 11'd0        ), .i_rom_dat    ( 16'd0       ),
        .i_cart_n     ( 1'b0         ),
        .o_cart_rd    ( o_cart_rd    ), .o_cart_wr    ( o_cart_wr    ), .o_cart_adr   ( o_cart_adr  ),
        .o_cart_be    ( w_cart_be    ), .o_cart_dat   ( w_cart_dat   ),
        .i_cart_dat   ( i_cart_dat   ), .i_cart_ready ( i_cart_ready ),
        .o_time_wr    ( w_time_wr    ), .o_time_adr   ( w_time_adr   ),
        .o_time_be    ( w_time_be    ), .o_time_dat   ( w_time_dat   ),
        .i_ddr_rst_n  ( i_rst_n      ), .o_ddr_err    ( w_axi[0]     ),
        .o_araddr     ( w_axi[32:1]  ), .o_arvalid    ( w_axi[33]    ), .i_arready    ( r_in[1]     ),
        .o_arlen      ( w_axi[37:34] ), .i_rdata      ( r_in[79:16]  ), .i_rresp      ( r_in[3:2]   ),
        .i_rlast      ( r_in[4]      ), .i_rvalid     ( r_in[5]      ), .o_rready     ( w_axi[38]   ),
        .o_awaddr     ( w_axi[70:39] ), .o_awvalid    ( w_axi[71]    ), .i_awready    ( r_in[6]     ),
        .o_wdata      ( w_axi[135:72]), .o_wstrb      ( w_axi[143:136]), .o_wvalid    ( w_axi[144]  ),
        .i_wready     ( r_in[7]      ), .i_bresp      ( r_in[9:8]    ), .i_bvalid     ( r_in[10]    ),
        .o_bready     ( w_axi[145]   ),
        .o_pix_ce     ( o_pix_ce     ), .o_hsync_n    ( o_hsync_n    ), .o_vsync_n    ( o_vsync_n   ),
        .o_de         ( o_de         ), .o_h40        ( o_h40        ),
        .o_r          ( o_r          ), .o_g          ( o_g          ), .o_b          ( o_b         ),
        .o_snd_tick   ( o_snd_tick   ), .o_snd_l      ( o_snd_l      ), .o_snd_r      ( o_snd_r     ),
        .i_pad1_type  ( i_pad1_type  ), .i_pad1       ( i_pad1       ),
        .i_pad2_type  ( i_pad2_type  ), .i_pad2       ( i_pad2       ), .i_th         ( i_th        ),
        .o_aden       ( w_axi[146]   ), .o_sh2_retire ( w_axi[148:147] ), .o_sh2_pc   (             ),
        .o_halted     ( o_halted     ));
    assign w_axi[151:149] = 3'd0;

    // The cartridge and the mapper's registers, as md_zed_core wants them
    assign o_dev_sel = {1'b0, w_time_wr, 3'b000};
    assign o_dev_wr  = w_time_wr;
    assign o_dev_adr = {8'd0, w_time_adr};
    assign o_dev_be  = w_time_wr ? w_time_be  : w_cart_be;
    assign o_dev_dat = w_time_wr ? w_time_dat : w_cart_dat;

    // The frame buffers, one written and one shown
    (* ram_style = "block" *) logic [31:0] m_fb0 [0:32767];
    (* ram_style = "block" *) logic [31:0] m_fb1 [0:32767];
    wire  [14:0] w_adr0 = r_in[94:80];
    wire  [14:0] w_adr1 = r_in[110:96];
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 4; b++) if (r_in[145 + b]) m_fb0[w_adr0][8*b +: 8] <= r_in[113 + 8*b +: 8];
        w_scan[31:0] <= m_fb0[w_adr0];
    end
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 4; b++) if (r_in[149 + b]) m_fb1[w_adr1][8*b +: 8] <= r_in[113 + 8*b +: 8];
        w_scan[63:32] <= m_fb1[w_adr1];
    end

    // Outputs of md that md_zed_core leaves open
    assign {o_ce_68k, o_ce_fm, o_ce_z80, o_ce_psg, o_dev_rd, o_exp_rd, o_exp_wr, o_bd, o_psg_wr} = '0;
    assign {o_mon_as_n, o_mon_rd_wr_n, o_mon_uds_n, o_mon_lds_n, o_mon_dtack_n} = '0;
    assign {o_exp_adr, o_psg_dat, o_mon_adr, o_mon_fc, o_mon_dat, o_mon_region, o_mon_ipl_n} = '0;
endmodule
`endif

module s32x_fit
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_p,              // Master clock, 53.693175 MHz
    input  wire           i_clk_codec_p,        // Half of it, in phase
    input  wire           i_clk_100_p,          // 100 MHz
    input  wire           i_locked,
    input  wire           i_rst_n,
    input  wire           i_ps_rst_n,
    //------------------------------------------//---------------------------------------
    // md_zed_core's board pins and AXI port    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_btn,
    input  wire  [7:0]    i_sw,
    output logic [7:0]    o_led,
    output logic [11:0]   o_vga,
    output logic          o_vga_hs, o_vga_vs,
    output wire           o_ac_bclk, o_ac_lrclk, o_ac_sdata, o_ac_scl_oen, o_ac_sda_oen,
    input  wire           i_ac_scl, i_ac_sda,
    inout  wire           io_usb1_dp, io_usb1_dn, io_usb2_dp, io_usb2_dn,
    output wire           o_sd_cs, o_sd_sclk, o_sd_mosi,
    input  wire           i_sd_miso,
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast, i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [3:0]    o_awlen,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic          o_wlast, o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    wire w_clk, w_clk_codec, w_clk_100;
    BUFG u_bufg       ( .I ( i_clk_p       ), .O ( w_clk       ) );
    BUFG u_bufg_codec ( .I ( i_clk_codec_p ), .O ( w_clk_codec ) );
    BUFG u_bufg_100   ( .I ( i_clk_100_p   ), .O ( w_clk_100   ) );

    md_zed_core u_core (
        .i_clk        ( w_clk        ), .i_clk_codec ( w_clk_codec  ),
        .i_clk_100    ( w_clk_100    ), .i_locked    ( i_locked     ),
        .i_rst_n      ( i_rst_n      ), .i_ps_rst_n  ( i_ps_rst_n   ),
        .i_btn        ( i_btn        ), .i_sw        ( i_sw         ),
        .o_led        ( o_led        ),
        .o_vga_r      ( o_vga[11:8]  ), .o_vga_g     ( o_vga[7:4]   ),
        .o_vga_b      ( o_vga[3:0]   ), .o_vga_hs    ( o_vga_hs     ),
        .o_vga_vs     ( o_vga_vs     ),
        .o_ac_bclk    ( o_ac_bclk    ), .o_ac_lrclk  ( o_ac_lrclk   ),
        .o_ac_sdata   ( o_ac_sdata   ), .o_ac_scl_oen( o_ac_scl_oen ),
        .i_ac_scl     ( i_ac_scl     ), .o_ac_sda_oen( o_ac_sda_oen ),
        .i_ac_sda     ( i_ac_sda     ),
        .io_usb1_dp   ( io_usb1_dp   ), .io_usb1_dn  ( io_usb1_dn   ),
        .io_usb2_dp   ( io_usb2_dp   ), .io_usb2_dn  ( io_usb2_dn   ),
        .o_sd_cs      ( o_sd_cs      ), .o_sd_sclk   ( o_sd_sclk    ),
        .o_sd_mosi    ( o_sd_mosi    ), .i_sd_miso   ( i_sd_miso    ),
        .o_araddr     ( o_araddr     ), .o_arvalid   ( o_arvalid    ),
        .i_arready    ( i_arready    ), .o_arlen     ( o_arlen      ),
        .i_rdata      ( i_rdata      ), .i_rresp     ( i_rresp      ),
        .i_rlast      ( i_rlast      ), .i_rvalid    ( i_rvalid     ),
        .o_rready     ( o_rready     ), .o_awaddr    ( o_awaddr     ),
        .o_awlen      ( o_awlen      ), .o_awvalid   ( o_awvalid    ),
        .i_awready    ( i_awready    ), .o_wdata     ( o_wdata      ),
        .o_wlast      ( o_wlast      ), .o_wvalid    ( o_wvalid     ),
        .i_wready     ( i_wready     ), .i_bresp     ( i_bresp      ),
        .i_bvalid     ( i_bvalid     ), .o_bready    ( o_bready     ),
        .o_run        (              ), .o_no_rom    (              ),
        .o_sd_loaded  (              ), .o_frame     (              ),
        .o_snd_l      (              ), .o_snd_r     (              ),
        .o_halted     (              ));
endmodule
`default_nettype wire
