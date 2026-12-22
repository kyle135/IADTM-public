//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        nes_zedboard_top.sv
//  Module:      nes_zedboard_top
//  Description:
//      The NES console (iadtm_ip/units/consoles/nes) on the ZedBoard's PL: the cartridge
//      PRG ROM in block RAM, the CHR ROM in the core's synchronous pattern planes, the
//      picture through two frame buffers on the 12-bit VGA port, the APU through the
//      ADAU1761 codec, the buttons and switches as player 1's pad.
//
//      Clocks: an MMCM makes the core's 50 MHz input from GCLK (VCO 1000 MHz, / 20). The
//      core divides it by 2 for its 25 MHz system clock (PPU timing, renderer) and makes
//      its CPU clock from that. r_pix_div below is the same divide-by-2 with the same
//      reset as the core's, so the 25 MHz clock it drives (frame-buffer scanout, PRG ROM,
//      audio, codec MCLK) is in phase with the core's: the console leaves reset only on
//      an edge where r_pix_div is 1, so both are 0 after it and toggle together.
//      PRG ROM: the core is built with NES_EXTERNAL_PRG and reads its PRG byte address
//      out; the block RAM here (256 KB) returns the byte two system clocks later, well
//      inside the 14 system clocks before the CPU samples it. The address is masked to
//      the game's PRG size, so a smaller game's banks mirror.
//      Cartridges: the core is built with NES_RUNTIME_CART (every mapper, 128 KB of CHR).
//      The build-time cartridge (NES_ROM at make bit) is the power-up contents and
//      settings. After each reset zedboard_sd_loader reads an SD card in a PmodSD (JA):
//      with an image tagged "NES" (sw/nes_sd_files.py) it writes the game's PRG ROM into
//      the block RAM, its CHR ROM into the core's pattern planes, and its iNES header
//      into the settings here (mapper, mirroring, CHR RAM, the PRG and CHR sizes), while
//      the console waits. Each byte is held for four 50 MHz clocks, so the 25 MHz
//      domains see it. The core's 25 MHz divider runs through the console's reset (its
//      reset is w_rst_n, as r_pix_div's, so the two stay in phase), so the CHR planes
//      are clocked during the load.
//      Video: NES_FRAME_BUFFER: each NES frame goes into one buffer while the other is
//      shown at 640x480 60 Hz (nes_frame_buffer, generic RTL), 4 bits a colour. With SW6
//      up zedboard_scanlines darkens every second line (an interlaced look, the dark lines
//      swapping every frame; the timing is the same), and BTNU / BTND step the amount, 16
//      levels from none to black, instead of the D-pad's Up and Down, with the LEDs
//      showing it as a bar. With SW5 up too, the buttons and the LEDs are the volume's.
//      Audio: the APU's 8-bit mix level, sampled on the 25 MHz clock, minus its average
//      (a first-order DC blocker, corner about 1 Hz), times 128 as a signed 16-bit sample
//      to both channels of adau1761_out (which averages each 512-clock frame), after
//      the volume (zedboard_volume: with SW5 up, BTNU / BTND step it 3 dB up and down,
//      16 levels, mute to 0 dB, -12 dB after configuration, instead of the D-pad's Up and
//      Down, and the LEDs show the level as a bar). MCLK = 25 MHz, so fs = 48.83 kHz.
//      Pad (player 1): BTNU / BTND / BTNL / BTNR the D-pad, SW0 A, SW1 B, SW7 Start
//      (up = pressed). SW5: volume, SW6: scanlines (above). BTNC: reset.
//      Select is on the USB controllers only.
//      USB controllers (zedboard_usb_pad, the PMOD-USBHOST in JC): A or X is A, B or Y is
//      B; one is player 1 beside the buttons, a second one is player 2.
//      LEDs: LD0 blinks every 30 NES frames (about once a second; fast while the SD card
//      is read), LD2 the codec is set up, LD3 the codec never answered, LD4 an SD card
//      error (a card that answered, then failed), LD5 the game came from the card, LD6 a
//      USB controller is ready, LD7 MMCM locked.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_zedboard_rom.svh"                 // NES_ZED_PRG_HEX, NES_ZED_PRG_BYTES (make)
`include "nes_cart_data.svh"                    // The built-in cartridge's settings
`include "nes_chr_rom_data.svh"
module nes_zedboard_top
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
    localparam int PRG_BYTES    = `NES_ZED_PRG_BYTES;   // The built-in cartridge's
    localparam int PRG_MAX      = 262144;               // The block RAM
    localparam int PRG_AW       = 18;
    localparam int CHR_MAX      = 131072;               // The core's pattern planes
    localparam int DC_SHIFT     = 22;           // DC blocker: corner 25 MHz / 2^22 / 2 pi

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    wire                  w_clk_50, w_locked, w_clk_pix;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 1     ),
        .CLKFBOUT_MULT_F  ( 10.0  ),            // VCO 1000 MHz
        .CLKOUT0_DIVIDE_F ( 20.0  )             // 50 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_50 ( .I ( w_clk_unbuf ), .O ( w_clk_50 ) );
`else
    logic                 r_c = 1'b0;           // Behavioural clock for simulation
    always #10 r_c = ~r_c;
    assign w_clk_50 = r_c;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Resets, the pixel divider and the input synchronisers (50 MHz)
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_rst_sr;             // Board reset: BTNC and MMCM lock
    logic                 r_pix_div;            // 25 MHz: the core's divider, in phase
    logic                 r_nes_rst_n;          // The console's reset
    logic                 r_loaded_q = 1'b0;    // w_sd_loaded a clock late: the settings are in
    logic [1:0][11:0]     r_in_s;
    wire                  w_rst_n = r_rst_sr[3];

    always_ff @(posedge w_clk_50) begin
        if (i_btn_c || !w_locked) r_rst_sr <= '0;
        else                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    end

    always_ff @(posedge w_clk_50) begin
        if (!w_rst_n) r_pix_div <= 1'b0;
        else          r_pix_div <= ~r_pix_div;
    end

    wire                  w_sd_busy, w_sd_loaded;
    // The console stays in reset while the card loads and until the card's settings
    // (r_mapper and the rest, below) have latched: they change only in reset, which is
    // what lets syn/nes_zedboard.xdc take them out of timing.
    always_ff @(posedge w_clk_50) begin
        if (!w_rst_n || w_sd_busy || (w_sd_loaded != r_loaded_q)) r_nes_rst_n <= 1'b0;
        else if (r_pix_div)                                       r_nes_rst_n <= 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // The SD card: a game into the PRG block RAM, the CHR planes and the settings (50 MHz)
    //-----------------------------------------------------------------------------------
    wire                  w_sd_we, w_sd_err;
    wire  [31:0]          w_sd_wadr;
    wire  [7:0]           w_sd_wdat;
    wire  [2:0]           w_sd_code;

    zedboard_sd_loader #(
        .TAG            ( "NES     "        ),
        .HALF_SLOW      ( 84                ),  // 298 kHz
        .HALF_FAST      ( 4                 )   // 6.25 MHz
    ) u_sd (
        .i_clk ( w_clk_50 ), .i_rst_n ( w_rst_n ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_sd_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( w_sd_loaded ), .o_none ( ), .o_wrong ( ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( ), .o_next_blk ( ));

    // Each byte held four clocks: PRG at 0x00000, CHR at 0x40000, the header at 0x60000
    logic [2:0]           r_ld_hold;
    logic [19:0]          r_ld_adr;
    logic [7:0]           r_ld_dat;
    always_ff @(posedge w_clk_50) begin
        if (!w_rst_n)
            r_ld_hold <= 3'd0;
        else if (w_sd_we) begin
            r_ld_hold <= 3'd4; r_ld_adr <= w_sd_wadr[19:0]; r_ld_dat <= w_sd_wdat;
        end else if (r_ld_hold != 3'd0)
            r_ld_hold <= r_ld_hold - 3'd1;
    end
    wire                  w_ld_on  = (r_ld_hold != 3'd0);
    wire                  w_ld_prg = w_ld_on && (r_ld_adr[19:18] == 2'b00);
    wire                  w_ld_chr = w_ld_on && (r_ld_adr[19:17] == 3'b010);
    wire                  w_ld_hdr = w_ld_on && (r_ld_adr[19:4] == 16'h6000);

    // The cartridge's settings: the built-in cartridge's until a card's header is in
    function automatic logic [31:0] smear(input logic [31:0] x);
        logic [31:0] m;
        m = x | (x >> 1); m = m | (m >> 2); m = m | (m >> 4); m = m | (m >> 8); m = m | (m >> 16);
        smear = m;
    endfunction
    localparam logic [16:0] CHR_MASK0 = `NES_CHR_ROM_HAS_DATA ? 17'(`NES_CART_CHR_BANKS * 8192 - 1) : 17'd8191;
    logic [7:0]           r_hdr [0:15];
    logic [7:0]           r_mapper   = 8'(`NES_CART_MAPPER_NUM);
    logic                 r_mirror_v = `NES_CART_MIRROR_VERTICAL;
    logic                 r_chr_ram  = !`NES_CHR_ROM_HAS_DATA;
    logic [16:0]          r_chr_mask = CHR_MASK0;
    logic [17:0]          r_prg_mask = 18'(PRG_BYTES - 1);
    always_ff @(posedge w_clk_50) begin
        r_loaded_q <= w_sd_loaded;
        if (w_ld_hdr) r_hdr[r_ld_adr[3:0]] <= r_ld_dat;
        if (w_sd_loaded && !r_loaded_q) begin                   // A card's game is in
            r_mapper   <= {r_hdr[7][7:4], r_hdr[6][7:4]};
            r_mirror_v <= r_hdr[6][0];
            r_chr_ram  <= (r_hdr[5] == 8'd0);
            r_chr_mask <= (r_hdr[5] == 8'd0) ? 17'd8191 :
                          17'(smear({11'd0, r_hdr[5], 13'd0} - 32'd1) & 32'(CHR_MAX - 1));
            r_prg_mask <= 18'(smear({10'd0, r_hdr[4], 14'd0} - 32'd1) & 32'(PRG_MAX - 1));
        end
    end

`ifdef XILINX_VIVADO
    BUFG u_bufg_pix ( .I ( r_pix_div ), .O ( w_clk_pix ) );
`else
    assign w_clk_pix = r_pix_div;
`endif

    // Pixel-domain reset (the board reset, synchronised)
    logic [1:0]           r_pix_rst_s;
    always_ff @(posedge w_clk_pix) r_pix_rst_s <= {r_pix_rst_s[0], w_rst_n};
    wire                  w_pix_rst_n = r_pix_rst_s[1];

    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    wire                  w_scan_adj = w_sw[6] && !w_sw[5];     // BTNU / BTND: the scanlines
    wire                  w_adjust   = w_sw[5] || w_sw[6];      // ... or the volume: not the pad

    // USB controllers (zedboard_usb_pad), pressed = 1:
    // Start Select R L X Y A B Right Left Down Up
    wire  [11:0]          w_p1, w_p2;
    wire  [1:0]           w_usb_present;
    wire                  w_two;

    zedboard_usb_pad u_usb_pad (
        .i_clk_100      ( i_clk_100         ),
        .i_clk          ( w_clk_50          ),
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

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire                  w_hsync, w_vsync, w_beep;
    wire  [7:0]           w_r, w_g, w_b, w_level;
    wire  [19:0]          w_prg_adr;
    logic [7:0]           r_prg_rdat;
    wire                  w_fb_we;
    wire  [7:0]           w_fb_x, w_fb_y;
    wire  [5:0]           w_fb_idx;

    nes u_nes (
        .i_clk          ( w_clk_50          ),
        .i_rst_n        ( r_nes_rst_n       ),
        .i_btn1_a_n     ( !(w_sw[0] || w_p1[5] || w_p1[7]) ),   // A, X
        .i_btn1_b_n     ( !(w_sw[1] || w_p1[4] || w_p1[6]) ),   // B, Y
        .i_btn1_sel_n   ( !w_p1[10] ),
        .i_btn1_start_n ( !(w_sw[7] || w_p1[11]) ),
        .i_btn1_up_n    ( !((w_dir[3] && !w_adjust) || w_p1[0]) ),  // SW5 or SW6 up: BTNU / BTND set a level
        .i_btn1_down_n  ( !((w_dir[2] && !w_adjust) || w_p1[1]) ),
        .i_btn1_left_n  ( !(w_dir[1] || w_p1[2]) ),
        .i_btn1_right_n ( !(w_dir[0] || w_p1[3]) ),
        .i_btn2_a_n     ( !(w_p2[5] || w_p2[7]) ),
        .i_btn2_b_n     ( !(w_p2[4] || w_p2[6]) ),
        .i_btn2_sel_n   ( !w_p2[10] ),
        .i_btn2_start_n ( !w_p2[11] ),
        .i_btn2_up_n    ( !w_p2[0] ),
        .i_btn2_down_n  ( !w_p2[1] ),
        .i_btn2_left_n  ( !w_p2[2] ),
        .i_btn2_right_n ( !w_p2[3] ),
        .o_beep         ( w_beep            ),
        .o_audio_level  ( w_level           ),
        .o_vga_hsync    ( w_hsync           ),  // The core's own raster: unused
        .o_vga_vsync    ( w_vsync           ),
        .o_vga_r        ( w_r               ),
        .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ),
        .o_ext_prg_adr  ( w_prg_adr         ),
        .i_ext_prg_rdat ( r_prg_rdat        ),
        .o_fb_we        ( w_fb_we           ),
        .o_fb_x         ( w_fb_x            ),
        .o_fb_y         ( w_fb_y            ),
        .o_fb_idx       ( w_fb_idx          ),
        .i_rt_clk_rst_n ( w_rst_n           ),  // The core's divider, as r_pix_div's
        .i_rt_mapper    ( r_mapper          ),
        .i_rt_mirror_v  ( r_mirror_v        ),
        .i_rt_chr_ram   ( r_chr_ram         ),
        .i_rt_chr_mask  ( r_chr_mask        ),
        .i_rt_chr_we    ( w_ld_chr          ),
        .i_rt_chr_adr   ( r_ld_adr[16:0]    ),
        .i_rt_chr_dat   ( r_ld_dat          ));

    //-----------------------------------------------------------------------------------
    // PRG ROM: block RAM, address and data registered (two system clocks); the card's
    // bytes are written while the console is in reset
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [7:0] r_prg [0:PRG_MAX-1];
    logic [PRG_AW-1:0]    r_prg_adr;
    initial $readmemh(`NES_ZED_PRG_HEX, r_prg, 0, PRG_BYTES - 1);

    always_ff @(posedge w_clk_pix) begin
        if (w_ld_prg) r_prg[r_ld_adr[PRG_AW-1:0]] <= r_ld_dat;
        r_prg_adr  <= w_prg_adr[PRG_AW-1:0] & r_prg_mask;
        r_prg_rdat <= r_prg[r_prg_adr];
    end

    //-----------------------------------------------------------------------------------
    // Video: two frame buffers and the 640x480 scanout
    //-----------------------------------------------------------------------------------
    wire  [17:0]          w_fb_rgb;             // From the frame buffer
    wire                  w_fb_hs, w_fb_vs, w_fb_de;
    wire  [17:0]          w_scan_rgb;           // After the scanlines
    wire                  w_scan_de;
    wire  [7:0]           w_scan_bar;

    nes_frame_buffer u_frame_buffer (
        .i_clk          ( w_clk_pix         ),
        .i_rst_n        ( w_pix_rst_n       ),
        .i_we           ( w_fb_we           ),
        .i_x            ( w_fb_x            ),
        .i_y            ( w_fb_y            ),
        .i_idx          ( w_fb_idx          ),
        .o_rgb          ( w_fb_rgb          ),
        .o_hsync        ( w_fb_hs           ),
        .o_vsync        ( w_fb_vs           ),
        .o_de           ( w_fb_de           ));

    zedboard_scanlines #(
        .CLK_HZ         ( 25_000_000        ),
        .W              ( 6                 ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk_pix         ),
        .i_mode         ( w_sw[6]           ),
        .i_up           ( w_dir[3] && w_scan_adj ),
        .i_down         ( w_dir[2] && w_scan_adj ),
        .i_rgb          ( w_fb_rgb          ),
        .i_hsync        ( w_fb_hs           ),
        .i_vsync        ( w_fb_vs           ),
        .i_de           ( w_fb_de           ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           ( w_scan_de         ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));

    assign o_vga_r = w_scan_rgb[17:14];         // Top 4 of each 6-bit colour
    assign o_vga_g = w_scan_rgb[11:8];
    assign o_vga_b = w_scan_rgb[5:2];

    //-----------------------------------------------------------------------------------
    // Audio: DC blocker on the APU level, then the codec
    //-----------------------------------------------------------------------------------
    // r_dc_acc holds the level's running average times 2^DC_SHIFT; the sample is the
    // level minus that average, times 128 (an 8-bit swing fills about half the range).
    logic [7:0]                   r_level;
    logic [DC_SHIFT+8:0]          r_dc_acc;
    logic signed [15:0]           r_sample;
    wire  signed [15:0]           w_audio;      // r_sample after the volume
    wire  [7:0]                   w_vol_bar;
    wire  signed [DC_SHIFT+10:0]  w_dc_diff = $signed({2'b00, r_level, DC_SHIFT'(0)}) -
                                              $signed({2'b00, r_dc_acc});

    always_ff @(posedge w_clk_pix) begin
        r_level <= w_level;                     // CPU-clock register, timed as related
        if (!w_pix_rst_n) begin
            r_dc_acc <= '0;
            r_sample <= '0;
        end else begin
            r_dc_acc <= r_dc_acc + (DC_SHIFT+9)'(r_level) - (DC_SHIFT+9)'(r_dc_acc >> DC_SHIFT);
            r_sample <= 16'(w_dc_diff >>> (DC_SHIFT - 7));
        end
    end

    zedboard_volume #(
        .CLK_HZ         ( 25_000_000        )
    ) u_volume (                                // SW5 up: BTNU / BTND, 3 dB a step
        .i_clk          ( w_clk_pix         ),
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
        .i_clk          ( w_clk_pix         ),
        .i_rst_n        ( w_pix_rst_n       ),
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
        .C ( w_clk_pix ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk_pix;
`endif

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink;
    logic [21:0]          r_fast;               // About 6 Hz while the card is read
    always_ff @(posedge w_clk_pix) r_fast <= r_fast + 1'b1;
    always_ff @(posedge w_clk_pix) begin
        if (!w_pix_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_fb_we && (w_fb_x == 8'd0) && (w_fb_y == 8'd0)) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        if (w_sw[5])      o_led <= w_vol_bar;
        else if (w_sw[6]) o_led <= w_scan_bar;
        else o_led <= {w_locked, |w_usb_present, w_sd_loaded, w_sd_err && (w_sd_code != 3'd1),
                       w_ac_error, w_ac_ready, 1'b0, w_sd_busy ? r_fast[21] : r_blink};
    end

endmodule
`default_nettype wire
