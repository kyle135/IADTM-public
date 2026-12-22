//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_duo_zedboard_top.sv
//  Module:      tg16_duo_zedboard_top
//  Description:
//      The TurboDuo (iadtm_ip tg16 with CD_ENA, FEAT-049) on the ZedBoard: tg16_duo_board
//      with its cartridge bus in the PS DDR over S_AXI_HP0 and its disc on a Digilent
//      PmodSD in JA, the line-doubled picture on the VGA port, the sound through the
//      ADAU1761 at CD audio's rate, and the buttons and switches as the pad.
//
//      Before use: make program DUO=1 TG16_ROM=<Super System Card 3.0> runs ps7_init (the
//      DDR), writes the System Card (sw/tg16_cart_image.py, 1 MB) to DDR 0x1000_0000,
//      loads the bitstream and releases the PL (ps7_post_config). The SD card holds the
//      disc image from tg16_cd_image.py, raw from block 0, or an image from make sd_image:
//      a HuCard of up to 1 MB, or the System Card and a disc (tg16_duo_board). The console
//      is held in reset until the PS has released FCLK_RESET0_N and the card has been read.
//
//      Clock: an MMCM makes the 21.477 MHz master clock from GCLK, as the HuCard build.
//      Pad: BTNU / BTND / BTNL / BTNR the directions, SW0 I, SW1 II, SW7 Run
//      (up = held). BTNC: reset (and the SD card set up again: change discs with it).
//      Six-button pad: hold BTNU while BTNC is pressed and released; SW2-SW5 are then
//      III-VI.
//      USB pad (zedboard_usb_pad): an SNES-style USB controller in either socket of an
//      iCESugar PMOD-USBHOST in JC, beside the buttons and switches (either presses):
//      A I, B II, Start Run, Select Select, and Y X L R III-VI with the six-button pad.
//      Plug it in at any time.
//      Remote (sw/tg16_remote.tcl, xsdb): the PS GPIO's EMIO pins press the pad, hold the
//      reset and read the disc status, for tests without hands. Zero unless xsdb drives it.
//      Audio: the mix of PSG, CD audio and ADPCM through adau1761_out, its core clock from
//      its PLL at 1024 x fs, fs = master clock / 487 = 44,101 Hz: one CD sample a frame,
//      no resampling. MCLK is the master clock.
//      LEDs: LD0 blinks every 30 frames, LD1 the SD card is set up (a disc in the drive),
//      LD2 the SD card is being read, LD3 the SD card failed, LD4 the DDR failed or never
//      answered (has ps7_init run?), LD5 the codec is set up, LD6 the pad is a six-button
//      one, LD7 MMCM locked.
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      Select is on the USB controllers only.
//      Volume (zedboard_volume; not with the six-button pad): with SW5 up, BTNU / BTND step
//      it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration) instead of
//      the pad's Up and Down, and the LEDs show the level as a bar. SW4 up as the reset ends: the SD clock after setup is 2.68 MHz, not 5.37.
//      OLED: the card, the disc header, sectors asked, the last LBA, CD audio, the volume
//      and the DDR (zedboard_oled_text); a P at the end of the first line is the USB pad.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_duo_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // OLED (SSD1306, 128 x 32)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_oled_sclk,
    output wire           o_oled_sdin,
    output wire           o_oled_dc,
    output wire           o_oled_res_n,
    output wire           o_oled_vdd_n,
    output wire           o_oled_vbat_n,
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    o_vga_r,
    output wire  [3:0]    o_vga_g,
    output wire  [3:0]    o_vga_b,
    output wire           o_vga_hs,
    output wire           o_vga_vs,
    //------------------------------------------//---------------------------------------
    // Digilent PmodSD in JA (SPI mode)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,              // JA1 CS
    output wire           o_sd_mosi,            // JA2 MOSI (card CMD)
    input  wire           i_sd_miso,            // JA3 MISO (card DAT0)
    output wire           o_sd_sclk,            // JA4 SCLK
    //------------------------------------------//---------------------------------------
    // iCESugar PMOD-USBHOST in JC              // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // JC2: top socket D+
    inout  wire           io_usb1_dn,           // JC8: top socket D-
    inout  wire           io_usb2_dp,           // JC1: bottom socket D+
    inout  wire           io_usb2_dn,           // JC7: bottom socket D-
    //------------------------------------------//---------------------------------------
    // ADAU1761 audio codec                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_ac_mclk,            // Master clock, forwarded
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,           // To the DACs
    output wire           o_ac_adr0,            // I2C address bits: 1, 1 = 0x3B
    output wire           o_ac_adr1,
    inout  wire           io_ac_scl,
    inout  wire           io_ac_sda
);

    localparam int BLINK_FRAMES = 30;

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 5     ),            // 20 MHz at the phase detector
        .CLKFBOUT_MULT_F  ( 47.25 ),            // VCO 945 MHz
        .CLKOUT0_DIVIDE_F ( 44.0  )             // 21.4773 MHz master clock
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_clk ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    logic                 r_c = 1'b0;           // Behavioural clock for simulation
    always #23.28 r_c = ~r_c;
    assign w_clk    = r_c;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset (also held until the PS releases the PL) and synchronisers
    //-----------------------------------------------------------------------------------
    wire                  w_fclk_resetn;
    logic [1:0]           r_fclk_s;
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_in_s;
    wire  [63:0]          w_remote;                   // [7:0] pad, [8] reset, [9] slow SD
    (* ASYNC_REG = "TRUE" *) logic [1:0][9:0] r_rem_s;
    wire  [9:0]           w_rem = r_rem_s[1];
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk) begin
        r_fclk_s <= {r_fclk_s[0], w_fclk_resetn};
        r_rem_s  <= {r_rem_s[0], w_remote[9:0]};
        if (i_btn_c || w_rem[8] || !w_locked || !r_fclk_s[1]) r_rst_sr <= '0;
        else                                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // tg16 i_pad, pressed = 1: Run Select II I Left Down Right Up
    logic                 r_six;                      // BTNU held as the reset ended
    logic                 r_sd_slow;                  // SW4 up as the reset ended: SD at 2.68 MHz
                                                      // (TG16_SGX: PC Engine mode, not SuperGrafx)
    always_ff @(posedge w_clk)
        if (!w_rst_n) begin r_six <= w_dir[3]; r_sd_slow <= w_sw[4] || w_rem[9]; end
`ifdef TG16_SGX
    localparam bit        CD_ENA  = 1'b0;             // make bit SGX=1: a SuperGrafx, its HuCard in the DDR
    localparam bit        SGX_ENA = 1'b1;
`else
    localparam bit        CD_ENA  = 1'b1;             // The TurboDuo
    localparam bit        SGX_ENA = 1'b0;
`endif
    // SW5 up (not with the six-button pad): BTNU / BTND are the volume, not the pad's
    wire                  w_vol_mode = w_sw[5] && !r_six;
    // SW6 up: the scanlines, and BTNU / BTND set their level
    wire                  w_scan_mode = w_sw[6];
    wire                  w_scan_adj  = w_scan_mode && !w_vol_mode;
    wire                  w_adjust    = w_vol_mode || w_scan_mode;
    // The USB pad: {Start, Select, R, L, X, Y, A, B, Right, Left, Down, Up}, either socket
    wire  [11:0]          w_usb1, w_usb2;
    wire  [1:0]           w_usb_present;
    wire  [11:0]          w_usb = w_usb1 | w_usb2;

`ifdef TG16_NO_USB                                    // Comparison builds only
    assign w_usb1 = '0;
    assign w_usb2 = '0;
    assign w_usb_present = '0;
`else
    zedboard_usb_pad u_usb_pad (
        .i_clk_100  ( i_clk_100         ),
        .i_clk      ( w_clk             ),
        .io_usb1_dp ( io_usb1_dp        ),
        .io_usb1_dn ( io_usb1_dn        ),
        .io_usb2_dp ( io_usb2_dp        ),
        .io_usb2_dn ( io_usb2_dn        ),
        .o_pad1     ( w_usb1            ),
        .o_pad2     ( w_usb2            ),
        .o_present  ( w_usb_present     ),
        .o_p1 ( ), .o_p2 ( ), .o_two ( ));    // One pad port: either controller plays
`endif

    wire  [7:0]           w_pad = w_rem[7:0] |
                                  {w_sw[7] || w_usb[11], w_usb[10],   // Run, Select
                                   w_sw[1] || w_usb[4],  w_sw[0] || w_usb[5],    // II B, I A
                                   w_dir[1] || w_usb[2],                         // Left
                                   (w_dir[2] && !w_adjust) || w_usb[1],        // Down
                                   w_dir[0] || w_usb[3],                         // Right
                                   (w_dir[3] && !w_adjust) || w_usb[0]};       // Up
    wire  [3:0]           w_pad6 = w_sw[5:2] |                   // VI R, V L, IV X, III Y
                                   {w_usb[9], w_usb[8], w_usb[7], w_usb[6]};

    //-----------------------------------------------------------------------------------
    // The TurboDuo
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b, w_gpio;
    wire                  w_vga_hs, w_vga_vs;
    wire  [23:0]          w_scan_rgb;
    wire  [7:0]           w_scan_bar;
    wire                  w_frame, w_de, w_disc, w_sd_busy, w_sd_err, w_ddr_err;
    wire signed [15:0]    w_audio_l, w_audio_r;
    wire  [2:0]           w_sd_err_code;
    wire  [1:0]           w_cd_state;
    wire                  w_sd_v2, w_sd_hc, w_hdr_asked, w_hdr_done, w_hdr_ok;
    wire  [15:0]          w_sectors;
    wire  [19:0]          w_lba;

    wire  [31:0]          w_araddr, w_awaddr;
    wire  [3:0]           w_arlen;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire  [3:0]           w_awlen;
    wire                  w_wlast, w_ld_busy, w_ld_loaded, w_hucard;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [7:0]           w_wstrb;
    wire  [1:0]           w_rresp, w_bresp;

    tg16_duo_board #(.CD_ENA(CD_ENA), .SGX_ENA(SGX_ENA)) u_board (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_pad          ( w_pad             ),
        .i_pad6         ( w_pad6            ),
        .i_pad6_ena     ( r_six             ),
        .i_sgx          ( !r_sd_slow        ),
        .o_vga_hs       ( w_vga_hs          ),
        .o_vga_vs       ( w_vga_vs          ),
        .o_vga_de       ( w_de              ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_audio_left   ( w_audio_l         ),
        .o_audio_right  ( w_audio_r         ),
        .o_frame        ( w_frame           ),
        .o_gpio         ( w_gpio            ),
        .o_sd_cs        ( o_sd_cs           ),
        .o_sd_sclk      ( o_sd_sclk         ),
        .o_sd_mosi      ( o_sd_mosi         ),
        .i_sd_miso      ( i_sd_miso         ),
        .o_disc         ( w_disc            ),
        .o_sd_busy      ( w_sd_busy         ),
        .o_sd_err       ( w_sd_err          ),
        .o_sd_err_code  ( w_sd_err_code     ),
        .o_ddr_err      ( w_ddr_err         ),
        .o_cd_play_state( w_cd_state        ),
        .i_sd_slow      ( r_sd_slow         ),
        .o_sd_v2        ( w_sd_v2           ),
        .o_sd_hc        ( w_sd_hc           ),
        .o_hdr_asked    ( w_hdr_asked       ),
        .o_hdr_done     ( w_hdr_done        ),
        .o_hdr_ok       ( w_hdr_ok          ),
        .o_sectors      ( w_sectors         ),
        .o_lba          ( w_lba             ),
        .o_ld_busy      ( w_ld_busy         ),
        .o_ld_loaded    ( w_ld_loaded       ),
        .o_hucard       ( w_hucard          ),
        .o_araddr       ( w_araddr          ), .o_arvalid ( w_arvalid ), .i_arready ( w_arready ),
        .o_arlen        ( w_arlen           ),
        .i_rdata        ( w_rdata           ), .i_rresp   ( w_rresp   ), .i_rlast   ( w_rlast   ),
        .i_rvalid       ( w_rvalid          ), .o_rready  ( w_rready  ),
        .o_awlen        ( w_awlen           ), .o_wlast   ( w_wlast   ),
        .o_awaddr       ( w_awaddr          ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata        ( w_wdata           ), .o_wstrb   ( w_wstrb   ),
        .o_wvalid       ( w_wvalid          ), .i_wready  ( w_wready  ),
        .i_bresp        ( w_bresp           ), .i_bvalid  ( w_bvalid  ), .o_bready  ( w_bready  ));

    zedboard_scanlines #(
        .CLK_HZ         ( 21_477_272        ),
        .W              ( 8                 ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk             ),
        .i_mode         ( w_scan_mode       ),
        .i_up           ( w_dir[3] && w_scan_adj ),
        .i_down         ( w_dir[2] && w_scan_adj ),
        .i_rgb          ( {w_r, w_g, w_b}   ),
        .i_hsync        ( w_vga_hs          ),
        .i_vsync        ( w_vga_vs          ),
        .i_de           ( w_de              ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));
    assign o_vga_r = w_scan_rgb[23:20];         // 4 bits per colour on the ZedBoard
    assign o_vga_g = w_scan_rgb[15:12];
    assign o_vga_b = w_scan_rgb[7:4];

    // The PS, only for its HP0 port (outside Vivado nothing answers: LD4)
    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( w_clk     ),
        .i_araddr  ( w_araddr  ), .i_arid ( 6'd0 ), .i_arlen ( w_arlen ), .i_arsize ( 2'b11 ),
        .i_arburst ( 2'b01     ), .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid  (      ), .o_rresp ( w_rresp ), .o_rlast  ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready  ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid ( 6'd0 ), .i_awlen ( w_awlen ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01     ), .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid  ( 6'd0 ), .i_wstrb ( w_wstrb ), .i_wlast  ( w_wlast ),
        .i_wvalid  ( w_wvalid  ), .o_wready  ( w_wready  ),
        .o_bid     (           ), .o_bresp   ( w_bresp   ), .o_bvalid  ( w_bvalid ),
        .i_bready  ( w_bready  ),
        .o_fclk_resetn ( w_fclk_resetn ),
        .i_gpio    ( {w_sectors, w_usb_present, w_frame, w_locked, w_usb,
                      w_disc, w_hdr_ok, w_hdr_done, w_hdr_asked, w_sd_busy, w_sd_err, w_ddr_err,
                      w_sd_err_code, w_cd_state, w_lba} ),
        .o_gpio    ( w_remote  ));

    //-----------------------------------------------------------------------------------
    // Volume (zedboard_volume): SW5 up, BTNU / BTND; the level on the LEDs and the OLED
    //-----------------------------------------------------------------------------------
    wire  signed [15:0]   w_out_l, w_out_r;
    wire  [3:0]           w_vol;
    wire  [7:0]           w_vol_bar;
    zedboard_volume u_volume (
        .i_clk      ( w_clk             ),
        .i_mode     ( w_vol_mode        ),
        .i_up       ( w_dir[3]          ),
        .i_down     ( w_dir[2]          ),
        .i_left     ( w_audio_l         ),
        .i_right    ( w_audio_r         ),
        .o_left     ( w_out_l           ),
        .o_right    ( w_out_r           ),
        .o_level    ( w_vol             ),
        .o_bar      ( w_vol_bar         ));

    //-----------------------------------------------------------------------------------
    // Audio: 44,101 Hz from the codec's PLL
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;

    adau1761_out #(
        .FRAME_CLKS     ( 487               ),
        .PLL_ENA        ( 1'b1              ),
        .PLL_X          ( 1                 ),  // 21.477 MHz / 2 into the PLL
        .PLL_R          ( 4                 ),  // x (4 + 100 / 487) = 45.16 MHz = 1024 x fs
        .PLL_N          ( 100               ),
        .PLL_M          ( 487               )
    ) u_codec (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_left         ( w_out_l           ),
        .i_right        ( w_out_r           ),
        .o_bclk         ( o_ac_bclk         ),
        .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( w_scl_oen         ),
        .i_scl          ( io_ac_scl         ),
        .o_sda_oen      ( w_sda_oen         ),
        .i_sda          ( io_ac_sda         ),
        .o_ready        ( w_ac_ready        ),
        .o_error        ( w_ac_error        ));

    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;

`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the master clock
        .C ( w_clk ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk;
`endif

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_frame_q;
    always_ff @(posedge w_clk) begin
        r_frame_q <= w_frame;
        if (!w_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_frame != r_frame_q) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        if (w_vol_mode) o_led <= w_vol_bar;
        else if (w_scan_mode) o_led <= w_scan_bar;
        else o_led <= {w_locked, r_six, w_ac_ready && !w_ac_error, w_ddr_err, w_sd_err, w_sd_busy,
                       w_disc, r_blink};
    end

    //-----------------------------------------------------------------------------------
    // Status on the OLED
    //   SD:V2 SC E0 RD P   card version, capacity, error code, reading; a USB pad is set up
    //   HDR:OK SEC:01A3    the disc header ("IADTMPCE"), sectors asked (hex); or LOADING CARD...
    //                      or HUCARD FROM CARD
    //   LBA:00ABC CD:PLY   the last sector asked (hex), CD audio
    //   VOL:-12DB DDR:OK   the volume, the DDR
    //-----------------------------------------------------------------------------------
    function automatic logic [7:0] hex(input logic [3:0] n);
        hex = (n < 4'd10) ? 8'("0") + 8'(n) : 8'("A") + 8'(n) - 8'd10;
    endfunction

    function automatic logic [39:0] vol_text(input logic [3:0] l);
        case (l)
            4'd0:  vol_text = " MUTE";  4'd1:  vol_text = "-42DB";  4'd2:  vol_text = "-39DB";
            4'd3:  vol_text = "-36DB";  4'd4:  vol_text = "-33DB";  4'd5:  vol_text = "-30DB";
            4'd6:  vol_text = "-27DB";  4'd7:  vol_text = "-24DB";  4'd8:  vol_text = "-21DB";
            4'd9:  vol_text = "-18DB";  4'd10: vol_text = "-15DB";  4'd11: vol_text = "-12DB";
            4'd12: vol_text = " -9DB";  4'd13: vol_text = " -6DB";  4'd14: vol_text = " -3DB";
            default: vol_text = "  0DB";
        endcase
    endfunction

    logic [511:0]         r_text;
    always_ff @(posedge w_clk) begin
        r_text <= {
            "SD:", w_disc ? (w_sd_v2 ? "V2" : "V1") : "--", " ",
            w_disc ? (w_sd_hc ? "HC" : "SC") : "--", " E", hex({1'b0, w_sd_err_code}), " ",
            w_sd_busy ? "RD" : "  ", " ", (|w_usb_present) ? "P" : " ",
            w_ld_busy ? "LOADING CARD... " : (w_hucard || (SGX_ENA && w_ld_loaded)) ? "HUCARD FROM CARD" :
            {"HDR:", w_hdr_done ? (w_hdr_ok ? "OK " : "BAD") : (w_hdr_asked ? "..." : "-- "),
             " SEC:", hex(w_sectors[15:12]), hex(w_sectors[11:8]), hex(w_sectors[7:4]), hex(w_sectors[3:0])},
            "LBA:", hex(w_lba[19:16]), hex(w_lba[15:12]), hex(w_lba[11:8]), hex(w_lba[7:4]), hex(w_lba[3:0]),
            " CD:", (w_cd_state == 2'd0) ? "PLY" : (w_cd_state == 2'd2) ? "PAU" : (w_cd_state == 2'd3) ? "STP" : "---",
            "VOL:", vol_text(w_vol), " DDR:", w_ddr_err ? "ER" : "OK"};
    end

    zedboard_oled_text u_oled (
        .i_clk      ( w_clk         ),
        .i_rst_n    ( w_rst_n       ),
        .i_text     ( r_text        ),
        .o_sclk     ( o_oled_sclk   ),
        .o_sdin     ( o_oled_sdin   ),
        .o_dc       ( o_oled_dc     ),
        .o_res_n    ( o_oled_res_n  ),
        .o_vdd_n    ( o_oled_vdd_n  ),
        .o_vbat_n   ( o_oled_vbat_n ));

endmodule
`default_nettype wire
