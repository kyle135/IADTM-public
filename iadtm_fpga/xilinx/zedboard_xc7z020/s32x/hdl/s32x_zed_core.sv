//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_zed_core.sv
//  Module:      s32x_zed_core
//  Description:
//      The Sega 32X (iadtm_ip/units/consoles/s32x) and everything s32x_zedboard_top puts
//      around it except the Xilinx primitives (MMCM, PS7, ODDR), so a bench can run it with
//      models of the DDR ports. It is md_zed_core with `s32x` in the place of `md`; what
//      differs from it:
//
//        SDRAM      the 32X's 256 KB are in the PS DDR at BASE + 8 MB, through a port of
//                   their own (S_AXI_HP1), so the SH-2s do not wait for the cartridge's
//                   line fills.
//        Cartridge  md_cart and md_ddr_cart as there, with the same two files in the DDR; the
//                   SD card image is tagged "32X". A write to a mapper's register may
//                   coincide with a cartridge write by an SH-2, and md_cart has one data
//                   input for both, so the register write is kept until a clock without one.
//        Reset      with SW5 up, BTNR is the Mega Drive's reset button: the 68000 starts
//                   again and the SH-2s get VRES, with the 32X's state kept. BTNC is power-on:
//                   the card and the descriptor are read again. The SDRAM's DDR port sees
//                   neither, so no burst is cut off; its error stays until the PS is set
//                   up again.
//        Colours    the 32X's 5 bits lose the lowest on the 4-bit VGA port. The Mega
//                   Drive's own 4 bits are the upper ones, so they are exact.
//        Monitor    o_mon, for the PS's GPIO, which xsdb reads (sw/s32x_read.tcl).
//
//      Pads (s32x: {MODE, X, Y, Z, START, A, C, B, R, L, D, U}, 1 = pressed):
//        Pad 1: BTNU / BTND / BTNL / BTNR the D-pad (with SW5 up, BTNU / BTND are the
//        volume and BTNR the reset button instead), SW0 A, SW1 B, SW2 C, SW3 X, SW4 Y,
//        SW7 Start (up = pressed), and the first USB controller.
//        Pad 2: the second USB controller.
//        USB (SNES layout): Y A, B B, A C, L X, X Y, R Z, Select Mode, Start Start.
//        Both pads are 3-button pads, or 6-button ones after a reset (BTNC) released with
//        BTNU held, until the next reset. SW6 up: the scanlines (below).
//      LEDs: LD0 blinks every 30 frames (fast while the card is read), LD1 the console
//      running, LD2 codec set up, LD3 the codec never answered, LD4 an SD card error (a card
//      that answered, then failed) or an AXI error on either port, LD5 no cartridge image,
//      LD6 a USB controller ready, LD7 i_locked. With SW5 up: the volume bar.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_zed_core
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] BASE    = 32'h1000_0000, // ROM byte 0 in the DDR
    parameter int          TIMEOUT = 1 << 20,       // AXI clocks without a handshake: an error
    parameter int          CLK_HZ  = 53_693_175,    // Master clock
    parameter int          SAVE_QUIET = 25          // log2 clocks without a save write before the card is written (0.6 s)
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
    // Cartridge: AXI3 master, 64-bit (to S_AXI_HP0)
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
    // SDRAM: AXI3 master, 64-bit (to S_AXI_HP1); a write is one beat
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_ram_araddr,
    output logic          o_ram_arvalid,
    input  wire           i_ram_arready,
    output logic [3:0]    o_ram_arlen,
    input  wire  [63:0]   i_ram_rdata,
    input  wire  [1:0]    i_ram_rresp,
    input  wire           i_ram_rlast,
    input  wire           i_ram_rvalid,
    output logic          o_ram_rready,
    output logic [31:0]   o_ram_awaddr,
    output logic          o_ram_awvalid,
    input  wire           i_ram_awready,
    output logic [63:0]   o_ram_wdata,
    output logic [7:0]    o_ram_wstrb,
    output logic          o_ram_wvalid,
    input  wire           i_ram_wready,
    input  wire  [1:0]    i_ram_bresp,
    input  wire           i_ram_bvalid,
    output logic          o_ram_bready,
    //------------------------------------------//---------------------------------------
    // Monitor over JTAG (the PS's GPIO)        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_mon_sel,            // Not synchronised
    output logic [63:0]   o_mon,                // 0: the PCs, {slave, master}; 1: {save, SD, frames, status};
                                                // SD: {busy, wrong, none, err, 0, code}
                                                // save: {0, pend, code, err, busy, blocks, saves}
                                                // 2, 3: the FIFO's debug counts and data (s32x_dreq)
    //------------------------------------------//---------------------------------------
    // Monitor (benches)                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_run,                // The console is out of reset
    output logic          o_no_rom,             // No descriptor
    output logic          o_sd_loaded,          // The cartridge came from the SD card
    output logic          o_frame,              // Pulse: a VGA frame began
    output logic signed [15:0] o_snd_l,         // The console's samples
    output logic signed [15:0] o_snd_r,
    output logic          o_halted              // The 68000 halted
);

    localparam int BLINK_FRAMES = 30;
    localparam int RESET_HOLD   = 19;           // The reset button's filter, log 2 clocks: 10 ms
    localparam logic [22:0] DESC = 23'h40_0000;  // Descriptor byte in the window
    localparam logic [31:0] SDRAM_BASE = BASE + 32'h0080_0000;
    localparam logic [31:0] SAVE_ADR   = BASE + 32'h0070_0000;  // The card image's save file

    //-----------------------------------------------------------------------------------
    // Input synchronisers
    //-----------------------------------------------------------------------------------
    logic [1:0][11:0]     r_in_s;
    logic [1:0]           r_ps_s = '0;          // Low from configuration: the DDR port's reset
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
    wire                  w_sd_none, w_sd_wrong;        // For the monitor only
    wire                  w_ld_we, w_ld_rst_n, w_ld_cs, w_ld_sclk, w_ld_mosi, w_sd_hc;
    wire  [31:0]          w_sd_blk;
    wire                  w_sd_fault = w_sd_err && (w_sd_code != 3'd1);   // Not "no card"

    zedboard_sd_loader #(
        .TAG            ( "32X     "        ),
        .HALF_SLOW      ( 90                ),  // 298 kHz
        .HALF_FAST      ( 3                 )   // 8.95 MHz
    ) u_sd (
        .i_clk ( i_clk ), .i_rst_n ( w_ld_rst_n ),
        .o_cs ( w_ld_cs ), .o_sclk ( w_ld_sclk ), .o_mosi ( w_ld_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_ld_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( o_sd_loaded ), .o_none ( w_sd_none ), .o_wrong ( w_sd_wrong ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( ), .o_next_blk ( ), .o_blk ( w_sd_blk ), .o_hc ( w_sd_hc ));

    // The cartridge's battery RAM or EEPROM: the image's save file, written back to the card
    // once the game stops writing it, and before BTNC reads the card again
    wire  [14:0]          w_bat_adr;
    wire                  w_bat_wr, w_bat_dirty, w_bat_clean, w_save_pend, w_save_busy, w_save_err;
    wire  [15:0]          w_bat_wdat, w_bat_rdat;
    wire  [7:0]           w_save_nblk, w_save_count;
    wire  [2:0]           w_save_code;
    zedboard_sd_save #(
        .SAVE_ADR       ( SAVE_ADR          ),
        .AW             ( 15                ),  // md_cart's 64 KiB
        .HALF           ( 3                 ),  // 8.95 MHz, as the loader's fast clock
        .QUIET          ( SAVE_QUIET        )
    ) u_save (
        .i_clk ( i_clk ), .i_rst_n ( r_ps_s[1] ),
        .i_ld_req_n ( w_rst_n ), .o_ld_rst_n ( w_ld_rst_n ),
        .i_ld_we ( w_ld_we ), .i_ld_wadr ( w_sd_wadr ), .i_ld_wdat ( w_sd_wdat ), .i_ld_blk ( w_sd_blk ),
        .i_ld_hc ( w_sd_hc ), .i_ld_busy ( w_sd_busy ), .i_ld_loaded ( o_sd_loaded ),
        .i_ld_cs ( w_ld_cs ), .i_ld_sclk ( w_ld_sclk ), .i_ld_mosi ( w_ld_mosi ), .o_we ( w_sd_we ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_madr ( w_bat_adr ), .o_mwr ( w_bat_wr ), .o_mdat ( w_bat_wdat ), .i_mrdat ( w_bat_rdat ),
        .i_dirty ( w_bat_dirty ), .o_clean ( w_bat_clean ), .o_want ( ), .i_free ( 1'b1 ),
        .o_nblk ( w_save_nblk ), .o_pend ( w_save_pend ), .o_busy ( w_save_busy ), .o_err ( w_save_err ),
        .o_err_code ( w_save_code ), .o_count ( w_save_count ));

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

    // The console's order: {MODE, X, Y, Z, START, A, C, B, R, L, D, U}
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
                                  w_sw[1], w_dir[0] && !w_sw[5], w_dir[1], w_dir[2] && !w_adjust,
                                  w_dir[3] && !w_adjust};
        r_pad2 <= usb_md(w_p2);
        r_pad_type <= r_six ? 2'd2 : 2'd1;
    end : PADS

    logic                 r_run;                // The console is out of reset
    // The reset button, BTNR with SW5 up: taken once it has been steady for 10 ms
    logic                 r_reset_btn;
    logic [RESET_HOLD-1:0] r_reset_cnt;
    wire                  w_reset_raw = w_dir[0] && w_sw[5];
    always_ff @(posedge i_clk) begin : RESET_BUTTON
        if (!r_run) begin
            r_reset_btn <= 1'b0;
            r_reset_cnt <= '0;
        end
        else if (w_reset_raw == r_reset_btn)
            r_reset_cnt <= '0;
        else begin
            r_reset_cnt <= r_reset_cnt + 1'b1;
            if (&r_reset_cnt) r_reset_btn <= w_reset_raw;
        end
    end : RESET_BUTTON

    //-----------------------------------------------------------------------------------
    // The console and its cartridge
    //-----------------------------------------------------------------------------------
    wire          w_cart_rd, w_cart_wr, w_cart_ready, w_cart_hdr, w_time_wr;
    wire  [21:1]  w_cart_adr;
    wire  [15:0]  w_cart_dat, w_cart_wdat, w_time_dat;
    wire  [ 1:0]  w_cart_be, w_time_be;
    wire  [ 7:1]  w_time_adr;
    wire          w_cart_rst_n = w_rst_n && (r_boot == B_RUN);

    always_ff @(posedge i_clk) begin : RUN
        r_run <= w_cart_rst_n && w_cart_hdr;
    end : RUN

    // A mapper's register write waits for a clock without a cartridge write
    logic         r_time_wr;
    logic [ 7:1]  r_time_adr;
    logic [ 1:0]  r_time_be;
    logic [15:0]  r_time_dat;
    wire          w_time_go = r_time_wr && !w_cart_wr;
    always_ff @(posedge i_clk) begin : MAPPER
        if (w_time_wr) begin
            r_time_adr <= w_time_adr;
            r_time_be  <= w_time_be;
            r_time_dat <= w_time_dat;
        end
        if (!w_cart_rst_n)  r_time_wr <= 1'b0;
        else if (w_time_wr) r_time_wr <= 1'b1;
        else if (w_time_go) r_time_wr <= 1'b0;
    end : MAPPER

    md_cart u_md_cart (
        .i_clk         ( i_clk         ), .i_rst_n       ( w_cart_rst_n  ),
        .o_ready       ( w_cart_hdr    ),
        .i_rd          ( w_cart_rd     ), .i_wr          ( w_cart_wr     ),
        .i_adr         ( w_cart_adr    ),
        .i_be          ( w_time_go ? r_time_be  : w_cart_be   ),
        .i_dat         ( w_time_go ? r_time_dat : w_cart_wdat ),
        .o_dat         ( w_cart_dat    ), .o_dat_ready   ( w_cart_ready  ),
        .i_time_wr     ( w_time_go     ), .i_time_adr    ( r_time_adr    ),
        .i_rom_mask    ( r_mask        ), .o_rom_rd      ( w_rom_rd      ),
        .o_rom_adr     ( w_rom_adr     ), .i_rom_dat     ( w_cache_dat   ),
        .i_rom_ready   ( w_cache_rdy && (r_boot == B_RUN) ),
        .o_bat_present (               ), .i_bat_adr     ( w_bat_adr     ),
        .i_bat_wr      ( w_bat_wr      ), .i_bat_dat     ( w_bat_wdat    ),
        .o_bat_dat     ( w_bat_rdat    ), .o_bat_dirty   ( w_bat_dirty   ),
        .i_bat_clean   ( w_bat_clean   ));

    wire          w_pix_ce, w_hsync_n, w_vsync_n, w_de, w_h40;
    wire  [4:0]   w_r, w_g, w_b;
    wire signed [15:0] w_snd_l, w_snd_r;
    wire          w_ram_err, w_aden;
    wire  [31:0]  w_pc [2];
    wire  [127:0] w_dbg;

    /* verilator lint_off PINCONNECTEMPTY */
    s32x #(
        .MASTER_HZ     ( CLK_HZ        ),
        .SDRAM_BASE    ( SDRAM_BASE    )
    ) u_s32x (
        .i_clk         ( i_clk         ), .i_rst_n       ( r_run         ),
        .i_reset_btn   ( r_reset_btn   ),
        .i_rom_wr      ( 1'b0          ), .i_rom_adr     ( 11'd0         ),
        .i_rom_dat     ( 16'd0         ),
        .i_cart_n      ( 1'b0          ),
        .o_cart_rd     ( w_cart_rd     ), .o_cart_wr     ( w_cart_wr     ),
        .o_cart_adr    ( w_cart_adr    ), .o_cart_be     ( w_cart_be     ),
        .o_cart_dat    ( w_cart_wdat   ), .i_cart_dat    ( w_cart_dat    ),
        .i_cart_ready  ( w_cart_ready  ),
        .o_time_wr     ( w_time_wr     ), .o_time_adr    ( w_time_adr    ),
        .o_time_be     ( w_time_be     ), .o_time_dat    ( w_time_dat    ),
        .i_ddr_rst_n   ( r_ps_s[1]     ), .o_ddr_err     ( w_ram_err     ),
        .o_araddr      ( o_ram_araddr  ), .o_arvalid     ( o_ram_arvalid ),
        .i_arready     ( i_ram_arready ), .o_arlen       ( o_ram_arlen   ),
        .i_rdata       ( i_ram_rdata   ), .i_rresp       ( i_ram_rresp   ),
        .i_rlast       ( i_ram_rlast   ), .i_rvalid      ( i_ram_rvalid  ),
        .o_rready      ( o_ram_rready  ),
        .o_awaddr      ( o_ram_awaddr  ), .o_awvalid     ( o_ram_awvalid ),
        .i_awready     ( i_ram_awready ), .o_wdata       ( o_ram_wdata   ),
        .o_wstrb       ( o_ram_wstrb   ), .o_wvalid      ( o_ram_wvalid  ),
        .i_wready      ( i_ram_wready  ), .i_bresp       ( i_ram_bresp   ),
        .i_bvalid      ( i_ram_bvalid  ), .o_bready      ( o_ram_bready  ),
        .o_pix_ce      ( w_pix_ce      ), .o_hsync_n     ( w_hsync_n     ),
        .o_vsync_n     ( w_vsync_n     ), .o_de          ( w_de          ),
        .o_h40         ( w_h40         ), .o_r           ( w_r           ),
        .o_g           ( w_g           ), .o_b           ( w_b           ),
        .o_snd_tick    (               ), .o_snd_l       ( w_snd_l       ),
        .o_snd_r       ( w_snd_r       ),
        .i_pad1_type   ( r_pad_type    ), .i_pad1        ( r_pad1        ),
        .i_pad2_type   ( r_pad_type    ), .i_pad2        ( r_pad2        ),
        .i_th          ( 3'b111        ),
        .o_aden        ( w_aden        ), .o_sh2_retire  (               ),
        .o_sh2_pc      ( w_pc          ), .o_halted      ( o_halted      ),
        .o_dbg         ( w_dbg         ));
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
        .i_r           ( w_r[4:1]      ), .i_g           ( w_g[4:1]      ),
        .i_b           ( w_b[4:1]      ),
        .o_hsync_n     ( w_vga_hs_n    ), .o_vsync_n     ( w_vga_vs_n    ),
        .o_de          ( w_vga_de      ),
        .o_r           ( w_vga_r       ), .o_g           ( w_vga_g       ),
        .o_b           ( w_vga_b       ), .o_frame       ( o_frame       ));

    zedboard_scanlines #(
        .CLK_HZ         ( CLK_HZ            ),
        .W              ( 4                 )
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
    wire                  w_error = w_cache_err || w_ram_err || w_sd_fault || w_wr_err || w_save_err;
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
        else o_led <= {i_locked, |w_usb_present, o_no_rom, w_error,
                       r_ac_error_s[1], r_ac_ready_s[1], r_run,
                       (w_sd_busy || w_save_busy) ? r_fast[22] : r_blink};
    end : LEDS

    //-----------------------------------------------------------------------------------
    // Monitor: what xsdb can read while the console runs
    //-----------------------------------------------------------------------------------
    logic [15:0]          r_frames;             // VGA frames since power-on or BTNC
    logic [1:0]           r_sel_s [2];
    always_ff @(posedge i_clk) begin : MONITOR
        r_sel_s[0] <= i_mon_sel;                // Asynchronous (a false path in the XDC)
        r_sel_s[1] <= r_sel_s[0];
        if (!i_rst_n)     r_frames <= '0;
        else if (o_frame) r_frames <= r_frames + 16'd1;
        case (r_sel_s[1])
            2'd0: o_mon <= {w_pc[1], w_pc[0]};
            2'd1: o_mon <= {2'd0, w_save_pend, w_save_code, w_save_err, w_save_busy, w_save_nblk, w_save_count, w_sd_busy, w_sd_wrong, w_sd_none, w_sd_err, 1'b0, w_sd_code, r_frames, 6'd0, o_sd_loaded, w_aden, o_halted,
                            w_wr_err, w_sd_fault, w_cache_err, w_ram_err, o_no_rom,
                            r_ac_ready_s[1], r_run};
            2'd2: o_mon <= w_dbg[127:64];
            2'd3: o_mon <= w_dbg[63:0];
        endcase
    end : MONITOR

endmodule : s32x_zed_core
`default_nettype wire
