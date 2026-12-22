//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        snes_zedboard_top.sv
//  Module:      snes_zedboard_top
//  Description:
//      The SNES on the ZedBoard's PL: snes_board (from the QMTECH EP4CGX150 build) with
//      its built-in 32 KB cartridge in block RAM, the line-doubled picture on the
//      ZedBoard's 12-bit VGA port, the sound through the ADAU1761 codec, and the board's
//      buttons and switches as pad 1.
//      Cartridges of up to 4 MB come from an SD card into the PS DDR (snes_ddr_cart, over
//      S_AXI_HP0 on the master clock), so the PS must have been set up by ps7_init
//      (make program does it over JTAG with xsdb) before the bitstream is used.
//
//      Clocks: an MMCM makes the 21.477 MHz master clock and twice that from GCLK
//      (100 MHz x 47.25 / 5 = 945 MHz VCO, / 44 and / 22, both exact).
//
//      Pad 1 is a model of a standard pad's shift register, fed by:
//        BTNU/BTND/BTNL/BTNR  Up/Down/Left/Right
//        SW0 A, SW1 B, SW2 X, SW3 R, SW4 L, SW7 Start (up = held)
//      and by a USB controller (zedboard_usb_pad, the PMOD-USBHOST in JC), whose twelve
//      buttons are the pad's (Y only from there). A second controller is pad 2; without one
//      pad 2 reads as nothing pressed.
//      SW5 up: BTNU / BTND are the volume (below), not Up and Down. BTNC: reset.
//      Y and Select are on the USB controllers only.
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//
//      Audio: the DSP's 16-bit stereo samples (32 kHz, held between samples) through
//      adau1761_out to the headphone and line-out jacks; MCLK is the master clock, so the
//      codec runs at 41.95 kHz and averages each 512-clock frame. The codec's outputs are
//      fixed at 0 dB; the level is set in the FPGA (zedboard_volume): with SW5 up, BTNU /
//      BTND step it 3 dB (16 levels, mute to 0 dB, -12 dB after configuration), and the
//      LEDs show it as a bar.
//
//      Not connected on this board: the UART loader (the ZedBoard's USB-UART is on the
//      PS side; i_rxd is held idle), the SDRAM (none on the PL side), and the 1-bit audio
//      (the codec takes the samples instead).
//
//      ROM: after each reset (power-up or BTNC) snes_sd_loader looks for a ROM image on a
//      Digilent PmodSD in JA (written by sw/snes_sd_image.py) and copies it into the PS DDR
//      through snes_ddr_cart; the SNES is held in reset until it has finished, then runs
//      that ROM through the cache, with the SRAM its header asks for (up to 32 KB, block
//      RAM, lost at power-off). Without an image the built-in ROM (the demo, or SNES_ROM)
//      runs.
//
//      LEDs: LD0 blinks every 30 frames (about once a second), LD1 a line ran out of
//      time (sticky), LD4-LD2 error code (0 = none; SD: 1 CMD0 ... 6 data token; 7 the
//      DDR did not answer or answered an error: has ps7_init run?), LD5 the card has no
//      ROM image, LD6 a ROM was loaded from the card, LD7 MMCM locked.
//
//  Date:        2026-12-04 (PS DDR cartridge 2026-12-05, sound 2026-12-06)
//---------------------------------------------------------------------------------------
`default_nettype none
`include "snes_rom_path.svh"                    // `define SNES_ROM_HEX, written by make
module snes_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}
    input  wire  [7:0]    i_sw,                 // SW7-SW0: pad buttons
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
    // Digilent PmodSD in JA (SPI mode)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,              // JA1 CS
    output wire           o_sd_mosi,            // JA2 MOSI (card CMD)
    input  wire           i_sd_miso,            // JA3 MISO (card DAT0)
    output wire           o_sd_sclk,            // JA4 SCLK
    //------------------------------------------//---------------------------------------
    // ADAU1761 audio codec                     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_ac_mclk,            // Master clock, forwarded
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,           // DAC data (AC-GPIO0)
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
    inout  wire           io_usb2_dn            // JC7: bottom socket D-
);

    localparam int BLINK_FRAMES = 30;           // LD0 half period, in frames
    localparam int ROM_ADR      = 15;           // Built-in ROM: 32 KB of block RAM
    localparam int CART_ADR     = 22;           // Largest ROM from the card: 4 MB, in the DDR
    localparam int SRAM_ADR     = 15;           // Cartridge SRAM: 32 KB of block RAM
    localparam int CACHE_ADR    = 16;           // ROM cache: 64 KB of block RAM

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_clk2, w_locked;
`ifdef XILINX_VIVADO
    wire                  w_fb, w_clk_unbuf, w_clk2_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0  ),
        .DIVCLK_DIVIDE    ( 5     ),            // 20 MHz at the phase detector
        .CLKFBOUT_MULT_F  ( 47.25 ),            // VCO 945 MHz
        .CLKOUT0_DIVIDE_F ( 44.0  ),            // 21.4773 MHz master clock
        .CLKOUT1_DIVIDE   ( 22    )             // 42.9545 MHz, edges aligned with CLKOUT0
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .CLKOUT1  ( w_clk2_unbuf ), .LOCKED ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (), .CLKOUT3B (),
        .CLKOUT4  (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg_clk  ( .I ( w_clk_unbuf  ), .O ( w_clk  ) );
    BUFG u_bufg_clk2 ( .I ( w_clk2_unbuf ), .O ( w_clk2 ) );
`else
    logic                 r_c2 = 1'b0, r_c1 = 1'b0;    // Behavioural clocks for simulation
    always #11.64 r_c2 = ~r_c2;
    always @(posedge r_c2) r_c1 <= ~r_c1;
    assign w_clk2   = r_c2;
    assign w_clk    = r_c1;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Reset (as snes_board_top, also held until the PS releases the PL) and synchronisers
    //-----------------------------------------------------------------------------------
    wire                  w_fclk_resetn;        // FCLK_RESET0_N: high once ps7_post_config ran
    logic [1:0]           r_fclk_s;             // ... on the master clock
    logic [3:0]           r_rst_sr;
    logic [1:0][11:0]     r_pad_s;              // Buttons and switches, synchronised
    wire                  w_rst_n = r_rst_sr[3];
    wire                  w_snes_rst_n;         // Released once the SD loader has finished

    always_ff @(posedge w_clk) begin
        r_fclk_s <= {r_fclk_s[0], w_fclk_resetn};
        if (i_btn_c || !w_locked || !r_fclk_s[1]) r_rst_sr <= '0;
        else                                      r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_pad_s <= {r_pad_s[0], {i_btn, i_sw}};
    end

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

    // Pad bit order (first out first): B Y Select Start Up Down Left Right A X L R
    function automatic logic [11:0] pad_order(input logic [11:0] p);    // From the USB pad's
        return {p[4], p[6], p[10], p[11], p[0], p[1], p[2], p[3], p[5], p[7], p[8], p[9]};
    endfunction
    wire  [3:0]           w_dir = r_pad_s[1][11:8];     // {U, D, L, R}
    wire  [7:0]           w_sw  = r_pad_s[1][7:0];
    wire                  w_vol_mode = w_sw[5];        // BTNU / BTND are the volume
    wire                  w_scan_adj = w_sw[6] && !w_sw[5];     // ... or the scanlines
    wire                  w_adjust   = w_sw[5] || w_sw[6];      // Then they are not the pad's
    wire  [11:0]          w_held = { w_sw[1], 1'b0,    1'b0,    w_sw[7],    // Y and Select: USB only
                                     w_dir[3] && !w_adjust, w_dir[2] && !w_adjust,
                                     w_dir[1], w_dir[0],
                                     w_sw[0], w_sw[2], w_sw[4], w_sw[3] } | pad_order(w_p1);
    wire  [11:0]          w_held2 = pad_order(w_p2);

    //-----------------------------------------------------------------------------------
    // The pads: latch high loads the buttons; each rising pin clock shifts the next out.
    // Data is low for a held button; the four ID bits read high, then low after 16.
    //-----------------------------------------------------------------------------------
    wire                  w_joy_latch, w_joy_clk1, w_joy_clk2;
    logic [15:0]          r_pad_sr, r_pad2_sr;
    logic                 r_joy_clk1_q, r_joy_clk2_q;

    always_ff @(posedge w_clk) begin
        r_joy_clk1_q <= w_joy_clk1;
        if (!w_rst_n) begin
            r_pad_sr <= '1;
        end else if (w_joy_latch) begin
            r_pad_sr <= {~w_held, 4'b1111};
        end else if (w_joy_clk1 && !r_joy_clk1_q) begin
            r_pad_sr <= {r_pad_sr[14:0], 1'b0};
        end
        r_joy_clk2_q <= w_joy_clk2;
        if (!w_rst_n || !w_two) begin                   // No pad 2: the line stays high
            r_pad2_sr <= '1;
        end else if (w_joy_latch) begin
            r_pad2_sr <= {~w_held2, 4'b1111};
        end else if (w_joy_clk2 && !r_joy_clk2_q) begin
            r_pad2_sr <= {r_pad2_sr[14:0], 1'b0};
        end
    end

    //-----------------------------------------------------------------------------------
    // ROM from the SD card: after each reset (power-up or BTNC) the loader reads the card;
    // the SNES starts when it has finished, with the card's ROM or, without one, as before
    //-----------------------------------------------------------------------------------
    wire                  w_rom_we, w_rom_hirom, w_sd_busy, w_sd_loaded, w_sd_none, w_sd_err;
    wire  [CART_ADR-1:0]  w_rom_wadr;
    wire  [7:0]           w_rom_wdat;
    wire  [2:0]           w_sd_err_code;
    wire  [15:0]          w_rom_blocks;
    wire  [3:0]           w_rom_sram;

    snes_sd_loader #(
        .ADR_W      ( CART_ADR      )
    ) u_sd (
        .i_clk      ( w_clk         ), .i_rst_n    ( w_rst_n       ),
        .o_cs       ( o_sd_cs       ), .o_sclk     ( o_sd_sclk     ),
        .o_mosi     ( o_sd_mosi     ), .i_miso     ( i_sd_miso     ),
        .o_we       ( w_rom_we      ), .o_wadr     ( w_rom_wadr    ), .o_wdat ( w_rom_wdat ),
        .o_hirom    ( w_rom_hirom   ), .o_blocks   ( w_rom_blocks  ), .o_sram ( w_rom_sram ),
        .o_busy     ( w_sd_busy     ),
        .o_loaded   ( w_sd_loaded   ), .o_none     ( w_sd_none     ),
        .o_err      ( w_sd_err      ), .o_err_code ( w_sd_err_code ));

    //-----------------------------------------------------------------------------------
    // The card's ROM in the PS DDR, read through a cache (S_AXI_HP0 on the master clock)
    //-----------------------------------------------------------------------------------
    wire                  w_ext_rd, w_ext_rdy, w_cart_busy, w_cart_err;
    wire  [21:0]          w_ext_adr;
    wire  [7:0]           w_ext_dat;
    wire  [31:0]          w_araddr, w_awaddr;
    wire  [3:0]           w_arlen;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [1:0]           w_rresp, w_bresp;

    snes_ddr_cart #(
        .CACHE_ADR  ( CACHE_ADR     )
    ) u_cart (
        .i_clk      ( w_clk         ), .i_rst_n    ( w_rst_n       ),
        .i_we       ( w_rom_we      ), .i_wadr     ( w_rom_wadr    ), .i_wdat  ( w_rom_wdat ),
        .o_busy     ( w_cart_busy   ),
        .i_rd       ( w_ext_rd      ), .i_adr      ( w_ext_adr     ),
        .o_dat      ( w_ext_dat     ), .o_rdy      ( w_ext_rdy     ),
        .o_err      ( w_cart_err    ), .o_fill     (               ),
        .o_araddr   ( w_araddr      ), .o_arvalid  ( w_arvalid     ), .i_arready ( w_arready ),
        .o_arlen    ( w_arlen       ),
        .i_rdata    ( w_rdata       ), .i_rresp    ( w_rresp       ), .i_rlast   ( w_rlast   ),
        .i_rvalid   ( w_rvalid      ), .o_rready   ( w_rready      ),
        .o_awaddr   ( w_awaddr      ), .o_awvalid  ( w_awvalid     ), .i_awready ( w_awready ),
        .o_wdata    ( w_wdata       ), .o_wvalid   ( w_wvalid      ), .i_wready  ( w_wready  ),
        .i_bresp    ( w_bresp       ), .i_bvalid   ( w_bvalid      ), .o_bready  ( w_bready  ));

    // The PS, only for its HP0 port (outside Vivado nothing answers: a card's ROM then ends
    // in a DDR error, LD4-LD2 7)
    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( w_clk     ),
        .i_araddr  ( w_araddr  ), .i_arid ( 6'd0 ), .i_arlen ( w_arlen ), .i_arsize ( 2'b11 ),
        .i_arburst ( 2'b01     ), .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid  (      ), .o_rresp ( w_rresp ), .o_rlast  ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready  ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0    ), .i_awsize ( 2'b11 ),
        .i_awburst ( 2'b01     ), .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid  ( 6'd0 ), .i_wstrb ( 8'hFF   ), .i_wlast  ( 1'b1 ),
        .i_wvalid  ( w_wvalid  ), .o_wready  ( w_wready  ),
        .o_bid     (           ), .o_bresp   ( w_bresp   ), .o_bvalid  ( w_bvalid ),
        .i_bready  ( w_bready  ),
        .o_fclk_resetn ( w_fclk_resetn ));

    assign w_snes_rst_n = w_rst_n && !w_sd_busy && !w_cart_busy;

    //-----------------------------------------------------------------------------------
    // The SNES
    //-----------------------------------------------------------------------------------
    wire                  w_frame, w_overrun, w_loading;
    wire  [4:0]           w_r, w_g, w_b;
    wire                  w_vga_hs, w_vga_vs;
    wire  [14:0]          w_scan_rgb;
    wire  [7:0]           w_scan_bar;
    wire  [15:0]          w_sample_l, w_sample_r;

    snes_board #(
        .DEMO_ADR           ( ROM_ADR           ),
        .SRAM_ADR           ( SRAM_ADR          ),
        .ROM_HEX            ( `SNES_ROM_HEX     )
    ) u_board (
        .i_clk              ( w_clk             ), // [I][1]   Master clock
        .i_clk2             ( w_clk2            ), // [I][1]   Twice the master clock
        .i_rst_n            ( w_snes_rst_n      ), // [I][1]   Reset active-low
        .o_hsync            ( w_vga_hs          ), // [O][1]
        .o_vsync            ( w_vga_vs          ), // [O][1]
        .o_r                ( w_r               ), // [O][5]
        .o_g                ( w_g               ), // [O][5]
        .o_b                ( w_b               ), // [O][5]
        .o_audio_l          (                   ), // [O][1]   Not connected
        .o_audio_r          (                   ), // [O][1]
        .o_sample_l         ( w_sample_l        ), // [O][16]  To the codec
        .o_sample_r         ( w_sample_r        ), // [O][16]
        .o_joy_latch        ( w_joy_latch       ), // [O][1]
        .o_joy_clk1         ( w_joy_clk1        ), // [O][1]
        .o_joy_clk2         ( w_joy_clk2        ), // [O][1]
        .i_joy_d1_n         ( r_pad_sr[15]      ), // [I][1]   Pad 1 (model)
        .i_joy_d2_n         ( r_pad2_sr[15]     ), // [I][1]   Pad 2 (model)
        .o_frame            ( w_frame           ), // [O][1]
        .o_overrun          ( w_overrun         ), // [O][1]
        .o_loading          ( w_loading         ), // [O][1]
        .i_rom_we           ( 1'b0              ), // [I][1]   The built-in ROM is fixed
        .i_rom_wadr         ( '0                ), // [I][15]
        .i_rom_wdat         ( 8'h00             ), // [I][8]
        .i_rom_hirom        ( 1'b0              ), // [I][1]   LoROM
        .i_ext_en           ( w_sd_loaded       ), // [I][1]   The card's ROM, from the DDR
        .i_ext_hirom        ( w_rom_hirom       ), // [I][1]
        .i_ext_rom_mask     ( 22'((32'(w_rom_blocks) << 9) - 32'd1) ), // [I][22]
        .i_ext_sram_en      ( w_rom_sram != 4'd0 ), // [I][1]
        .i_ext_sram_mask    ( 17'((32'd1024 << w_rom_sram) - 32'd1) ), // [I][17]
        .o_ext_rd           ( w_ext_rd          ), // [O][1]
        .o_ext_adr          ( w_ext_adr         ), // [O][22]
        .i_ext_dat          ( w_ext_dat         ), // [I][8]
        .i_ext_rdy          ( w_ext_rdy         ), // [I][1]
        .i_rxd              ( 1'b1              ), // [I][1]   UART idle: no loads
        .o_txd              (                   ), // [O][1]
        .o_sd_clk           (                   ), // [O][1]   No SDRAM
        .o_sd_cke           (                   ),
        .o_sd_cs_n          (                   ),
        .o_sd_ras_n         (                   ),
        .o_sd_cas_n         (                   ),
        .o_sd_we_n          (                   ),
        .o_sd_dqm           (                   ),
        .o_sd_ba            (                   ),
        .o_sd_a             (                   ),
        .o_sd_dq            (                   ),
        .o_sd_dq_oe         (                   ),
        .i_sd_dq            ( 16'h0000          ));

    // The scanlines. snes_board gives no DE: a SNES line is two VGA lines, so the lines
    // from the vertical sync to the picture are always an even number.
    zedboard_scanlines #(
        .CLK_HZ         ( 21_477_272        ),
        .W              ( 5                 ),
        .USE_DE         ( 1'b0              ),
        .HS_ODD         ( 1'b1              ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk             ),
        .i_mode         ( w_sw[6]           ),
        .i_up           ( w_dir[3] && w_scan_adj ),
        .i_down         ( w_dir[2] && w_scan_adj ),
        .i_rgb          ( {w_r, w_g, w_b}   ),
        .i_hsync        ( w_vga_hs          ),
        .i_vsync        ( w_vga_vs          ),
        .i_de           ( 1'b0              ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));
    assign o_vga_r = w_scan_rgb[14:11];         // 4 bits per colour on the ZedBoard
    assign o_vga_g = w_scan_rgb[9:6];
    assign o_vga_b = w_scan_rgb[4:1];

    //-----------------------------------------------------------------------------------
    // Audio: the volume (zedboard_volume: SW5 up, BTNU / BTND, 3 dB a step), then the codec
    //-----------------------------------------------------------------------------------
    wire  signed [15:0]   r_audio_l, r_audio_r;
    wire  [7:0]           w_vol_bar;

    zedboard_volume u_volume (
        .i_clk          ( w_clk             ),
        .i_mode         ( w_vol_mode        ),
        .i_up           ( w_dir[3]          ),
        .i_down         ( w_dir[2]          ),
        .i_left         ( $signed(w_sample_l) ),
        .i_right        ( $signed(w_sample_r) ),
        .o_left         ( r_audio_l         ),
        .o_right        ( r_audio_r         ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));

    wire                  w_scl_oen, w_sda_oen;

    adau1761_out u_codec (                      // Defaults: timed for a 21.477 MHz clock
        .i_clk          ( w_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_left         ( r_audio_l         ),
        .i_right        ( r_audio_r         ),
        .o_bclk         ( o_ac_bclk         ),
        .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( w_scl_oen         ),
        .i_scl          ( io_ac_scl         ),
        .o_sda_oen      ( w_sda_oen         ),
        .i_sda          ( io_ac_sda         ),
        .o_ready        (                   ),  // No LED left for these
        .o_error        (                   ));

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
        else if (w_sw[6]) o_led <= w_scan_bar;
        else o_led <= {w_locked, w_sd_loaded, w_sd_none,
                       w_cart_err ? 3'b111 : w_sd_err ? w_sd_err_code : 3'b000, w_overrun, r_blink};
    end

endmodule
`default_nettype wire
