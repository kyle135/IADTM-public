//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md_zed_core.sv
//  Module:      md_zed_core
//  Description:
//      The Mega Drive (iadtm_ip/units/consoles/md) and everything md_zedboard_top puts
//      around it except the Xilinx primitives (MMCM, PS7, ODDR), so a bench can run it
//      with a model of the DDR port.
//
//      Cartridge: md_cart (header, battery RAM, $A130F1) with its ROM in the PS DDR
//      through md_ddr_cart. Two files go there: the ROM at BASE (padded to a power of two)
//      and a 16-byte descriptor at BASE + 4 MB. After each reset zedboard_sd_loader copies
//      them from an SD card in a PmodSD (JA, an image tagged "MD") through
//      zedboard_ddr_writer; without such a card, whatever make program wrote with xsdb
//      before the PL started is used. The descriptor:
//        "IADTM-MD", then the ROM's size in 16-bit words less 1 (32 bits, big-endian).
//      After reset, once the PS has released the PL (i_ps_rst_n) and the card has been
//      read, the descriptor is read through the cache. With the marker the size becomes md_cart's ROM mask and md
//      starts; without it (no image, or the DDR not set up) md stays in reset and LD5
//      lights. An AXI error or timeout lights LD4.
//      Battery RAM: md_cart's 64 KiB of block RAM, lost at power-off.
//
//      Video: md_vga_doubler, the 4-bit colours to the VGA port through the
//      scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      Audio: md's stereo samples, after zedboard_volume, to adau1761_out on
//      i_clk_codec (half the master clock, from the same MMCM: the codec's MCLK is
//      26.85 MHz, fs = MCLK / 512 = 52.4 kHz). The samples are registered on the master
//      clock and read on the codec clock; the two clocks are related, so that path is
//      timed.
//
//      Pads (md: {MODE, X, Y, Z, START, A, C, B, R, L, D, U}, 1 = pressed):
//        Pad 1: BTNU / BTND / BTNL / BTNR the D-pad (with SW5 up, BTNU / BTND are the
//        volume instead), SW0 A, SW1 B, SW2 C, SW3 X, SW4 Y, SW7 Start (up = pressed),
//        and the first USB controller.
//        Pad 2: the second USB controller.
//        USB (SNES layout): Y A, B B, A C, L X, X Y, R Z, Select Mode, Start Start.
//        Both pads are 3-button pads, or 6-button ones after a reset (BTNC) released with
//        BTNU held, until the next reset. SW6 up: the scanlines (below).
//      LEDs: LD0 blinks every 30 frames (fast while the card is read), LD1 md running,
//      LD2 codec set up, LD3 the codec never answered, LD4 an SD card error (a card that answered, then failed) or an AXI error, LD5 no
//      cartridge image, LD6 a USB controller ready, LD7 i_locked. With SW5 up: the volume
//      bar.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module md_zed_core
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] BASE    = 32'h1000_0000, // ROM byte 0 in the DDR
    parameter int          TIMEOUT = 1 << 20,       // AXI clocks without a handshake: an error
    parameter int          CLK_HZ  = 53_693_175     // Master clock
)
(   //------------------------------------------//---------------------------------------
    // Clocks and reset                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock, 53.693175 MHz
    input  wire           i_clk_codec,          // [CLK] i_clk / 2, in phase (same MMCM)
    input  wire           i_clk_100,            // [CLK] 100 MHz (the USB host)
    input  wire           i_locked,             // The MMCM is locked
    input  wire           i_rst_n,              // On i_clk: BTNC and lock
    input  wire           i_ps_rst_n,           // The PS has released the PL (FCLK_RESET0_N)
    //------------------------------------------//---------------------------------------
    // Board                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}, not synchronised
    input  wire  [7:0]    i_sw,                 // SW7-SW0, not synchronised
    output logic [7:0]    o_led,
    output logic [3:0]    o_vga_r,
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs,
    output wire           o_ac_bclk,            // ADAU1761 (MCLK is the top's)
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,
    output wire           o_ac_scl_oen,
    input  wire           i_ac_scl,
    output wire           o_ac_sda_oen,
    input  wire           i_ac_sda,
    inout  wire           io_usb1_dp,           // iCESugar PMOD-USBHOST in JC
    inout  wire           io_usb1_dn,
    inout  wire           io_usb2_dp,
    inout  wire           io_usb2_dn,
    output wire           o_sd_cs,              // Digilent PmodSD in JA
    output wire           o_sd_sclk,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64-bit (to S_AXI_HP0)
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [3:0]    o_awlen,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready,
    //------------------------------------------//---------------------------------------
    // Monitor (benches)                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_run,                // md is out of reset
    output logic          o_no_rom,             // No descriptor
    output logic          o_sd_loaded,          // The cartridge came from the SD card
    output logic          o_frame,              // Pulse: a VGA frame began
    output logic signed [15:0] o_snd_l,         // md's samples
    output logic signed [15:0] o_snd_r,
    output logic          o_halted              // The 68000 halted
);

    localparam int BLINK_FRAMES = 30;
    localparam logic [22:0] DESC = 23'h40_0000;  // Descriptor byte in the window

    //-----------------------------------------------------------------------------------
    // Input synchronisers
    //-----------------------------------------------------------------------------------
    logic [1:0][11:0]     r_in_s;
    logic [1:0]           r_ps_s;
    always_ff @(posedge i_clk) begin
        r_in_s <= {r_in_s[0], {i_btn, i_sw}};
        r_ps_s <= {r_ps_s[0], i_ps_rst_n};
    end
    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // SW6 up: the scanlines. BTNU / BTND set a level, the volume's (SW5) or the scanlines'
    wire                  w_scan_adj = w_sw[6] && !w_sw[5];
    wire                  w_adjust   = w_sw[5] || w_sw[6];      // Then they are not the pad's
    wire                  w_rst_n = i_rst_n && r_ps_s[1];

    //-----------------------------------------------------------------------------------
    // The SD card: its files into the DDR
    //-----------------------------------------------------------------------------------
    wire                  w_sd_we, w_sd_busy, w_sd_err, w_wr_busy, w_wr_err;
    wire  [31:0]          w_sd_wadr;
    wire  [7:0]           w_sd_wdat;
    wire  [2:0]           w_sd_code;
    wire                  w_sd_fault = w_sd_err && (w_sd_code != 3'd1);   // Not "no card"

    zedboard_sd_loader #(
        .TAG            ( "MD      "        ),
        .HALF_SLOW      ( 90                ),  // 298 kHz
        .HALF_FAST      ( 3                 )   // 8.95 MHz
    ) u_sd (
        .i_clk ( i_clk ), .i_rst_n ( w_rst_n ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_sd_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( o_sd_loaded ), .o_none ( ), .o_wrong ( ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( ), .o_next_blk ( ));

    zedboard_ddr_writer #( .TIMEOUT ( TIMEOUT ) ) u_ddr_wr (
        .i_clk ( i_clk ), .i_rst_n ( w_rst_n ),
        .i_we ( w_sd_we ), .i_wadr ( w_sd_wadr ), .i_wdat ( w_sd_wdat ),
        .o_busy ( w_wr_busy ), .o_err ( w_wr_err ),
        .o_awaddr ( o_awaddr ), .o_awlen ( o_awlen ), .o_awvalid ( o_awvalid ), .i_awready ( i_awready ),
        .o_wdata ( o_wdata ), .o_wlast ( o_wlast ), .o_wvalid ( o_wvalid ), .i_wready ( i_wready ),
        .i_bresp ( i_bresp ), .i_bvalid ( i_bvalid ), .o_bready ( o_bready ));

    //-----------------------------------------------------------------------------------
    // Cartridge ROM in the DDR, and the descriptor read at reset
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { B_WAIT, B_DESC, B_RUN, B_NONE } boot_t;
    boot_t                r_boot;
    logic [2:0]           r_word;               // Descriptor word being read
    logic [20:0]          r_mask;               // ROM words - 1
    logic                 r_mark_ok;
    wire                  w_cache_busy, w_cache_err, w_cache_rdy;
    wire  [15:0]          w_cache_dat;
    wire                  w_rom_rd;
    wire  [21:1]          w_rom_adr;

    wire                  w_boot_rd  = (r_boot == B_DESC);
    wire  [22:0]          w_cache_adr = w_boot_rd ? (DESC | {19'd0, r_word, 1'b0})
                                                  : {1'b0, w_rom_adr, 1'b0};

    md_ddr_cart #(
        .CACHE_ADR      ( 16                ),
        .ADR_W          ( 23                ),
        .BASE           ( BASE              ),
        .TIMEOUT        ( TIMEOUT           )
    ) u_cache (
        .i_clk          ( i_clk             ),
        .i_rst_n        ( w_rst_n           ),
        .i_rd           ( w_boot_rd || (r_boot == B_RUN && w_rom_rd) ),
        .i_adr          ( w_cache_adr       ),
        .o_dat          ( w_cache_dat       ),
        .o_rdy          ( w_cache_rdy       ),
        .o_busy         ( w_cache_busy      ),
        .o_err          ( w_cache_err       ),
        .o_fill         (                   ),
        .o_araddr       ( o_araddr          ),
        .o_arvalid      ( o_arvalid         ),
        .i_arready      ( i_arready         ),
        .o_arlen        ( o_arlen           ),
        .i_rdata        ( i_rdata           ),
        .i_rresp        ( i_rresp           ),
        .i_rlast        ( i_rlast           ),
        .i_rvalid       ( i_rvalid          ),
        .o_rready       ( o_rready          ));

    // "IADTM-MD" as four big-endian words
    function automatic logic [15:0] mark(input logic [2:0] w);
        case (w)
            3'd0:    mark = 16'h4941;           // "IA"
            3'd1:    mark = 16'h4454;           // "DT"
            3'd2:    mark = 16'h4D2D;           // "M-"
            default: mark = 16'h4D44;           // "MD"
        endcase
    endfunction

    // The cache answers the word at w_cache_adr a clock after it appears, so a word is
    // taken only once the address has been steady for a clock (r_word_q).
    logic [2:0]           r_word_q;
    always_ff @(posedge i_clk) begin : BOOT
        r_word_q <= r_word;
        if (!w_rst_n) begin
            r_boot    <= B_WAIT;
            r_word    <= '0;
            r_mark_ok <= 1'b1;
            r_mask    <= '0;
        end
        else case (r_boot)
            B_WAIT: if (!w_cache_busy && !w_sd_busy && !w_wr_busy) r_boot <= B_DESC;
            B_DESC: begin
                if (w_cache_err)
                    r_boot <= B_NONE;
                else if (w_cache_rdy && r_word_q == r_word) begin
                    if (r_word < 3'd4 && w_cache_dat != mark(r_word)) r_mark_ok <= 1'b0;
                    if (r_word == 3'd4) r_mask[20:16] <= w_cache_dat[4:0];
                    if (r_word == 3'd5) begin
                        r_mask[15:0] <= w_cache_dat;
                        r_boot <= r_mark_ok ? B_RUN : B_NONE;
                    end
                    r_word <= r_word + 3'd1;
                end
            end
            default: ;
        endcase
    end : BOOT

    //-----------------------------------------------------------------------------------
    // Pads
    //-----------------------------------------------------------------------------------
    // USB controllers (zedboard_usb_pad), pressed = 1:
    // [11] Start [10] Select [9] R [8] L [7] X [6] Y [5] A [4] B [3] Right [2] Left
    // [1] Down [0] Up
    wire  [11:0]          w_p1, w_p2;
    wire  [1:0]           w_usb_present;

    zedboard_usb_pad u_usb_pad (
        .i_clk_100      ( i_clk_100         ),
        .i_clk          ( i_clk             ),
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

    // md's order: {MODE, X, Y, Z, START, A, C, B, R, L, D, U}
    function automatic logic [11:0] usb_md(input logic [11:0] p);
        usb_md = {p[10], p[8], p[7], p[9], p[11], p[6], p[5], p[4], p[3], p[2], p[1], p[0]};
    endfunction

    logic [11:0]          r_pad1, r_pad2;
    // Hold BTNU as the reset ends (BTNC released) for 6-button pads, until the next reset
    logic                 r_six = 1'b0;
    always_ff @(posedge i_clk) if (!i_rst_n) r_six <= w_dir[3];

    logic [1:0]           r_pad_type;
    always_ff @(posedge i_clk) begin : PADS
        r_pad1 <= usb_md(w_p1) | {1'b0, w_sw[3], w_sw[4], 1'b0, w_sw[7], w_sw[0], w_sw[2],
                                  w_sw[1], w_dir[0], w_dir[1], w_dir[2] && !w_adjust,
                                  w_dir[3] && !w_adjust};
        r_pad2 <= usb_md(w_p2);
        r_pad_type <= r_six ? 2'd2 : 2'd1;
    end : PADS

    //-----------------------------------------------------------------------------------
    // The console and its cartridge
    //-----------------------------------------------------------------------------------
    wire          w_cart_rd, w_cart_wr, w_cart_ready, w_dev_wr, w_cart_hdr;
    wire  [21:1]  w_cart_adr;
    wire  [15:0]  w_cart_dat, w_dev_dat;
    wire  [ 4:0]  w_dev_sel;
    wire  [15:1]  w_dev_adr;
    wire  [ 1:0]  w_dev_be;
    wire          w_cart_rst_n = w_rst_n && (r_boot == B_RUN);
    logic         r_run;

    always_ff @(posedge i_clk) begin : RUN
        r_run <= w_cart_rst_n && w_cart_hdr;
    end : RUN

    md_cart u_md_cart (
        .i_clk         ( i_clk         ), .i_rst_n       ( w_cart_rst_n  ),
        .o_ready       ( w_cart_hdr    ),
        .i_rd          ( w_cart_rd     ), .i_wr          ( w_cart_wr     ),
        .i_adr         ( w_cart_adr    ), .i_be          ( w_dev_be      ),
        .i_dat         ( w_dev_dat     ), .o_dat         ( w_cart_dat    ),
        .o_dat_ready   ( w_cart_ready  ),
        .i_time_wr     ( w_dev_wr && w_dev_sel[3] ), .i_time_adr ( w_dev_adr[7:1] ),
        .i_rom_mask    ( r_mask        ), .o_rom_rd      ( w_rom_rd      ),
        .o_rom_adr     ( w_rom_adr     ), .i_rom_dat     ( w_cache_dat   ),
        .i_rom_ready   ( w_cache_rdy && (r_boot == B_RUN) ),
        .o_bat_present (               ), .i_bat_adr     ( 15'd0         ),
        .i_bat_wr      ( 1'b0          ), .i_bat_dat     ( 16'd0         ),
        .o_bat_dat     (               ), .o_bat_dirty   (               ),
        .i_bat_clean   ( 1'b0          ));

    wire          w_pix_ce, w_hsync_n, w_vsync_n, w_de, w_h40;
    wire  [3:0]   w_r, w_g, w_b;
    wire signed [15:0] w_snd_l, w_snd_r;

    /* verilator lint_off PINCONNECTEMPTY */
    md u_md (
        .i_clk         ( i_clk         ), .i_rst_n       ( r_run         ),
        .o_ce_68k      (               ), .o_ce_fm       (               ),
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
        .o_pix_ce      ( w_pix_ce      ), .o_hsync_n     ( w_hsync_n     ),
        .o_vsync_n     ( w_vsync_n     ), .o_de          ( w_de          ),
        .o_h40         ( w_h40         ), .o_r           ( w_r           ),
        .o_g           ( w_g           ), .o_b           ( w_b           ),
        .o_psg_wr      (               ), .o_psg_dat     (               ),
        .o_snd_tick    (               ), .o_snd_l       ( w_snd_l       ),
        .o_snd_r       ( w_snd_r       ),
        .i_pad1_type   ( r_pad_type    ), .i_pad1        ( r_pad1        ),
        .i_pad2_type   ( r_pad_type    ), .i_pad2        ( r_pad2        ),
        .i_th          ( 3'b111        ),
        .o_mon_as_n    (               ), .o_mon_rd_wr_n (               ),
        .o_mon_uds_n   (               ), .o_mon_lds_n   (               ),
        .o_mon_adr     (               ), .o_mon_fc      (               ),
        .o_mon_dat     (               ), .o_mon_dtack_n (               ),
        .o_mon_region  (               ), .o_mon_ipl_n   (               ),
        .o_halted      ( o_halted      ));
    /* verilator lint_on PINCONNECTEMPTY */

    assign o_run    = r_run;
    assign o_no_rom = (r_boot == B_NONE);
    assign o_snd_l  = w_snd_l;
    assign o_snd_r  = w_snd_r;

    //-----------------------------------------------------------------------------------
    // Video
    //-----------------------------------------------------------------------------------
    wire          w_vga_hs_n, w_vga_vs_n, w_vga_de;
    wire  [ 3:0]  w_vga_r, w_vga_g, w_vga_b;
    wire  [ 7:0]  w_scan_bar;

    md_vga_doubler u_vga (
        .i_clk         ( i_clk         ), .i_rst_n       ( i_rst_n       ),
        .i_pix_ce      ( w_pix_ce      ), .i_hsync_n     ( w_hsync_n     ),
        .i_vsync_n     ( w_vsync_n     ), .i_de          ( w_de          ),
        .i_h40         ( w_h40         ),
        .i_r           ( w_r           ), .i_g           ( w_g           ),
        .i_b           ( w_b           ),
        .o_hsync_n     ( w_vga_hs_n    ), .o_vsync_n     ( w_vga_vs_n    ),
        .o_de          ( w_vga_de      ),
        .o_r           ( w_vga_r       ), .o_g           ( w_vga_g       ),
        .o_b           ( w_vga_b       ), .o_frame       ( o_frame       ));

    zedboard_scanlines #(
        .CLK_HZ         ( CLK_HZ            ),
        .W              ( 4                 ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( i_clk             ),
        .i_mode         ( w_sw[6]           ),
        .i_up           ( w_dir[3] && w_scan_adj ),
        .i_down         ( w_dir[2] && w_scan_adj ),
        .i_rgb          ( {w_vga_r, w_vga_g, w_vga_b} ),
        .i_hsync        ( w_vga_hs_n        ),
        .i_vsync        ( w_vga_vs_n        ),
        .i_de           ( w_vga_de          ),
        .o_rgb          ( {o_vga_r, o_vga_g, o_vga_b} ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));

    //-----------------------------------------------------------------------------------
    // Audio
    //-----------------------------------------------------------------------------------
    wire signed [15:0]    w_vol_l, w_vol_r;
    wire  [7:0]           w_vol_bar;
    logic signed [15:0]   r_aud_l, r_aud_r;

    zedboard_volume #(
        .CLK_HZ         ( CLK_HZ            )
    ) u_volume (                                // SW5 up: BTNU / BTND, 3 dB a step
        .i_clk          ( i_clk             ),
        .i_mode         ( w_sw[5]           ),
        .i_up           ( w_dir[3]          ),
        .i_down         ( w_dir[2]          ),
        .i_left         ( w_snd_l           ),
        .i_right        ( w_snd_r           ),
        .o_left         ( w_vol_l           ),
        .o_right        ( w_vol_r           ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));

    always_ff @(posedge i_clk) begin
        r_aud_l <= w_vol_l;
        r_aud_r <= w_vol_r;
    end

    // The codec's side: reset synchronised to its clock
    logic [2:0]           r_codec_rst;
    always_ff @(posedge i_clk_codec) r_codec_rst <= {r_codec_rst[1:0], i_rst_n};

    wire                  w_ac_ready_c, w_ac_error_c;

    adau1761_out #(
        .WAIT_CLKS      ( 322000            ),  // 12 ms at 26.85 MHz
        .SCL_DIV        ( 160               )   // 84 kHz SCL
    ) u_codec (
        .i_clk          ( i_clk_codec       ),
        .i_rst_n        ( r_codec_rst[2]    ),
        .i_left         ( r_aud_l           ),
        .i_right        ( r_aud_r           ),
        .o_bclk         ( o_ac_bclk         ),
        .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( o_ac_scl_oen      ),
        .i_scl          ( i_ac_scl          ),
        .o_sda_oen      ( o_ac_sda_oen      ),
        .i_sda          ( i_ac_sda          ),
        .o_ready        ( w_ac_ready_c      ),
        .o_error        ( w_ac_error_c      ));

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [1:0]           r_ac_ready_s, r_ac_error_s;
    logic [5:0]           r_blink_cnt;
    logic                 r_blink;
    logic [22:0]          r_fast;               // About 6 Hz while the card is read
    always_ff @(posedge i_clk) begin : LEDS
        r_ac_ready_s <= {r_ac_ready_s[0], w_ac_ready_c};
        r_ac_error_s <= {r_ac_error_s[0], w_ac_error_c};
        r_fast <= r_fast + 1'b1;
        if (!i_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (o_frame) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        if (w_sw[5]) o_led <= w_vol_bar;
        else if (w_sw[6]) o_led <= w_scan_bar;
        else o_led <= {i_locked, |w_usb_present, o_no_rom, w_cache_err || w_sd_fault || w_wr_err,
                       r_ac_error_s[1], r_ac_ready_s[1], r_run,
                       w_sd_busy ? r_fast[22] : r_blink};
    end : LEDS

endmodule : md_zed_core
`default_nettype wire
