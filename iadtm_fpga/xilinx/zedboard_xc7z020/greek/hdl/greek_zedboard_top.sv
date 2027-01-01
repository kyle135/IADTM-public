//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_zedboard_top.sv
//  Module:      greek_zedboard_top
//  Description:
//      Greek (iadtm_ip/units/consoles/greek) on the ZedBoard: the program from the boot ROM, its
//      picture on the 12-bit VGA port (the top 4 bits of each colour). The processing system is
//      there for its DDR only: Greek's 64 MB are at 0x1000_0000. Greek stays in reset until
//      ps7_post_config has opened the way there (make program). The board's 100 MHz is Greek's
//      clock as it is.
//
//      Sound goes through the ADAU1761 codec to the headphone and line-out jacks, 48.8 kHz. The codec's
//      clock is 25 MHz, a quarter of Greek's, so its frame of 512 clocks is just one pair of samples.
//
//      SW6 up: BTNU / BTND are the volume (zedboard_volume); SW5 up: every second line is darker, for an
//      interlaced look, and BTNU / BTND say how much (zedboard_scanlines). The LEDs show the level as a
//      bar then, not what is below. On the other consoles of this board SW5 is the volume and SW6 the lines.
//
//      Pads: USB controllers on the PMOD-USBHOST in JC (zedboard_usb_pad). The board's BTNU, BTND, BTNL and
//      BTNR are pad 1's directions too, and SW7 its Start.
//
//      BTNC: reset. LD0 blinks every 30 pictures; LD1 a dot came too late; LD2 a bus cycle went
//      where nothing is, or the DDR answered with an error; LD3 the SH-2 is running; LD4 the codec is set up; LD5 it never answered; LD6 a USB controller is there; LD7 out of reset. LD1 and LD2 stay on until
//      reset.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
`include "greek_zedboard_hex.svh"                // GREEK_ZED_HEX (make)
module greek_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:4]    i_sw,                 // SW7: Start, SW6: volume, SW5: lines, SW4: no dithering
    inout  wire           io_usb1_dp,           // PMOD-USBHOST in JC
    inout  wire           io_usb1_dn,
    inout  wire           io_usb2_dp,
    inout  wire           io_usb2_dn,
    output logic [7:0]    o_led,                // LD7-LD0
    output logic [3:0]    o_vga_r,
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs,
    output wire           o_ac_mclk,            // The codec's clock, 25 MHz
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,           // To its DACs
    output wire           o_ac_adr0,            // I2C address bits: 1, 1 = 0x3B
    output wire           o_ac_adr1,
    inout  wire           io_ac_scl,
    inout  wire           io_ac_sda
);
    logic [15:0]          r_rst_sr = 16'd0;     // Reset at the start and with BTNC
    logic [1:0]           r_btn    = 2'b11;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_ps     = 2'b00;     // The processing system is set up
    wire                  w_ps;
    wire                  w_rst_n  = r_rst_sr[15];
    wire                  w_hs_n, w_vs_n, w_underflow, w_fault, w_retire;
    wire  [23:0]          w_rgb;
    wire  [31:0]          w_araddr, w_awaddr;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire  [3:0]           w_arlen;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [1:0]           w_arid;
    wire  [5:0]           w_rid;
    wire  [1:0]           w_rresp, w_bresp;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [7:0]           w_wstrb;
    logic                 r_vs_n, r_blink;
    wire  signed [15:0]   w_left, w_right;
    wire                  w_sound, w_clk_ac, w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;
    logic [1:0]           r_div = 2'd0;
    logic                 r_new;                // Changes with each pair of samples
    (* ASYNC_REG = "TRUE" *)
    logic [2:0]           r_new_ac;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_rst_ac;
    logic signed [15:0]   r_left, r_right;
    wire  signed [15:0]   w_loud_l, w_loud_r;   // After the volume
    (* ASYNC_REG = "TRUE" *)
    logic [1:0][6:0]      r_in = '0;            // {SW7-SW5, buttons}
    wire  [2:0]           w_sw = r_in[1][6:4];
    wire  [3:0]           w_btn = r_in[1][3:0];
    wire                  w_adjust = w_sw[1] || w_sw[0];
    wire  [11:0]          w_p1, w_p2;
    wire  [1:0]           w_present;
    wire                  w_two;
    wire  [31:0]          w_sticks;
    logic [31:0]          r_pads;
    wire  [7:0]           w_vol_bar, w_scan_bar;
    wire  [23:0]          w_scan_rgb;
    wire                  w_de, w_scan_hs, w_scan_vs, w_scan_de;
    wire  [11:0]          w_vga_rgb;            // Four bits a colour
    wire                  w_vga_hs, w_vga_vs;
    logic [4:0]           r_pictures;
    logic [19:0]          r_quiet;              // Clocks since the SH-2's last instruction

    always_ff @(posedge i_clk_100) begin : RESET
        r_btn    <= {r_btn[0], i_btn_c};
        r_ps     <= {r_ps[0], w_ps};
        r_rst_sr <= (r_btn[1] || !r_ps[1]) ? 16'd0 : {r_rst_sr[14:0], 1'b1};
    end : RESET

    greek #( .HEX_FILE ( `GREEK_ZED_HEX ) ) u_greek (
        .i_clk       ( i_clk_100   ), .i_rst_n  ( w_rst_n  ),
        .o_pix_ce    (             ), .o_hs_n   ( w_hs_n   ), .o_vs_n ( w_vs_n ),
        .o_de        ( w_de        ), .o_rgb    ( w_rgb    ), .i_pads   ( r_pads  ), .i_sticks ( w_sticks ),
        .o_left      ( w_left      ), .o_right  ( w_right  ), .o_sound ( w_sound ),
        .o_araddr    ( w_araddr    ), .o_arid   ( w_arid    ), .o_arlen ( w_arlen ), .o_arvalid ( w_arvalid ),
        .i_arready   ( w_arready   ), .i_rdata  ( w_rdata   ), .i_rid   ( w_rid[1:0] ), .i_rresp  ( w_rresp   ),
        .i_rlast     ( w_rlast     ), .i_rvalid ( w_rvalid  ), .o_rready ( w_rready ),
        .o_awaddr    ( w_awaddr    ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata     ( w_wdata     ), .o_wstrb  ( w_wstrb   ), .o_wvalid ( w_wvalid ), .i_wready ( w_wready ),
        .i_bresp     ( w_bresp     ), .i_bvalid ( w_bvalid  ), .o_bready ( w_bready ),
        .o_underflow ( w_underflow ), .o_fault  ( w_fault  ),
        .o_pc        (             ), .o_retire ( w_retire ));

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( i_clk_100 ),
        .i_araddr  ( w_araddr  ), .i_arid   ( {4'd0, w_arid} ), .i_arlen  ( w_arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid    ( w_rid     ), .o_rresp ( w_rresp ), .o_rlast ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid   ( 6'd0      ), .i_awlen ( 4'd0    ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid    ( 6'd0      ), .i_wstrb ( w_wstrb ), .i_wlast ( 1'b1   ),
        .i_wvalid  ( w_wvalid  ), .o_wready ( w_wready  ),
        .o_bid     (           ), .o_bresp  ( w_bresp   ), .o_bvalid ( w_bvalid ), .i_bready ( w_bready ),
        .o_fclk_resetn ( w_ps  ), .i_gpio   ( 64'd0     ), .o_gpio  (          ));

    //-----------------------------------------------------------------------------------
    // Sound. A pair stays for 2048 clocks, so it is still when r_new has come over
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk_100) begin : CODEC_CLOCK
        r_div <= r_div + 2'd1;
        if (!w_rst_n)     r_new <= 1'b0;
        else if (w_sound) r_new <= !r_new;
    end : CODEC_CLOCK

    always_ff @(posedge w_clk_ac) begin : CODEC_SIDE
        r_rst_ac <= {r_rst_ac[0], w_rst_n};
        r_new_ac <= {r_new_ac[1:0], r_new};
        if (r_new_ac[2] != r_new_ac[1]) begin
            r_left  <= w_left;
            r_right <= w_right;
        end
    end : CODEC_SIDE

    // SW6 up: BTNU / BTND, 3 dB a step, from a sixteenth (-24 dB)
    zedboard_volume #( .CLK_HZ ( 25_000_000 ), .START ( 4'd7 ) ) u_volume (
        .i_clk     ( w_clk_ac  ), .i_mode    ( i_sw[6]     ), .i_up      ( i_btn[3]    ), .i_down ( i_btn[2] ),
        .i_left    ( r_left    ), .i_right   ( r_right     ), .o_left    ( w_loud_l    ), .o_right ( w_loud_r ),
        .o_level   (           ), .o_bar     ( w_vol_bar   ));

    adau1761_out #( .AVERAGE ( 1'b0 ) ) u_codec (
        .i_clk     ( w_clk_ac  ), .i_rst_n   ( r_rst_ac[1] ),
        .i_left    ( w_loud_l  ), .i_right   ( w_loud_r    ),
        .o_bclk    ( o_ac_bclk ), .o_lrclk   ( o_ac_lrclk  ), .o_sdata ( o_ac_sdata ),
        .o_scl_oen ( w_scl_oen ), .i_scl     ( io_ac_scl   ), .o_sda_oen ( w_sda_oen ), .i_sda ( io_ac_sda ),
        .o_ready   ( w_ac_ready ), .o_error  ( w_ac_error  ));
    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;
`ifdef XILINX_VIVADO
    BUFG u_bufg_ac ( .I ( r_div[1] ), .O ( w_clk_ac ) );
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (
        .C ( w_clk_ac ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign w_clk_ac  = r_div[1];
    assign o_ac_mclk = w_clk_ac;
`endif

    //-----------------------------------------------------------------------------------
    // Pads, and the lines' darkness: with SW5 up, BTNU / BTND, unless they are the volume
    //-----------------------------------------------------------------------------------
    zedboard_usb_pad u_usb_pad (
        .i_clk_100 ( i_clk_100 ), .i_clk     ( i_clk_100   ),
        .io_usb1_dp, .io_usb1_dn, .io_usb2_dp, .io_usb2_dn,
        .o_pad1    (           ), .o_pad2    (             ), .o_present ( w_present  ),
        .o_p1      ( w_p1      ), .o_p2      ( w_p2        ), .o_two     ( w_two      ), .o_sticks ( w_sticks ));

    always_ff @(posedge i_clk_100) begin : PADS
        r_in   <= {r_in[0], {i_sw[7:5], i_btn}};
        r_pads <= {w_two, 3'd0, w_p2,
                   1'b1, 1'b1, 2'd0, w_p1 | {w_sw[2], 7'd0, w_btn[0], w_btn[1], w_btn[2] && !w_adjust, w_btn[3] && !w_adjust}};
    end : PADS

    zedboard_scanlines #( .CLK_HZ ( 100_000_000 ), .W ( 8 ) ) u_scanlines (
        .i_clk     ( i_clk_100 ), .i_mode    ( i_sw[5]     ), .i_up      ( w_btn[3] && !w_sw[1] ), .i_down ( w_btn[2] && !w_sw[1] ),
        .i_rgb     ( w_rgb     ), .i_hsync   ( w_hs_n      ), .i_vsync   ( w_vs_n      ), .i_de   ( w_de      ),
        .o_rgb     ( w_scan_rgb ), .o_hsync  ( w_scan_hs   ), .o_vsync   ( w_scan_vs   ), .o_de   ( w_scan_de ),
        .o_level   (           ), .o_bar     ( w_scan_bar  ));

    // Eight bits a colour as a pattern of the port's four. SW4 up: the low four are dropped
    zedboard_dither #( .DOT_CLOCKS ( 4 ) ) u_dither (
        .i_clk     ( i_clk_100 ), .i_flat    ( i_sw[4]     ),
        .i_rgb     ( w_scan_rgb ), .i_hsync  ( w_scan_hs   ), .i_vsync   ( w_scan_vs   ), .i_de   ( w_scan_de ),
        .o_rgb     ( w_vga_rgb ), .o_hsync   ( w_vga_hs    ), .o_vsync   ( w_vga_vs    ));

    always_ff @(posedge i_clk_100) begin : PINS
        {o_vga_r, o_vga_g, o_vga_b} <= w_vga_rgb;
        o_vga_hs <= w_vga_hs;
        o_vga_vs <= w_vga_vs;
        if (w_sw[1])      o_led <= w_vol_bar;
        else if (w_sw[0]) o_led <= w_scan_bar;
        else o_led <= {w_rst_n, |w_present, w_ac_error, w_ac_ready, w_rst_n && !(&r_quiet), w_fault, w_underflow, r_blink};
    end : PINS

    always_ff @(posedge i_clk_100) begin : LIGHTS
        r_vs_n <= w_vs_n;
        if (!w_rst_n) begin
            r_pictures <= 5'd0;
            r_blink    <= 1'b0;
            r_quiet    <= '1;
        end
        else begin
            if (r_vs_n && !w_vs_n) begin
                r_pictures <= (r_pictures == 5'd29) ? 5'd0 : r_pictures + 5'd1;
                if (r_pictures == 5'd29) r_blink <= !r_blink;
            end
            if (w_retire)        r_quiet <= '0;
            else if (!(&r_quiet)) r_quiet <= r_quiet + 1'b1;
        end
    end : LIGHTS
endmodule : greek_zedboard_top
`default_nettype wire
