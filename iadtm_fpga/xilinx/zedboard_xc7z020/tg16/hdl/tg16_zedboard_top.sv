//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_zedboard_top.sv
//  Module:      tg16_zedboard_top
//  Description:
//      The TurboGrafx-16 core (iadtm_ip tg16) on the ZedBoard's PL: the HuCard ROM in block
//      RAM (384 KB, mapped as a 3 Mbit HuCard; filled at configuration from the image make
//      writes, sw/tg16_rom_image.py), the line-doubled picture on the 12-bit VGA port, the
//      buttons and switches as the pad.
//      SD card: after each reset zedboard_sd_loader reads a PmodSD in JA; with an image
//      tagged "TG16" (sw/tg16_rom_image.py's tg16_rom.bin as its file) it writes the HuCard
//      ROM through the core's i_cart_we port while the console waits.
//
//      Clock: an MMCM makes the 21.477 MHz master clock from GCLK (100 MHz x 47.25 / 5 =
//      945 MHz VCO, / 44), as the SNES build.
//      Pad: BTNU / BTND / BTNL / BTNR the directions, SW0 I, SW1 II, SW7 Run
//      (up = held). BTNC: reset. Six-button pad: hold BTNU while BTNC is pressed and
//      released (the pad's 2/6 switch, kept until the next reset); SW2-SW5 are then
//      III, IV, V, VI.
//      LEDs: LD0 blinks every 30 frames (about once a second; fast while the SD card is
//      read), LD5 the HuCard came from the SD card (blinking: the card answered, then
//      failed), LD7 MMCM locked; LD1 shows
//      the pad's SEL line (the game reading the pad makes it glow); LD2 the audio codec
//      is set up, LD3 the codec never answered, LD4 the pad is a six-button one.
//      Audio: the PSG's stereo samples through the ADAU1761 codec (adau1761_out) to the
//      headphone and line-out jacks, 41.95 kHz; MCLK is the master clock.
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      Select is on the USB controllers only.
//      Volume (zedboard_volume; not with the six-button pad): with SW5 up, BTNU / BTND step
//      it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration) instead of
//      the pad's Up and Down, and the LEDs show the level as a bar.
//      USB controller (zedboard_usb_pad, the PMOD-USBHOST in JC, either socket), beside the
//      buttons and switches: A is I, B II, Start Run, Select Select, Y X L R are III to VI;
//      LD6 a controller is ready.
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
`include "tg16_rom.svh"                         // TG16_ROM_HEX, TG16_CART_BYTES (make)
module tg16_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [3:0]    o_vga_r,
    output wire  [3:0]    o_vga_g,
    output wire  [3:0]    o_vga_b,
    output wire           o_vga_hs,
    output wire           o_vga_vs,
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
    inout  wire           io_ac_sda,
    //------------------------------------------//---------------------------------------
    // iCESugar PMOD-USBHOST in JC              // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_usb1_dp,           // JC2: top socket D+
    inout  wire           io_usb1_dn,           // JC8: top socket D-
    inout  wire           io_usb2_dp,           // JC1: bottom socket D+
    inout  wire           io_usb2_dn,           // JC7: bottom socket D-
    //------------------------------------------//---------------------------------------
    // Digilent PmodSD in JA                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    output wire           o_sd_sclk
);

    localparam int BLINK_FRAMES = 30;
    localparam int CART_BYTES   = `TG16_CART_BYTES;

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
    // Reset and synchronisers
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_in_s;
    wire                  w_rst_n = r_rst_sr[3];

    //-----------------------------------------------------------------------------------
    // The SD card: a HuCard into the block RAM
    //-----------------------------------------------------------------------------------
    wire                  w_sd_we, w_sd_busy, w_sd_loaded, w_sd_err;
    wire  [31:0]          w_sd_wadr;
    wire  [7:0]           w_sd_wdat;
    wire  [2:0]           w_sd_code;

    zedboard_sd_loader #(
        .TAG            ( "TG16    "        ),
        .HALF_SLOW      ( 36                ),  // 298 kHz
        .HALF_FAST      ( 3                 )   // 3.58 MHz
    ) u_sd (
        .i_clk ( w_clk ), .i_rst_n ( w_rst_n ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_sd_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( w_sd_loaded ), .o_none ( ), .o_wrong ( ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( ), .o_next_blk ( ));

    wire                  w_tg16_rst_n = w_rst_n && !w_sd_busy;

    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // USB controllers (zedboard_usb_pad), pressed = 1:
    // Start Select R L X Y A B Right Left Down Up
    wire  [11:0]          w_p1, w_p2;
    wire  [1:0]           w_usb_present;
    wire                  w_two;

    zedboard_usb_pad u_usb_pad (
        .i_clk_100      ( i_clk_100         ),
        .i_clk          ( w_clk             ),
        .io_usb1_dp     ( io_usb1_dp        ),
        .io_usb1_dn     ( io_usb1_dn        ),
        .io_usb2_dp     ( io_usb2_dp        ),
        .io_usb2_dn     ( io_usb2_dn        ),
        .o_pad1         (                   ),
        .o_pad2         (                   ),
        .o_present      ( w_usb_present     ),
        .o_p1           ( w_p1              ),
        .o_p2           ( w_p2              ),
        .o_two          ( w_two             ));

    // tg16 i_pad, pressed = 1: Run Select II I Left Down Right Up
    logic                 r_six;                      // BTNU held as the reset ended
    always_ff @(posedge w_clk)
        if (!w_rst_n) r_six <= w_dir[3];
    // SW5 up (not with the six-button pad): BTNU / BTND are the volume, not the pad's
    wire                  w_vol_mode = w_sw[5] && !r_six;
    // SW6 up: the scanlines, and BTNU / BTND set their level
    wire                  w_scan_mode = w_sw[6];
    wire                  w_scan_adj  = w_scan_mode && !w_vol_mode;
    wire                  w_adjust    = w_vol_mode || w_scan_mode;
    wire  [11:0]          w_usb = w_p1 | w_p2;        // One pad port: either controller plays
    wire  [7:0]           w_pad = {w_sw[7] || w_usb[11], w_usb[10],
                                   w_sw[1] || w_usb[4],  w_sw[0] || w_usb[5],
                                   w_dir[1] || w_usb[2],
                                   (w_dir[2] && !w_adjust) || w_usb[1],
                                   w_dir[0] || w_usb[3],
                                   (w_dir[3] && !w_adjust) || w_usb[0]};
    wire  [3:0]           w_pad6 = w_sw[5:2] |        // VI R, V L, IV X, III Y
                                   {w_usb[9], w_usb[8], w_usb[7], w_usb[6]};

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b, w_gpio;
    wire                  w_vga_hs, w_vga_vs;
    wire  [23:0]          w_scan_rgb;
    wire  [7:0]           w_scan_bar;
    wire                  w_frame, w_de;
    wire signed [15:0]    w_audio_l, w_audio_r;

    tg16 #(
        .CARTRIDGE_ENA  ( 1'b1              ),
        .CARTRIDGE_HEX  ( `TG16_ROM_HEX     ),
        .CART_BYTES     ( CART_BYTES        )
    ) u_tg16 (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_tg16_rst_n      ),
        .i_pad          ( w_pad             ),
        .i_pad6         ( w_pad6            ),
        .i_pad6_ena     ( r_six             ),
        .i_sgx          ( 1'b0              ),
        .i_cd_img_present ( 1'b0            ),  // No drive on the board yet (phase 6)
        .o_cd_img_req   (                   ),
        .o_cd_img_hdr   (                   ),
        .o_cd_img_lba   (                   ),
        .i_cd_img_valid ( 1'b0              ),
        .i_cd_img_data  ( 8'h00             ),
        .o_cd_play_state(                   ),
        .o_cd_play_lba  (                   ),
        .o_cd_adpcm     (                   ),
        .o_cd_left      (                   ),
        .o_cd_right     (                   ),
        .i_hucard       ( 1'b0              ),  // (no CD unit to switch off)
        .i_cart_we      ( w_sd_we && (w_sd_wadr < 32'(CART_BYTES)) ),
        .i_cart_wadr    ( w_sd_wadr[18:0]   ),
        .i_cart_wdat    ( w_sd_wdat         ),
        .o_cart_cs      (                   ),  // The HuCard is in block RAM
        .o_cart_wr      (                   ),
        .o_cart_adr     (                   ),
        .o_cart_wdat    (                   ),
        .i_cart_rdat    ( 8'hFF             ),
        .i_cart_ready   ( 1'b1              ),
        .o_cart_ena     (                   ),
        .o_cart_ac      (                   ),
        .o_vga_hsync    ( w_vga_hs          ),
        .o_vga_vsync    ( w_vga_vs          ),
        .o_vga_de       ( w_de              ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_audio        (                   ),
        .o_audio_left   ( w_audio_l         ),
        .o_audio_right  ( w_audio_r         ),
        .o_frame        ( w_frame           ),
        .o_gpio         ( w_gpio            ));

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

    //-----------------------------------------------------------------------------------
    // Audio
    //-----------------------------------------------------------------------------------
    wire                  w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;
    wire  signed [15:0]   w_out_l, w_out_r;
    wire  [7:0]           w_vol_bar;

    zedboard_volume u_volume (                      // SW5 up: BTNU / BTND, 3 dB a step
        .i_clk          ( w_clk             ),
        .i_mode         ( w_vol_mode        ),
        .i_up           ( w_dir[3]          ),
        .i_down         ( w_dir[2]          ),
        .i_left         ( w_audio_l         ),
        .i_right        ( w_audio_r         ),
        .o_left         ( w_out_l           ),
        .o_right        ( w_out_r           ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));

    adau1761_out u_codec (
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
    logic [21:0]          r_fast;               // About 5 Hz
    always_ff @(posedge w_clk) r_fast <= r_fast + 1'b1;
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
        else o_led <= {w_locked, |w_usb_present,
                       (w_sd_err && w_sd_code != 3'd1) ? r_fast[21] : w_sd_loaded,
                       r_six, w_ac_error, w_ac_ready, w_gpio[0], w_sd_busy ? r_fast[21] : r_blink};
    end

endmodule
`default_nettype wire
