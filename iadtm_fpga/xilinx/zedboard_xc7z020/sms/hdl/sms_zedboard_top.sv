//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sms_zedboard_top.sv
//  Module:      sms_zedboard_top
//  Description:
//      The Sega Master System console (iadtm_ip/units/consoles/sms) on the ZedBoard's
//      PL (no processing system): the cartridge ROM in block RAM, the picture on the
//      12-bit VGA port, the PSG through the ADAU1761 codec, the buttons and switches and
//      up to two USB controllers as the pads.
//
//      Clock: an MMCM makes 25 MHz from GCLK (VCO 1000 MHz, / 40). It clocks the whole
//      console, as on the ML505 image: its VGA counters and renderer (one clock per
//      640x480 pixel, 59.5 Hz) and its CPU clock divider (CPU_DIV = 7: 3.571 MHz). The
//      VDP's frame interrupt comes from that VGA frame, so a game runs locked to the
//      picture. The same clock is the codec's MCLK (512 x fs: fs = 48.83 kHz).
//      Cartridge ROM: the core is built with SMS_EXTERNAL_ROM and puts out the mapped
//      byte address; the block RAM here (512 KB) returns the byte two clocks later, well
//      inside the seven clocks of a CPU T-state. It starts with the built-in ROM (make's
//      SMS_ROM). After each reset zedboard_sd_loader reads an SD card in a PmodSD (JA):
//      with an image tagged "SMS" its file replaces the ROM, and the console waits. The
//      address is masked to the ROM's size rounded up to a power of two, so a smaller ROM
//      is mirrored.
//      Video: the core's RGB (5/6/5, the SMS's 2 bits a colour repeated) is combinational
//      from its counters; it is registered with the syncs and its top 4 bits a colour go
//      to the VGA port.
//      Audio: the PSG's mix level (0-60) minus its average (a first-order DC blocker,
//      corner about 1 Hz), times 512 as a signed 16-bit sample to both channels of
//      adau1761_out, after the volume (zedboard_volume: with SW5 up, BTNU / BTND step it
//      3 dB up and down instead of the D-pad's Up and Down, and the LEDs show the level).
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      Pad 1: BTNU / BTND / BTNL / BTNR the D-pad, SW0 button 1, SW1 button 2 (up =
//      pressed). SW7: Pause (NMI). BTNC: reset.
//      USB controllers (zedboard_usb_pad, the PMOD-USBHOST in JC): B or Y is button 1,
//      A or X button 2, Start Pause; one is player 1 beside the buttons, a second one is
//      player 2 (ports $DC and $DD, through the core's sms_joypad).
//      LEDs: LD0 blinks every 30 frames (about once a second; fast while the card is
//      read), LD1 Pause held, LD2 the codec is set up, LD3 the codec never answered,
//      LD4 an SD card error (a card that answered, then failed), LD5 the ROM came from the
//      card, LD6 a USB controller is ready, LD7 MMCM locked.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
`include "sms_zedboard_rom.svh"                 // SMS_ZED_ROM_HEX, SMS_ZED_ROM_BYTES (make)
module sms_zedboard_top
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
    output logic [3:0]    o_vga_r,
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs,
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
    localparam int ROM_BYTES    = `SMS_ZED_ROM_BYTES;   // Built in: a power of 2, 64 KB to 512 KB
    localparam int ROM_MAX      = 524288;                // The block RAM
    localparam int ROM_AW       = 19;
    localparam int DC_SHIFT     = 22;           // DC blocker: corner 25 MHz / 2^22 / 2 pi

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 1     ),
        .CLKFBOUT_MULT_F  ( 10.0  ),            // VCO 1000 MHz
        .CLKOUT0_DIVIDE_F ( 40.0  )             // 25 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    logic                 r_c = 1'b0;           // Behavioural clock for simulation
    always #20 r_c = ~r_c;
    assign w_clk    = r_c;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset and input synchronisers
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_rst_sr;             // Board reset: BTNC and MMCM lock
    logic [1:0][11:0]     r_in_s;
    wire                  w_rst_n = r_rst_sr[3];
    wire                  w_sd_busy;
    wire                  w_sms_rst_n = w_rst_n && !w_sd_busy;   // The console waits for the card

    always_ff @(posedge w_clk) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // SW6 up: the scanlines. BTNU / BTND set a level, the volume's (SW5) or the scanlines'
    wire                  w_scan_adj = w_sw[6] && !w_sw[5];
    wire                  w_adjust   = w_sw[5] || w_sw[6];      // Then they are not the pad's

    // USB controllers (zedboard_usb_pad), pressed = 1:
    // Start Select R L X Y A B Right Left Down Up
    wire  [11:0]          w_p1, w_p2;
    wire  [1:0]           w_usb_present;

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
        .o_two          (                   ));

    // The SMS pads (pressed = 1): [0] Up [1] Down [2] Left [3] Right [4] Button 1
    // [5] Button 2; the core's sms_joypad packs them into ports $DC and $DD.
    // SW5 or SW6 up: BTNU / BTND set a level.
    wire  [5:0]           w_pad1 = {w_sw[1] || w_p1[5] || w_p1[7],            // Button 2: A, X
                                    w_sw[0] || w_p1[4] || w_p1[6],            // Button 1: B, Y
                                    w_dir[0] || w_p1[3],                      // Right
                                    w_dir[1] || w_p1[2],                      // Left
                                    (w_dir[2] && !w_adjust) || w_p1[1],        // Down
                                    (w_dir[3] && !w_adjust) || w_p1[0]};       // Up
    wire  [5:0]           w_pad2 = {w_p2[5] || w_p2[7],                       // Button 2: A, X
                                    w_p2[4] || w_p2[6],                       // Button 1: B, Y
                                    w_p2[3:0]};                               // Right Left Down Up
    wire                  w_pause = w_sw[7] || w_p1[11] || w_p2[11];

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire                  w_hsync, w_vsync;
    wire  [4:0]           w_r, w_b;
    wire  [5:0]           w_g, w_level;
    wire  [18:0]          w_rom_adr;
    logic [7:0]           r_rom_rdat;

    sms #(
        .ROM_DEPTH      ( 524288            ),
        .ROM_ADDR_BITS  ( 19                ),
        .CPU_DIV        ( 7                 )   // 25 MHz / 7 = 3.571 MHz
    ) u_sms (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_sms_rst_n       ),
        .o_leds         (                   ),
        .i_ckey         ( 2'b11             ),  // Unused (SMS_EXTERNAL_PAD)
        .o_dig          (                   ),
        .o_seg          (                   ),
        .o_beep         (                   ),  // PWM: the codec takes the level instead
        .o_audio_level  ( w_level           ),
        .o_vga_hsync    ( w_hsync           ),
        .o_vga_vsync    ( w_vsync           ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_sd_mosi      (                   ),
        .o_sd_cs_n      (                   ),
        .i_sd_miso      ( 1'b1              ),
        .o_sd_clk       (                   ),
        .o_ext_rom_adr  ( w_rom_adr         ),
        .i_ext_rom_rdat ( r_rom_rdat        ),
        .i_pad1         ( w_pad1            ),
        .i_pad2         ( w_pad2            ),
        .i_pause_n      ( !w_pause          ));

    //-----------------------------------------------------------------------------------
    // Cartridge ROM: block RAM, address and data registered (two clocks)
    //-----------------------------------------------------------------------------------
    // and the SD card's copy into it (byte stream from zedboard_sd_loader)
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [7:0] r_rom [0:ROM_MAX-1];
    logic [ROM_AW-1:0]    r_rom_adr;
    logic [ROM_AW-1:0]    r_mask = ROM_AW'(ROM_BYTES - 1);
    initial $readmemh(`SMS_ZED_ROM_HEX, r_rom, 0, ROM_BYTES - 1);

    wire                  w_sd_we, w_sd_loaded, w_sd_err;
    wire  [31:0]          w_sd_wadr, w_sd_len;
    wire  [7:0]           w_sd_wdat;
    wire  [2:0]           w_sd_code;

    zedboard_sd_loader #(
        .TAG            ( "SMS     "        ),
        .HALF_SLOW      ( 42                ),  // 298 kHz
        .HALF_FAST      ( 3                 )   // 4.17 MHz
    ) u_sd (
        .i_clk ( w_clk ), .i_rst_n ( w_rst_n ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_sd_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( w_sd_loaded ), .o_none ( ), .o_wrong ( ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( w_sd_len ), .o_next_blk ( ));

    // The size rounded up to a power of two, less 1: every bit below the top one set
    function automatic logic [ROM_AW-1:0] smear(input logic [31:0] x);
        logic [31:0] m;
        m = x | (x >> 1); m = m | (m >> 2); m = m | (m >> 4); m = m | (m >> 8); m = m | (m >> 16);
        smear = (m > 32'(ROM_MAX - 1)) ? ROM_AW'(ROM_MAX - 1) : m[ROM_AW-1:0];
    endfunction

    always_ff @(posedge w_clk) begin
        if (w_sd_we && w_sd_wadr < 32'(ROM_MAX)) r_rom[w_sd_wadr[ROM_AW-1:0]] <= w_sd_wdat;
        if (w_sd_loaded) r_mask <= smear(w_sd_len - 32'd1);
        r_rom_adr  <= w_rom_adr & r_mask;
        r_rom_rdat <= r_rom[r_rom_adr];
    end

    //-----------------------------------------------------------------------------------
    // Video: the core's pixel and syncs through the scanlines (which register them
    // together), top 4 bits a colour. The core gives no DE; its timing is fixed at 525
    // lines, 35 of them from the vertical sync to line 0.
    //-----------------------------------------------------------------------------------
    wire  [17:0]          w_scan_rgb;
    wire  [7:0]           w_scan_bar;
    zedboard_scanlines #(
        .CLK_HZ         ( 25_000_000        ),
        .W              ( 6                 ),
        .USE_DE         ( 1'b0              ),
        .HS_ODD         ( 1'b1              ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk             ),
        .i_mode         ( w_sw[6]           ),
        .i_up           ( w_dir[3] && w_scan_adj ),
        .i_down         ( w_dir[2] && w_scan_adj ),
        .i_rgb          ( {w_r, 1'b0, w_g, w_b, 1'b0} ),
        .i_hsync        ( w_hsync           ),
        .i_vsync        ( w_vsync           ),
        .i_de           ( 1'b0              ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));
    assign o_vga_r = w_scan_rgb[17:14];
    assign o_vga_g = w_scan_rgb[11:8];
    assign o_vga_b = w_scan_rgb[5:2];

    //-----------------------------------------------------------------------------------
    // Audio: DC blocker on the PSG level, then the codec
    //-----------------------------------------------------------------------------------
    // r_dc_acc holds the level's running average times 2^DC_SHIFT; the sample is the
    // level minus that average, times 512 (the 0-60 range spans about 30,000).
    logic [5:0]                   r_level;
    logic [DC_SHIFT+6:0]          r_dc_acc;
    logic signed [15:0]           r_sample;
    wire  signed [15:0]           w_audio;      // r_sample after the volume
    wire  [7:0]                   w_vol_bar;
    wire  signed [DC_SHIFT+8:0]   w_dc_diff = $signed({2'b00, r_level, DC_SHIFT'(0)}) -
                                              $signed({2'b00, r_dc_acc});

    always_ff @(posedge w_clk) begin
        r_level <= w_level;                     // CPU-clock register, timed as related
        if (!w_rst_n) begin
            r_dc_acc <= '0;
            r_sample <= '0;
        end else begin
            r_dc_acc <= r_dc_acc + (DC_SHIFT+7)'(r_level) - (DC_SHIFT+7)'(r_dc_acc >> DC_SHIFT);
            r_sample <= 16'(w_dc_diff >>> (DC_SHIFT - 9));
        end
    end

    zedboard_volume #(
        .CLK_HZ         ( 25_000_000        )
    ) u_volume (                                // SW5 up: BTNU / BTND, 3 dB a step
        .i_clk          ( w_clk             ),
        .i_mode         ( w_sw[5]           ),
        .i_up           ( w_dir[3]          ),
        .i_down         ( w_dir[2]          ),
        .i_left         ( r_sample          ),
        .i_right        ( r_sample          ),
        .o_left         ( w_audio           ),
        .o_right        (                   ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));

    wire                  w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;

    adau1761_out #(
        .WAIT_CLKS      ( 300000            ),  // 12 ms at 25 MHz
        .SCL_DIV        ( 150               )   // 83 kHz SCL
    ) u_codec (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_left         ( w_audio           ),
        .i_right        ( w_audio           ),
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
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the 25 MHz clock
        .C ( w_clk ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk;
`endif

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_vs_q;
    logic [21:0]          r_fast;               // About 6 Hz while the card is read
    always_ff @(posedge w_clk) begin
        r_vs_q <= w_vsync;
        r_fast <= r_fast + 1'b1;
        if (!w_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (r_vs_q && !w_vsync) begin      // A frame (VSync falls)
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        if (w_sw[5]) o_led <= w_vol_bar;
        else if (w_sw[6]) o_led <= w_scan_bar;
        else o_led <= {w_locked, |w_usb_present, w_sd_loaded, w_sd_err && (w_sd_code != 3'd1),
                       w_ac_error, w_ac_ready, w_pause, w_sd_busy ? r_fast[21] : r_blink};
    end

endmodule
`default_nettype wire
