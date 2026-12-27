//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_qk7_top.sv
//  Module:      tg16_qk7_top
//  Description:
//      The TurboDuo (iadtm_ip tg16 with CD_ENA, FEAT-049) on the QMTECH XC7K325T board, or
//      with TG16_SGX the SuperGrafx (FEAT-050): tg16_duo_board with its cartridge bus in the
//      DDR3 through the memory port (qk7_ddr3_hp, port 0), and
//        J11  Sipeed PMOD DVI: 640 x 480
//        J12  iCESugar PMOD-USBHOST: an SNES-style or XInput controller in either socket
//        J13  Digilent PmodSD: the card with the disc or the HuCard (make sd_image)
//        JP5  an I2S DAC module that makes its own master clock (as a PCM5102A): pin 5 its
//             SCK (held low), 7 BCK, 9 DIN, 11 LCK; ground on pin 1, 3.3 V on pin 3
//
//      Clocks: 21.47355 MHz for the console (50 MHz x 42.625 / 2 / 49.625; NTSC's is
//      21.47727, 0.017 % more). A console line of 682 of them is then exactly 794 pixels of
//      25 MHz, so qk7_line_scaler shows the picture without a frame buffer.
//      Sound: I2S of 64 bits a frame at master clock / 487 = 44,094 Hz, one CD sample a
//      frame, from adau1761_out: its codec setup goes nowhere and is told it was taken.
//
//      Pad: the controller's directions, A I, B II, Start Run, Select Select; Y X L R are
//      III-VI with the six-button pad.
//      SW2: reset (and the SD card read again: change cards with it).
//      SW3 held: Up and Down set the volume (zedboard_volume, 3 dB a step), Left and Right
//      the scanlines (zedboard_scanlines, none after configuration); the pad's directions
//      rest meanwhile. SW3 held as SW2 is let go: the six-button pad.
//      LEDs: D2 lit: the console runs (the DDR3 is ready and the card has been read). D3 lit
//      while the SD card is read, blinking on an error of the card or the DDR3. D7 changes
//      every 30 frames.
//      Over JTAG: make gpio. Written, 7:0 press the pad (Run Select II I Left Down Right
//      Up), 8 holds the reset, 9 slows the SD card to 2.68 MHz (for the next reset). Read,
//      see w_status.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_qk7_top
(   //------------------------------------------//---------------------------------------
    // Clock, buttons and LEDs                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    input  wire           i_sw2_n,              // SW2, 0 while pressed: reset
    input  wire           i_sw3_n,              // SW3, 0 while pressed: volume, scanlines
    output wire           o_led_d2_n,           // D2, D3, D7: lit by 0
    output wire           o_led_d3_n,
    output wire           o_led_d7_n,
    //------------------------------------------//---------------------------------------
    // Sipeed PMOD DVI in J11                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_tmds_clk_p,
    output wire           o_tmds_clk_n,
    output wire  [2:0]    o_tmds_d_p,           // [2] red, [1] green, [0] blue
    output wire  [2:0]    o_tmds_d_n,
    //------------------------------------------//---------------------------------------
    // PMOD-USBHOST in J12                      // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // USB-1 (top socket)
    inout  wire           io_usb1_dn,
    inout  wire           io_usb2_dp,           // USB-2 (bottom socket)
    inout  wire           io_usb2_dn,
    //------------------------------------------//---------------------------------------
    // PmodSD in J13 (SPI)                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    output wire           o_sd_sclk,
    //------------------------------------------//---------------------------------------
    // I2S DAC on JP5                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_i2s_sck,            // Low: the module makes its master clock
    output wire           o_i2s_bck,
    output wire           o_i2s_din,
    output wire           o_i2s_lck,
    //------------------------------------------//---------------------------------------
    // DDR3                                     // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire  [15:0]   ddr3_dq,
    inout  wire  [1:0]    ddr3_dqs_p,
    inout  wire  [1:0]    ddr3_dqs_n,
    output wire  [13:0]   ddr3_addr,
    output wire  [2:0]    ddr3_ba,
    output wire           ddr3_ras_n,
    output wire           ddr3_cas_n,
    output wire           ddr3_we_n,
    output wire           ddr3_reset_n,
    output wire  [0:0]    ddr3_ck_p,
    output wire  [0:0]    ddr3_ck_n,
    output wire  [0:0]    ddr3_cke,
    output wire  [1:0]    ddr3_dm,
    output wire  [0:0]    ddr3_odt
);

`ifdef TG16_SGX
    localparam bit        CD_ENA  = 1'b0;       // The SuperGrafx: a HuCard in the DDR3, no disc
    localparam bit        SGX_ENA = 1'b1;
`else
    localparam bit        CD_ENA  = 1'b1;       // The TurboDuo
    localparam bit        SGX_ENA = 1'b0;
`endif
    localparam int BLINK_FRAMES = 30;

    //-----------------------------------------------------------------------------------
    // Clocks and resets
    //-----------------------------------------------------------------------------------
    wire                  w_clk_25, w_clk_125, w_clk_200, w_rst25_n;
    wire                  w_clk, w_locked;      // The console's
    wire                  w_fclk_resetn;        // The DDR3 is ready, on w_clk

    qk7_clk_rst u_clk_rst
    (   .i_clk_50 ( i_clk_50 ), .o_clk_25 ( w_clk_25 ), .o_clk_200 ( w_clk_200 ),
        .o_clk_app ( ), .o_clk_125 ( w_clk_125 ), .o_locked ( ), .o_rst_n ( w_rst25_n ));

    qk7_console_clk #( .MULT ( 42.625 ), .DIV ( 2 ), .OUT_DIV ( 49.625 ), .SIM_HALF_NS ( 23.284457 ) )
    u_console_clk ( .i_clk_50 ( i_clk_50 ), .o_clk ( w_clk ), .o_locked ( w_locked ));

    wire  [63:0]          w_remote;             // Written over JTAG
    (* ASYNC_REG = "TRUE" *) logic [1:0][3:0] r_in_s = '0;    // {locked, DDR3 ready, SW3, SW2}
    logic [3:0]           r_rst_sr = '0;
    wire                  w_rst_n = r_rst_sr[3];
    wire                  w_sw3   = r_in_s[1][1];
    logic                 r_six;                // SW3 held as the reset ended
    logic                 r_sd_slow;

    always_ff @(posedge w_clk) begin : RESET
        r_in_s <= {r_in_s[0], {w_locked, w_fclk_resetn, !i_sw3_n, !i_sw2_n}};
        if (r_in_s[1][0] || w_remote[8] || !r_in_s[1][2] || !r_in_s[1][3]) r_rst_sr <= '0;
        else                                                 r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        if (!w_rst_n) begin r_six <= w_sw3; r_sd_slow <= w_remote[9]; end
    end : RESET

    //-----------------------------------------------------------------------------------
    // The controllers: {Start, Select, R, L, X, Y, A, B, Right, Left, Down, Up}
    //-----------------------------------------------------------------------------------
    wire  [11:0]          w_usb1, w_usb2;
    wire  [1:0]           w_usb_present;
    wire  [11:0]          w_usb = w_usb1 | w_usb2;
    wire  [3:0]           w_dir = w_sw3 ? 4'd0 : w_usb[3:0];

    zedboard_usb_pad #( .CLK_IN_MHZ ( 50 ) ) u_usb_pad
    (   .i_clk_100 ( i_clk_50 ), .i_clk ( w_clk ),
        .io_usb1_dp ( io_usb1_dp ), .io_usb1_dn ( io_usb1_dn ),
        .io_usb2_dp ( io_usb2_dp ), .io_usb2_dn ( io_usb2_dn ),
        .o_pad1 ( w_usb1 ), .o_pad2 ( w_usb2 ), .o_present ( w_usb_present ),
        .o_p1 ( ), .o_p2 ( ), .o_two ( ));      // One pad port: either controller plays

    // tg16's order: Run Select II I Left Down Right Up
    wire  [7:0]           w_pad  = w_remote[7:0] |
                                   {w_usb[11], w_usb[10], w_usb[4], w_usb[5],
                                    w_dir[2], w_dir[1], w_dir[3], w_dir[0]};
    wire  [3:0]           w_pad6 = {w_usb[9], w_usb[8], w_usb[7], w_usb[6]};    // VI V IV III

    //-----------------------------------------------------------------------------------
    // The TurboDuo
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b;
    wire                  w_hs, w_vs, w_de, w_frame;
    wire signed [15:0]    w_audio_l, w_audio_r, w_out_l, w_out_r;
    wire                  w_disc, w_sd_busy, w_sd_err, w_ddr_err, w_port_err;
    wire  [2:0]           w_sd_err_code;
    wire  [1:0]           w_cd_state;
    wire                  w_hdr_asked, w_hdr_done, w_hdr_ok;
    wire  [15:0]          w_sectors;
    wire  [19:0]          w_lba;
    wire                  w_ld_busy, w_ld_loaded;
    wire  [31:0]          w_araddr, w_awaddr;
    wire  [3:0]           w_arlen, w_awlen;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire                  w_awvalid, w_awready, w_wlast, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [7:0]           w_wstrb;
    wire  [1:0]           w_rresp, w_bresp;

    tg16_duo_board #(.CD_ENA(CD_ENA), .SGX_ENA(SGX_ENA)) u_board (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_pad          ( w_pad             ),
        .i_pad6         ( w_pad6            ),
        .i_pad6_ena     ( r_six             ),
        .i_sgx          ( 1'b1              ),
        .o_vga_hs       ( w_hs              ),
        .o_vga_vs       ( w_vs              ),
        .o_vga_de       ( w_de              ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_audio_left   ( w_audio_l         ),
        .o_audio_right  ( w_audio_r         ),
        .o_frame        ( w_frame           ),
        .o_gpio         (                   ),
        .o_sd_cs        ( o_sd_cs           ),
        .o_sd_sclk      ( o_sd_sclk         ),
        .o_sd_mosi      ( o_sd_mosi         ),
        .i_sd_miso      ( i_sd_miso         ),
        .i_sd_slow      ( r_sd_slow         ),
        .o_disc         ( w_disc            ),
        .o_sd_busy      ( w_sd_busy         ),
        .o_sd_err       ( w_sd_err          ),
        .o_sd_err_code  ( w_sd_err_code     ),
        .o_ddr_err      ( w_ddr_err         ),
        .o_cd_play_state( w_cd_state        ),
        .o_sd_v2        (                   ),
        .o_sd_hc        (                   ),
        .o_hdr_asked    ( w_hdr_asked       ),
        .o_hdr_done     ( w_hdr_done        ),
        .o_hdr_ok       ( w_hdr_ok          ),
        .o_sectors      ( w_sectors         ),
        .o_lba          ( w_lba             ),
        .o_ld_busy      ( w_ld_busy         ),
        .o_ld_loaded    ( w_ld_loaded       ),
        .o_hucard       (                   ),
        .o_araddr       ( w_araddr          ), .o_arvalid ( w_arvalid ), .i_arready ( w_arready ),
        .o_arlen        ( w_arlen           ),
        .i_rdata        ( w_rdata           ), .i_rresp   ( w_rresp   ), .i_rlast   ( w_rlast   ),
        .i_rvalid       ( w_rvalid          ), .o_rready  ( w_rready  ),
        .o_awlen        ( w_awlen           ), .o_wlast   ( w_wlast   ),
        .o_awaddr       ( w_awaddr          ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata        ( w_wdata           ), .o_wstrb   ( w_wstrb   ),
        .o_wvalid       ( w_wvalid          ), .i_wready  ( w_wready  ),
        .i_bresp        ( w_bresp           ), .i_bvalid  ( w_bvalid  ), .o_bready  ( w_bready  ));

    //-----------------------------------------------------------------------------------
    // Memory: the DDR3 through port 0. The board's BASE, 1000_0000h, is 0 here (256 MB).
    //-----------------------------------------------------------------------------------
    wire  [63:0]          w_status = {w_sectors, w_usb_present, w_frame, w_locked, w_usb,
                                      w_disc, w_hdr_ok, w_hdr_done, w_hdr_asked, w_sd_busy, w_sd_err,
                                      w_ddr_err, w_sd_err_code, w_cd_state, w_lba};
    qk7_ddr3_hp u_mem (
        .i_aclk        ( w_clk     ),
        .i_hp0_araddr  ( w_araddr  ), .i_hp0_arid ( 6'd0 ), .i_hp0_arlen ( w_arlen ),
        .i_hp0_arsize  ( 2'b11     ), .i_hp0_arburst ( 2'b01 ), .i_hp0_arvalid ( w_arvalid ),
        .o_hp0_arready ( w_arready ), .o_hp0_rdata ( w_rdata ), .o_hp0_rid ( ),
        .o_hp0_rresp   ( w_rresp   ), .o_hp0_rlast ( w_rlast ), .o_hp0_rvalid ( w_rvalid ),
        .i_hp0_rready  ( w_rready  ),
        .i_hp0_awaddr  ( w_awaddr  ), .i_hp0_awid ( 6'd0 ), .i_hp0_awlen ( w_awlen ),
        .i_hp0_awsize  ( 2'b11     ), .i_hp0_awburst ( 2'b01 ), .i_hp0_awvalid ( w_awvalid ),
        .o_hp0_awready ( w_awready ), .i_hp0_wdata ( w_wdata ), .i_hp0_wid ( 6'd0 ),
        .i_hp0_wstrb   ( w_wstrb   ), .i_hp0_wlast ( w_wlast ), .i_hp0_wvalid ( w_wvalid ),
        .o_hp0_wready  ( w_wready  ), .o_hp0_bid ( ), .o_hp0_bresp ( w_bresp ),
        .o_hp0_bvalid  ( w_bvalid  ), .i_hp0_bready ( w_bready ),
        // Port 1 is not used
        .i_hp1_araddr  ( 32'd0 ), .i_hp1_arid ( 6'd0 ), .i_hp1_arlen ( 4'd0 ),
        .i_hp1_arsize  ( 2'b11 ), .i_hp1_arburst ( 2'b01 ), .i_hp1_arvalid ( 1'b0 ),
        .o_hp1_arready (       ), .o_hp1_rdata ( ), .o_hp1_rid ( ), .o_hp1_rresp ( ),
        .o_hp1_rlast   (       ), .o_hp1_rvalid ( ), .i_hp1_rready ( 1'b1 ),
        .i_hp1_awaddr  ( 32'd0 ), .i_hp1_awid ( 6'd0 ), .i_hp1_awlen ( 4'd0 ),
        .i_hp1_awsize  ( 2'b11 ), .i_hp1_awburst ( 2'b01 ), .i_hp1_awvalid ( 1'b0 ),
        .o_hp1_awready (       ), .i_hp1_wdata ( 64'd0 ), .i_hp1_wid ( 6'd0 ),
        .i_hp1_wstrb   ( 8'd0  ), .i_hp1_wlast ( 1'b0 ), .i_hp1_wvalid ( 1'b0 ),
        .o_hp1_wready  (       ), .o_hp1_bid ( ), .o_hp1_bresp ( ), .o_hp1_bvalid ( ),
        .i_hp1_bready  ( 1'b1  ),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
        .o_fclk_resetn ( w_fclk_resetn ), .i_gpio ( w_status ), .o_gpio ( w_remote ),
        .i_clk_200     ( w_clk_200 ), .i_mig_rst_n ( w_rst25_n ), .o_err ( w_port_err ),
        .ddr3_dq, .ddr3_dqs_p, .ddr3_dqs_n, .ddr3_addr, .ddr3_ba, .ddr3_ras_n, .ddr3_cas_n,
        .ddr3_we_n, .ddr3_reset_n, .ddr3_ck_p, .ddr3_ck_n, .ddr3_cke, .ddr3_dm, .ddr3_odt);

    //-----------------------------------------------------------------------------------
    // Picture: scanlines on the console's lines, then 640 x 480
    //-----------------------------------------------------------------------------------
    wire  [23:0]          w_scan_rgb, w_dvi_rgb;
    wire                  w_scan_hs, w_scan_vs, w_scan_de, w_dvi_hs, w_dvi_vs, w_dvi_de;

    zedboard_scanlines #( .CLK_HZ ( 21_473_552 ), .W ( 8 ), .START ( 4'd0 ) ) u_scanlines (
        .i_clk ( w_clk ), .i_mode ( 1'b1 ),
        .i_up ( w_sw3 && w_usb[3] ), .i_down ( w_sw3 && w_usb[2] ),
        .i_rgb ( {w_r, w_g, w_b} ), .i_hsync ( w_hs ), .i_vsync ( w_vs ), .i_de ( w_de ),
        .o_rgb ( w_scan_rgb ), .o_hsync ( w_scan_hs ), .o_vsync ( w_scan_vs ), .o_de ( w_scan_de ),
        .o_level ( ), .o_bar ( ));

    qk7_line_scaler #( .H_TOTAL ( 794 ), .V_TOTAL ( 526 ), .V_OFFSET ( 36 ) ) u_scaler (
        .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_ce ( 1'b1 ), .i_de ( w_scan_de ),
        .i_hsync ( w_scan_hs ), .i_vsync ( w_scan_vs ), .i_rgb ( w_scan_rgb ),
        .i_pclk ( w_clk_25 ), .i_prst_n ( w_rst25_n ), .o_rgb ( w_dvi_rgb ),
        .o_hsync ( w_dvi_hs ), .o_vsync ( w_dvi_vs ), .o_de ( w_dvi_de ), .o_resync ( ));

    qk7_dvi_out u_dvi (
        .i_clk ( w_clk_25 ), .i_clk_5x ( w_clk_125 ), .i_rst_n ( w_rst25_n ),
        .i_rgb ( w_dvi_rgb ), .i_hsync ( w_dvi_hs ), .i_vsync ( w_dvi_vs ), .i_de ( w_dvi_de ),
        .o_tmds_clk_p, .o_tmds_clk_n, .o_tmds_d_p, .o_tmds_d_n);

    //-----------------------------------------------------------------------------------
    // Sound
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen;

    zedboard_volume #( .CLK_HZ ( 21_473_552 ) ) u_volume (
        .i_clk ( w_clk ), .i_mode ( w_sw3 ), .i_up ( w_usb[0] ), .i_down ( w_usb[1] ),
        .i_left ( w_audio_l ), .i_right ( w_audio_r ), .o_left ( w_out_l ), .o_right ( w_out_r ),
        .o_level ( ), .o_bar ( ));

    adau1761_out #( .FRAME_CLKS ( 487 ) , .PLL_ENA ( 1'b1 ) ) u_i2s (
        .i_clk ( w_clk ), .i_rst_n ( w_rst_n ), .i_left ( w_out_l ), .i_right ( w_out_r ),
        .o_bclk ( o_i2s_bck ), .o_lrclk ( o_i2s_lck ), .o_sdata ( o_i2s_din ),
        .o_scl_oen ( w_scl_oen ), .i_scl ( w_scl_oen ), .o_sda_oen ( ), .i_sda ( 1'b0 ),
        .o_ready ( ), .o_error ( ));
    assign o_i2s_sck = 1'b0;

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_frame_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_port_err_s = '0;     // From the controller's clock
    logic [22:0]          r_fast = '0;                          // Error blink, 0.2 s a half
    logic [2:0]           r_led  = '0;                          // {D7, D3, D2}

    always_ff @(posedge w_clk) begin : LEDS
        r_frame_q    <= w_frame;
        r_port_err_s <= {r_port_err_s[0], w_port_err};
        r_fast       <= r_fast + 23'd1;
        if (!w_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_frame != r_frame_q) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        r_led <= {r_blink, (w_sd_err || w_ddr_err || r_port_err_s[1]) ? r_fast[22] : (w_sd_busy || w_ld_busy),
                  w_rst_n && !w_ld_busy};
    end : LEDS
    assign {o_led_d7_n, o_led_d3_n, o_led_d2_n} = ~r_led;

    wire                  w_unused_ok = &{1'b0, w_ld_loaded, w_remote[63:10]};

endmodule : tg16_qk7_top
`default_nettype wire
