//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_top.sv
//  Module:      ps1_qk7_top
//  Description:
//      The PS1 (iadtm_ip/units/consoles/ps1: CPU, GPU, SPU and the rest) on the QMTECH
//      XC7K325T board, moved here from the ZedBoard 2026-12-27. Its memories are in the
//      board's DDR3, through the memory port (qk7_ddr3_hp):
//        * ps1 #(EXT_MEM = 1) hands main RAM, BIOS and sound RAM to ps1_ddr, an AXI3 master
//          on port 0. Map: main RAM 0100_0000h, BIOS 0120_0000h, sound RAM 0140_0000h. The
//          BIOS comes from the SD card when it holds a PS1 image (below), else it is what
//          "make load" wrote there. The PS1 leaves reset once ps1_ddr has cleared its cache
//          and the card is read.
//        * VRAM (FEAT-091): all 512 rows at 0180_0000h, through ps1_vram_ddr (a 256 KB cache
//          in block RAM, a write buffer, the scan-out's line buffer read ahead) on port 1.
//          After reset it zeroes the 1 MB, with the PS1 held in reset meanwhile.
//      Clocks (ps1_qk7_clk): 33.854 MHz for the PS1 and both ports; 22.569 MHz, exactly 2/3
//      of it, for the sound's I2S; 25.156 MHz, and five times it, for the scan-out and DVI.
//      The SPU's sample rate is 33.854 MHz / 768 = 44.08 kHz, equal to the I2S frame rate.
//      Modules on the board (README, "Console wiring"):
//        J11  Sipeed PMOD DVI: the GPU's 640 x 480 scan-out, 8 bits a colour
//        J12  iCESugar PMOD-USBHOST: controllers as digital pads (ps1_digital_pad): one is
//             player 1, a second one player 2. B is Cross, A Circle, Y Square, X Triangle
//             (the same places), L and R are L1 and R1.
//        J13  Digilent PmodSD: a disc alone (the image sw/tools/ps1_cd_image.py makes, raw
//             from block 0) or a PS1 image (make sd_card: block 0 the shared table tagged
//             "PS1", the BIOS, the memory card's file, the disc after them)
//        JP5  an I2S DAC module that makes its own master clock (as a PCM5102A)
//      Sound: each SPU sample is held in a register and a toggle crosses to the I2S clock,
//      which then takes the held sample; it stays stable for 768 PS1 clocks. adau1761_out
//      sends it; its codec setup goes nowhere and is told it was taken.
//      The SD card (ps1_qk7_card): after each reset zedboard_sd_loader reads the card and
//      zedboard_ddr_writer writes its files into the DDR3 over port 0's write channels, with
//      the PS1 in reset; ps1_ddr has the port back when that is over. Meanwhile
//      tg16_sd_disc is held between commands and the pins are the loader's. With a PS1 image
//      the disc starts at the loader's o_next_blk; without one nothing is written and the
//      disc starts at block 0. SPI at 5.64 MHz: a sector takes about 4 ms, within the
//      6.67 ms of double speed, a 512 KB BIOS about 0.8 s and a memory card 0.2 s.
//      The memory card (FEAT-040): ps1_memory_card, in block RAM, in port 1 beside the pad;
//      port 2 has none. Its file at 0200_0000h in the image goes there, not into the DDR3,
//      and what a game writes goes back to the file 0.25 s after its last write, or before
//      SW2 reads the SD card again. With no such file, or once the SD card has refused a
//      write three times, the PS1 finds no memory card.
//      SW2: reset (the DDR3 keeps its contents).
//      SW3 held: player 1's Up and Down set the volume (zedboard_volume, 3 dB a step), Left
//      and Right the scanlines (zedboard_scanlines, none after configuration); the pad's
//      directions rest meanwhile.
//      LEDs: D2 lit: the PS1 is out of reset. D3 lit while the card is in use, blinking fast on
//      an error (the DDR3, the card, a late SPU frame or scan-out line). D7 blinks about once
//      a second (the vertical syncs). Over JTAG: the performance counters (FEAT-087,
//      make perf_read), and as pick FFh the board's status, w_status.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_qk7_top
#(
    parameter int        CODEC_WAIT = 270000,   // I2S clocks before adau1761_out's setup
    parameter int        SD_HALF_SLOW = 68,     // SD clock: 33.854 MHz / 136 = 249 kHz in
    parameter int        SD_HALF_FAST = 3,      // setup, then / 6 = 5.64 MHz
    parameter int        SAVE_QUIET = 23,       // log2 clocks without a write before a save
    parameter bit        EXT_VRAM = 1'b1,       // 1: VRAM in the DDR3 on port 1 (512 rows)
    parameter int        VRAM_CACHE_ROWS = 128, // ps1_vram_ddr's cache: 128 rows, 256 KB
    parameter int        ICACHE_KB = 32,        // the CPU's caches, bigger than the PS1's
    parameter int        DCACHE_KB = 32,        // (block RAM the VRAM cache no longer needs)
    parameter int        POSTED_STORES = 1,     // the CPU goes on while a store is on the bus
    parameter bit        LOAD_SLOT     = 1'b1   // the CPU goes on while a load is on the bus (rev 1.30)
)
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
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

    localparam int BLINK = 30;                  // vsyncs a blink half-period

    //-----------------------------------------------------------------------------------
    // Clocks and resets
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_rst_n, w_clk_aud, w_rst_aud_n, w_clk_vga, w_clk_5x, w_locked;
    wire                  w_clk_200, w_rst25_n;

    qk7_clk_rst u_clk_rst                       // For the DDR3 controller
    (   .i_clk_50 ( i_clk_50 ), .o_clk_25 ( ), .o_clk_200 ( w_clk_200 ), .o_clk_app ( ),
        .o_clk_125 ( ), .o_locked ( ), .o_rst_n ( w_rst25_n ));

    ps1_qk7_clk u_clk (
        .i_clk_50    ( i_clk_50    ), .i_rst_btn   ( !i_sw2_n    ),
        .o_clk       ( w_clk       ), .o_rst_n     ( w_rst_n     ),
        .o_clk_aud   ( w_clk_aud   ), .o_rst_aud_n ( w_rst_aud_n ),
        .o_clk_vga   ( w_clk_vga   ), .o_clk_5x    ( w_clk_5x    ), .o_locked ( w_locked ));

    (* ASYNC_REG = "TRUE" *) logic [1:0] r_sw3 = 2'b00;     // SW3 held: volume and scanlines
    always_ff @(posedge w_clk) r_sw3 <= {r_sw3[0], !i_sw3_n};
    wire                  w_sw3 = r_sw3[1];

    // ps1_ddr and the PS1 wait for o_fclk_resetn: the DDR3 has calibrated.
    // The PS1 then waits for ps1_ddr to clear its cache tags.
    wire                  w_fclk_resetn;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_fclk_sync;
    always_ff @(posedge w_clk) r_fclk_sync <= {r_fclk_sync[0], w_fclk_resetn};
    wire                  w_sys_rst_n = w_rst_n && r_fclk_sync[1];
    wire                  w_ddr_busy, w_ddr_err;
    wire  [7:0]           w_ddr_dbg;
    logic                 r_ddr_ready;
    wire                  w_vram_busy, w_vram_err;
    always_ff @(posedge w_clk) r_ddr_ready <= w_sys_rst_n && (r_ddr_ready || !(w_ddr_busy || w_vram_busy));
    wire                  w_boot;               // The SD card has been read (FEAT-084)
    wire                  w_ps1_rst_n = w_sys_rst_n && r_ddr_ready && w_boot;

    //-----------------------------------------------------------------------------------
    // USB controllers as digital pads in the controller ports
    //-----------------------------------------------------------------------------------
    wire  [11:0]          w_p1, w_p2;           // Start Select R L X Y A B Right Left Down Up
    wire  [1:0]           w_usb_present;
    wire                  w_two;
    wire  [1:0]           w_ctl_cmd, w_ctl_dat, w_ctl_att_n, w_ctl_clk, w_ctl_ack_n;
    wire                  w_pad1_dat, w_pad1_ack_n, w_mc1_dat, w_mc1_ack_n;     // Port 1 has two
    assign w_ctl_dat[0]   = w_pad1_dat && w_mc1_dat;
    assign w_ctl_ack_n[0] = w_pad1_ack_n && w_mc1_ack_n;

    zedboard_usb_pad #( .CLK_IN_MHZ ( 50 ) ) u_usb_pad (
        .i_clk_100      ( i_clk_50          ),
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

    // {Square, Cross, Circle, Triangle, R1, L1, R2, L2, Left, Down, Right, Up, Start, R3, L3, Select}
    function automatic logic [15:0] pad_order(input logic [11:0] b);
        return {b[6], b[4], b[5], b[7], b[9], b[8], 2'b00, b[2], b[1], b[3], b[0], b[11], 2'b00, b[10]};
    endfunction

    ps1_digital_pad u_pad1 (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_present      ( |w_usb_present    ), .i_buttons      ( pad_order({w_p1[11:4], w_sw3 ? 4'd0 : w_p1[3:0]}) ),
        .i_att_n        ( w_ctl_att_n[0]    ), .i_sck          ( w_ctl_clk[0]      ),
        .i_cmd          ( w_ctl_cmd[0]      ), .o_dat          ( w_pad1_dat        ),
        .o_ack_n        ( w_pad1_ack_n      ));

    ps1_digital_pad u_pad2 (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_present      ( w_two             ), .i_buttons      ( pad_order(w_p2)   ),
        .i_att_n        ( w_ctl_att_n[1]    ), .i_sck          ( w_ctl_clk[1]      ),
        .i_cmd          ( w_ctl_cmd[1]      ), .o_dat          ( w_ctl_dat[1]      ),
        .o_ack_n        ( w_ctl_ack_n[1]    ));

    // The memory card in port 1; ps1_qk7_card keeps it on the SD card
    wire  [15:0]          w_mc_madr, w_mc_mdat, w_mc_mrdat;
    wire                  w_mc_mwr, w_mc_wr, w_sv_valid, w_sv_pend, w_sv_busy, w_sv_err;
    wire  [9:0]           w_mc_wr_sector;
    wire  [7:0]           w_sv_count;
    ps1_memory_card u_memory_card (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_present      ( w_sv_valid        ),
        .i_att_n        ( w_ctl_att_n[0]    ), .i_sck          ( w_ctl_clk[0]      ),
        .i_cmd          ( w_ctl_cmd[0]      ), .o_dat          ( w_mc1_dat         ),
        .o_ack_n        ( w_mc1_ack_n       ),
        .i_b_adr        ( w_mc_madr         ), .i_b_we         ( w_mc_mwr          ),
        .i_b_wdat       ( w_mc_mdat         ), .o_b_rdat       ( w_mc_mrdat        ),
        .o_wr           ( w_mc_wr           ), .o_wr_sector    ( w_mc_wr_sector    ));

    //-----------------------------------------------------------------------------------
    // The PS1
    //-----------------------------------------------------------------------------------
    wire  [7:0]           w_r, w_g, w_b;
    wire  [15:0]          w_aud_l, w_aud_r;
    wire                  w_aud_valid, w_spu_late;
    wire                  w_mem_sel, w_mem_bios, w_mem_we, w_mem_re, w_mem_ack;
    wire  [20:0]          w_mem_adr;
    wire  [31:0]          w_mem_wdat, w_mem_rdat, w_mem_rdat_hi;
    wire  [3:0]           w_mem_byte_en;
    wire                  w_sram_we, w_sram_re, w_sram_rdy;
    wire  [17:0]          w_sram_addr;
    wire  [15:0]          w_sram_wdat, w_sram_rdat;
    wire                  w_img_present, w_img_req, w_img_hdr, w_img_valid;
    wire  [19:0]          w_img_lba;
    wire  [7:0]           w_img_data;
    wire                  w_sd_busy, w_sd_err, w_sd_v2, w_sd_hc;
    wire  [2:0]           w_sd_err_code;

    wire  [7:0]           w_perf;               // the counters' view of the PS1 (FEAT-087)
    // VRAM outside the PS1 (EXT_VRAM)
    wire                  w_vram_we, w_vram_w4, w_vram_re, w_vram_wait, w_scan_stb;
    wire  [1:0]           w_vram_pf;
    wire  [18:0]          w_vram_waddr, w_vram_raddr, w_scan_vaddr;
    wire  [15:0]          w_vram_wdat, w_vram_rdat, w_scan_vdat, w_scan_vdat2;
    wire  [8:0]           w_scan_y;
    wire  [9:0]           w_scan_x;
    wire  [10:0]          w_scan_n;

    wire                  w_vga_hs, w_vga_vs, w_vga_de;
    ps1 #(
        .EXT_MEM        ( 1'b1              ),
        .VRAM_ROWS      ( EXT_VRAM ? 512 : 256 ),
        .EXT_VRAM       ( EXT_VRAM          ),
        .ICACHE_KB      ( ICACHE_KB         ),
        .DCACHE_KB      ( DCACHE_KB         ),
        .POSTED_STORES  ( POSTED_STORES     ),
        .LOAD_SLOT      ( LOAD_SLOT         )
    ) u_ps1 (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_vga_clk      ( w_clk_vga         ),
        .o_vga_hsync    ( w_vga_hs          ), .o_vga_vsync    ( w_vga_vs          ),
        .o_vga_r        ( w_r               ), .o_vga_g        ( w_g               ),
        .o_vga_b        ( w_b               ), .o_vga_de       ( w_vga_de          ),
        .o_aud_l        ( w_aud_l           ), .o_aud_r        ( w_aud_r           ),
        .o_aud_valid    ( w_aud_valid       ), .o_spu_late     ( w_spu_late        ),
        .o_mem_sel      ( w_mem_sel         ), .o_mem_bios     ( w_mem_bios        ),
        .o_mem_adr      ( w_mem_adr         ), .o_mem_wdat     ( w_mem_wdat        ),
        .o_mem_byte_en  ( w_mem_byte_en     ), .o_mem_we       ( w_mem_we          ),
        .o_mem_re       ( w_mem_re          ), .i_mem_rdat     ( w_mem_rdat        ),
        .i_mem_rdat_hi  ( w_mem_rdat_hi     ), .i_mem_ack      ( w_mem_ack         ),
        .o_sram_we      ( w_sram_we         ), .o_sram_re      ( w_sram_re         ),
        .o_sram_addr    ( w_sram_addr       ), .o_sram_wdat    ( w_sram_wdat       ),
        .i_sram_rdat    ( w_sram_rdat       ), .i_sram_rdy     ( w_sram_rdy        ),
        .o_vram_we      ( w_vram_we         ), .o_vram_waddr   ( w_vram_waddr      ),
        .o_vram_wdat    ( w_vram_wdat       ), .o_vram_re      ( w_vram_re         ),
        .o_vram_raddr   ( w_vram_raddr      ), .i_vram_rdat    ( w_vram_rdat       ),
        .i_vram_wait    ( w_vram_wait       ),
        .o_vram_w4      ( w_vram_w4         ), .o_vram_pf      ( w_vram_pf         ),
        .o_scan_vaddr   ( w_scan_vaddr      ), .i_scan_vdat    ( w_scan_vdat       ),
        .i_scan_vdat2   ( w_scan_vdat2      ), .o_scan_lreq_stb ( w_scan_stb       ),
        .o_scan_lreq_y  ( w_scan_y          ), .o_scan_lreq_x  ( w_scan_x          ),
        .o_scan_lreq_n  ( w_scan_n          ),
        .o_ctl1_cmd     ( w_ctl_cmd[0]      ), .i_ctl1_dat     ( w_ctl_dat[0]      ),
        .o_ctl1_att_n   ( w_ctl_att_n[0]    ), .o_ctl1_clk     ( w_ctl_clk[0]      ),
        .i_ctl1_ack_n   ( w_ctl_ack_n[0]    ),
        .o_ctl2_cmd     ( w_ctl_cmd[1]      ), .i_ctl2_dat     ( w_ctl_dat[1]      ),
        .o_ctl2_att_n   ( w_ctl_att_n[1]    ), .o_ctl2_clk     ( w_ctl_clk[1]      ),
        .i_ctl2_ack_n   ( w_ctl_ack_n[1]    ),
        .o_sio1_tx      (                   ), .i_sio1_rx      ( 1'b1              ),
        .i_img_present  ( w_img_present     ), .o_img_req      ( w_img_req         ),
        .o_img_hdr      ( w_img_hdr         ), .o_img_lba      ( w_img_lba         ),
        .i_img_valid    ( w_img_valid       ), .i_img_data     ( w_img_data        ),
        .o_perf         ( w_perf            ));

    //-----------------------------------------------------------------------------------
    // The SD card: the image at each reset (its files into the DDR3, FEAT-084), the memory
    // card's file (FEAT-040) and the disc
    //-----------------------------------------------------------------------------------
    wire                  w_ld_rst_n, w_ld_we, w_ld_own;
    wire                  w_ld_loaded, w_ld_none, w_ld_wrong, w_ld_err;
    wire  [2:0]           w_ld_code;
    wire  [31:0]          w_ld_wadr;
    wire  [7:0]           w_ld_wdat;
    wire                  w_wr_busy, w_wr_err;
    ps1_qk7_card #(
        .HALF_SLOW      ( SD_HALF_SLOW      ),
        .HALF_FAST      ( SD_HALF_FAST      ),
        .QUIET          ( SAVE_QUIET        )
    ) u_card (
        .i_clk          ( w_clk             ), .i_sys_rst_n    ( w_sys_rst_n       ),
        .i_ps1_rst_n    ( w_ps1_rst_n       ),
        .i_ddr_busy     ( w_ddr_busy        ), .i_wr_busy      ( w_wr_busy         ),
        .o_ld_rst_n     ( w_ld_rst_n        ), .o_boot         ( w_boot            ),
        .o_cs           ( o_sd_cs           ), .o_sclk         ( o_sd_sclk         ),
        .o_mosi         ( o_sd_mosi         ), .i_miso         ( i_sd_miso         ),
        .o_we           ( w_ld_we           ), .o_wadr         ( w_ld_wadr         ),
        .o_wdat         ( w_ld_wdat         ), .o_ld_own       ( w_ld_own          ),
        .o_ld_loaded    ( w_ld_loaded       ), .o_ld_none      ( w_ld_none         ),
        .o_ld_wrong     ( w_ld_wrong        ), .o_ld_err       ( w_ld_err          ),
        .o_ld_err_code  ( w_ld_code         ),
        .o_madr         ( w_mc_madr         ), .o_mwr          ( w_mc_mwr          ),
        .o_mdat         ( w_mc_mdat         ), .i_mrdat        ( w_mc_mrdat        ),
        .i_wr           ( w_mc_wr           ), .i_wr_sector    ( w_mc_wr_sector    ),
        .o_sv_valid     ( w_sv_valid        ), .o_sv_pend      ( w_sv_pend         ),
        .o_sv_busy      ( w_sv_busy         ), .o_sv_err       ( w_sv_err          ),
        .o_sv_count     ( w_sv_count        ),
        .o_disc_present ( w_img_present     ),
        .i_disc_req     ( w_img_req         ), .i_disc_hdr     ( w_img_hdr         ),
        .i_disc_lba     ( w_img_lba         ),
        .o_disc_valid   ( w_img_valid       ), .o_disc_data    ( w_img_data        ),
        .o_disc_busy    ( w_sd_busy         ), .o_disc_err     ( w_sd_err          ),
        .o_disc_err_code ( w_sd_err_code    ),
        .o_disc_v2      ( w_sd_v2           ), .o_disc_hc      ( w_sd_hc           ));

    // The scanlines, on the scan-out's clock (the module synchronises the buttons), then DVI
    wire  [23:0]          w_scan_rgb;
    wire                  w_dvi_hs, w_dvi_vs, w_dvi_de;
    zedboard_scanlines #(
        .CLK_HZ         ( 25_156_250        ),
        .W              ( 8                 ),
        .START          ( 4'd0              )
    ) u_scanlines (                             // SW3 and Right / Left, 16 levels
        .i_clk          ( w_clk_vga         ),
        .i_mode         ( 1'b1              ),
        .i_up           ( w_sw3 && w_p1[3]  ),
        .i_down         ( w_sw3 && w_p1[2]  ),
        .i_rgb          ( {w_r, w_g, w_b}   ),
        .i_hsync        ( w_vga_hs          ),
        .i_vsync        ( w_vga_vs          ),
        .i_de           ( w_vga_de          ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( w_dvi_hs          ),
        .o_vsync        ( w_dvi_vs          ),
        .o_de           ( w_dvi_de          ),
        .o_level        (                   ),
        .o_bar          (                   ));

    (* ASYNC_REG = "TRUE" *) logic [1:0] r_dvi_rst_n = 2'b00;
    always_ff @(posedge w_clk_vga) r_dvi_rst_n <= {r_dvi_rst_n[0], w_locked};
    qk7_dvi_out u_dvi (
        .i_clk ( w_clk_vga ), .i_clk_5x ( w_clk_5x ), .i_rst_n ( r_dvi_rst_n[1] ),
        .i_rgb ( w_scan_rgb ), .i_hsync ( w_dvi_hs ), .i_vsync ( w_dvi_vs ), .i_de ( w_dvi_de ),
        .o_tmds_clk_p, .o_tmds_clk_n, .o_tmds_d_p, .o_tmds_d_n);

    //-----------------------------------------------------------------------------------
    // Main RAM, BIOS and sound RAM in the DDR3
    //-----------------------------------------------------------------------------------
    wire  [31:0]          w_araddr, w_awaddr;
    wire  [5:0]           w_arid, w_rid, w_awid, w_wid, w_bid;
    wire  [3:0]           w_arlen, w_awlen;
    wire  [1:0]           w_arsize, w_arburst, w_rresp, w_awsize, w_awburst, w_bresp;
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire                  w_awvalid, w_awready, w_wlast, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [7:0]           w_wstrb;
    wire                  w_spu_axi;            // ps1_ddr is moving sound RAM
    wire                  w_mc_hit, w_mc_fill;  // its read cache: a hit, a line fill
    wire  [63:0]          w_gpio_in;
    wire  [63:0]          w_gpio_ps, w_gpio_pl; // GPIO over JTAG: its outputs, the counters'
    // ps1_ddr's write channels, before port 0's are shared with the SD card's files (FEAT-084)
    wire  [31:0]          d_awaddr;
    wire  [5:0]           d_awid, d_wid;
    wire  [3:0]           d_awlen;
    wire  [1:0]           d_awsize, d_awburst;
    wire                  d_awvalid, d_awready, d_wlast, d_wvalid, d_wready, d_bvalid, d_bready;
    wire  [63:0]          d_wdata;
    wire  [7:0]           d_wstrb;
    wire                  l_awready, l_wready, l_bvalid;

    ps1_ddr u_ddr (
        .i_clk         ( w_clk         ), .i_rst_n       ( w_sys_rst_n   ),
        .o_busy        ( w_ddr_busy    ), .o_err         ( w_ddr_err     ),
        .o_dbg         ( w_ddr_dbg     ), .o_spu_axi     ( w_spu_axi     ),
        .o_mc_hit      ( w_mc_hit      ), .o_mc_fill     ( w_mc_fill     ),
        .i_mem_sel     ( w_mem_sel     ), .i_mem_bios    ( w_mem_bios    ),
        .i_mem_adr     ( w_mem_adr     ), .i_mem_wdat    ( w_mem_wdat    ),
        .i_mem_byte_en ( w_mem_byte_en ), .i_mem_we      ( w_mem_we      ),
        .i_mem_re      ( w_mem_re      ), .o_mem_rdat    ( w_mem_rdat    ),
        .o_mem_rdat_hi ( w_mem_rdat_hi ), .o_mem_ack     ( w_mem_ack     ),
        .i_sram_we     ( w_sram_we     ), .i_sram_re     ( w_sram_re     ),
        .i_sram_addr   ( w_sram_addr   ), .i_sram_wdat   ( w_sram_wdat   ),
        .o_sram_rdat   ( w_sram_rdat   ), .o_sram_rdy    ( w_sram_rdy    ),
        .o_araddr ( w_araddr ), .o_arid ( w_arid ), .o_arlen ( w_arlen ), .o_arsize ( w_arsize ),
        .o_arburst ( w_arburst ), .o_arvalid ( w_arvalid ), .i_arready ( w_arready ),
        .i_rdata ( w_rdata ), .i_rid ( w_rid ), .i_rresp ( w_rresp ), .i_rlast ( w_rlast ),
        .i_rvalid ( w_rvalid ), .o_rready ( w_rready ),
        .o_awaddr ( d_awaddr ), .o_awid ( d_awid ), .o_awlen ( d_awlen ), .o_awsize ( d_awsize ),
        .o_awburst ( d_awburst ), .o_awvalid ( d_awvalid ), .i_awready ( d_awready ),
        .o_wdata ( d_wdata ), .o_wid ( d_wid ), .o_wstrb ( d_wstrb ), .o_wlast ( d_wlast ),
        .o_wvalid ( d_wvalid ), .i_wready ( d_wready ),
        .i_bid ( w_bid ), .i_bresp ( w_bresp ), .i_bvalid ( d_bvalid ), .o_bready ( d_bready ));

    //-----------------------------------------------------------------------------------
    // The SD card's files into the DDR (FEAT-084): zedboard_ddr_writer on port 0's write
    // channels while the PS1 is in reset (ps1_qk7_card says when)
    //-----------------------------------------------------------------------------------
    wire  [31:0]          l_awaddr;
    wire  [3:0]           l_awlen;
    wire  [63:0]          l_wdata;
    wire                  l_awvalid, l_wlast, l_wvalid, l_bready;

    zedboard_ddr_writer u_sd_wr (
        .i_clk ( w_clk ), .i_rst_n ( w_ld_rst_n ),
        .i_we ( w_ld_we ), .i_wadr ( w_ld_wadr ), .i_wdat ( w_ld_wdat ),
        .o_busy ( w_wr_busy ), .o_err ( w_wr_err ),
        .o_awaddr ( l_awaddr ), .o_awlen ( l_awlen ), .o_awvalid ( l_awvalid ), .i_awready ( l_awready ),
        .o_wdata ( l_wdata ), .o_wlast ( l_wlast ), .o_wvalid ( l_wvalid ), .i_wready ( l_wready ),
        .i_bresp ( w_bresp ), .i_bvalid ( l_bvalid ), .o_bready ( l_bready ));

    // Port 0's write channels: the writer's while a load runs, else ps1_ddr's, which after a
    // reset may still have a burst to finish (its read channels are always its own)
    wire                  w_wr_sel = w_ld_rst_n && !w_boot;
    assign w_awaddr  = w_wr_sel ? l_awaddr  : d_awaddr;
    assign w_awid    = w_wr_sel ? 6'd0      : d_awid;
    assign w_awlen   = w_wr_sel ? l_awlen   : d_awlen;
    assign w_awsize  = w_wr_sel ? 2'b11     : d_awsize;
    assign w_awburst = w_wr_sel ? 2'b01     : d_awburst;
    assign w_awvalid = w_wr_sel ? l_awvalid : d_awvalid;
    assign w_wdata   = w_wr_sel ? l_wdata   : d_wdata;
    assign w_wid     = w_wr_sel ? 6'd0      : d_wid;
    assign w_wstrb   = w_wr_sel ? 8'hFF     : d_wstrb;
    assign w_wlast   = w_wr_sel ? l_wlast   : d_wlast;
    assign w_wvalid  = w_wr_sel ? l_wvalid  : d_wvalid;
    assign w_bready  = w_wr_sel ? l_bready  : d_bready;
    assign l_awready = w_wr_sel && w_awready;
    assign l_wready  = w_wr_sel && w_wready;
    assign l_bvalid  = w_wr_sel && w_bvalid;
    assign d_awready = !w_wr_sel && w_awready;
    assign d_wready  = !w_wr_sel && w_wready;
    assign d_bvalid  = !w_wr_sel && w_bvalid;

    //-----------------------------------------------------------------------------------
    // VRAM in the DDR3 (FEAT-091): ps1_vram_ddr on port 1
    //-----------------------------------------------------------------------------------
    wire  [31:0]          v_araddr, v_awaddr;
    wire  [5:0]           v_arid, v_rid, v_awid, v_wid, v_bid;
    wire  [3:0]           v_arlen, v_awlen;
    wire  [1:0]           v_arsize, v_arburst, v_rresp, v_awsize, v_awburst, v_bresp;
    wire                  v_arvalid, v_arready, v_rlast, v_rvalid, v_rready;
    wire                  v_awvalid, v_awready, v_wlast, v_wvalid, v_wready, v_bvalid, v_bready;
    wire  [63:0]          v_rdata, v_wdata;
    wire  [7:0]           v_wstrb;
    wire                  w_vram_hit, w_vram_fill, w_vram_late, w_vram_late_tgl;

    generate
        if (EXT_VRAM) begin : g_vram
            // the scan-out side's reset, released on the VGA clock
            (* ASYNC_REG = "TRUE" *) logic [1:0] r_vrst = 2'b00;
            always_ff @(posedge w_clk_vga) r_vrst <= {r_vrst[0], w_sys_rst_n};

            ps1_vram_ddr #( .CACHE_ROWS ( VRAM_CACHE_ROWS ) ) u_vram (
                .i_clk       ( w_clk        ), .i_rst_n     ( w_sys_rst_n  ),
                .o_busy      ( w_vram_busy  ), .o_err       ( w_vram_err   ),
                .o_hit       ( w_vram_hit   ), .o_fill      ( w_vram_fill  ),
                .i_we        ( w_vram_we    ), .i_waddr     ( w_vram_waddr ),
                .i_w4        ( w_vram_w4    ), .i_pf        ( w_vram_pf    ),
                .i_wdat      ( w_vram_wdat  ), .i_re        ( w_vram_re    ),
                .i_raddr     ( w_vram_raddr ), .o_rdat      ( w_vram_rdat  ),
                .o_wait      ( w_vram_wait  ),
                .i_vclk      ( w_clk_vga    ), .i_vrst_n    ( r_vrst[1]    ),
                .i_lreq_stb  ( w_scan_stb   ), .i_lreq_y    ( w_scan_y     ),
                .i_lreq_x    ( w_scan_x     ), .i_lreq_n    ( w_scan_n     ),
                .i_vaddr     ( w_scan_vaddr ), .o_vdat      ( w_scan_vdat  ),
                .o_vdat2     ( w_scan_vdat2 ),
                .o_underrun  ( w_vram_late  ), .o_underruns (              ),
                .o_late_tgl  ( w_vram_late_tgl ),
                .o_araddr ( v_araddr ), .o_arid ( v_arid ), .o_arlen ( v_arlen ), .o_arsize ( v_arsize ),
                .o_arburst ( v_arburst ), .o_arvalid ( v_arvalid ), .i_arready ( v_arready ),
                .i_rdata ( v_rdata ), .i_rid ( v_rid ), .i_rresp ( v_rresp ), .i_rlast ( v_rlast ),
                .i_rvalid ( v_rvalid ), .o_rready ( v_rready ),
                .o_awaddr ( v_awaddr ), .o_awid ( v_awid ), .o_awlen ( v_awlen ), .o_awsize ( v_awsize ),
                .o_awburst ( v_awburst ), .o_awvalid ( v_awvalid ), .i_awready ( v_awready ),
                .o_wdata ( v_wdata ), .o_wid ( v_wid ), .o_wstrb ( v_wstrb ), .o_wlast ( v_wlast ),
                .o_wvalid ( v_wvalid ), .i_wready ( v_wready ),
                .i_bid ( v_bid ), .i_bresp ( v_bresp ), .i_bvalid ( v_bvalid ), .o_bready ( v_bready ));
        end else begin : g_no_vram
            assign {w_vram_busy, w_vram_err, w_vram_hit, w_vram_fill, w_vram_late, w_vram_late_tgl} = '0;
            assign {w_vram_rdat, w_vram_wait, w_scan_vdat, w_scan_vdat2} = '0;
            assign {v_araddr, v_arid, v_arlen, v_arsize, v_arburst, v_arvalid, v_rready} = '0;
            assign {v_awaddr, v_awid, v_awlen, v_awsize, v_awburst, v_awvalid} = '0;
            assign {v_wdata, v_wid, v_wstrb, v_wlast, v_wvalid, v_bready} = '0;
            wire w_vram_unused = &{1'b0, w_vram_we, w_vram_w4, w_vram_pf, w_vram_waddr, w_vram_wdat, w_vram_re,
                                   w_vram_raddr, w_scan_vaddr, w_scan_stb, w_scan_y, w_scan_x,
                                   w_scan_n, v_arready, v_rdata, v_rid, v_rresp, v_rlast,
                                   v_rvalid, v_awready, v_wready, v_bid, v_bresp, v_bvalid};
        end
    endgenerate

    wire                  w_port_err;           // Asked for what it can't do (its own clock)
    qk7_ddr3_hp u_mem (
        .i_aclk        ( w_clk     ),
        .i_hp0_araddr  ( w_araddr  ), .i_hp0_arid    ( w_arid    ), .i_hp0_arlen   ( w_arlen   ),
        .i_hp0_arsize  ( w_arsize  ), .i_hp0_arburst ( w_arburst ), .i_hp0_arvalid ( w_arvalid ),
        .o_hp0_arready ( w_arready ), .o_hp0_rdata   ( w_rdata   ), .o_hp0_rid     ( w_rid     ),
        .o_hp0_rresp   ( w_rresp   ), .o_hp0_rlast   ( w_rlast   ), .o_hp0_rvalid  ( w_rvalid  ),
        .i_hp0_rready  ( w_rready  ),
        .i_hp0_awaddr  ( w_awaddr  ), .i_hp0_awid    ( w_awid    ), .i_hp0_awlen   ( w_awlen   ),
        .i_hp0_awsize  ( w_awsize  ), .i_hp0_awburst ( w_awburst ), .i_hp0_awvalid ( w_awvalid ),
        .o_hp0_awready ( w_awready ), .i_hp0_wdata   ( w_wdata   ), .i_hp0_wid     ( w_wid     ),
        .i_hp0_wstrb   ( w_wstrb   ), .i_hp0_wlast   ( w_wlast   ), .i_hp0_wvalid  ( w_wvalid  ),
        .o_hp0_wready  ( w_wready  ), .o_hp0_bid     ( w_bid     ), .o_hp0_bresp   ( w_bresp   ),
        .o_hp0_bvalid  ( w_bvalid  ), .i_hp0_bready  ( w_bready  ),
        .i_hp1_araddr  ( v_araddr  ), .i_hp1_arid    ( v_arid    ), .i_hp1_arlen   ( v_arlen   ),
        .i_hp1_arsize  ( v_arsize  ), .i_hp1_arburst ( v_arburst ), .i_hp1_arvalid ( v_arvalid ),
        .o_hp1_arready ( v_arready ), .o_hp1_rdata   ( v_rdata   ), .o_hp1_rid     ( v_rid     ),
        .o_hp1_rresp   ( v_rresp   ), .o_hp1_rlast   ( v_rlast   ), .o_hp1_rvalid  ( v_rvalid  ),
        .i_hp1_rready  ( v_rready  ),
        .i_hp1_awaddr  ( v_awaddr  ), .i_hp1_awid    ( v_awid    ), .i_hp1_awlen   ( v_awlen   ),
        .i_hp1_awsize  ( v_awsize  ), .i_hp1_awburst ( v_awburst ), .i_hp1_awvalid ( v_awvalid ),
        .o_hp1_awready ( v_awready ), .i_hp1_wdata   ( v_wdata   ), .i_hp1_wid     ( v_wid     ),
        .i_hp1_wstrb   ( v_wstrb   ), .i_hp1_wlast   ( v_wlast   ), .i_hp1_wvalid  ( v_wvalid  ),
        .o_hp1_wready  ( v_wready  ), .o_hp1_bid     ( v_bid     ), .o_hp1_bresp   ( v_bresp   ),
        .o_hp1_bvalid  ( v_bvalid  ), .i_hp1_bready  ( v_bready  ),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
        .o_fclk_resetn ( w_fclk_resetn ),
        .i_gpio        ( w_gpio_in ), .o_gpio        ( w_gpio_ps ),
        .i_clk_200     ( w_clk_200 ), .i_mig_rst_n   ( w_rst25_n ), .o_err ( w_port_err ),
        .ddr3_dq, .ddr3_dqs_p, .ddr3_dqs_n, .ddr3_addr, .ddr3_ba, .ddr3_ras_n, .ddr3_cas_n,
        .ddr3_we_n, .ddr3_reset_n, .ddr3_ck_p, .ddr3_ck_n, .ddr3_cke, .ddr3_dm, .ddr3_odt);

    //-----------------------------------------------------------------------------------
    // Performance counters (FEAT-087), read over JTAG: sw/ps1_perf.tcl
    //-----------------------------------------------------------------------------------
    ps1_perf u_perf (
        .i_clk        ( w_clk                           ), .i_rst_n      ( w_sys_rst_n ),
        .i_ctl        ( w_gpio_ps                       ), .o_dat        ( w_gpio_pl   ),
        .i_mem_req    ( w_mem_sel && (w_mem_re || w_mem_we) ),
        .i_mem_we     ( w_mem_we                        ), .i_mem_bios   ( w_mem_bios  ),
        .i_mem_ack    ( w_mem_ack                       ),
        .i_dma_own    ( w_perf[1]                       ), .i_dma_ch     ( w_perf[4:2] ),
        .i_cpu_fetch  ( w_perf[0]                       ), .i_cpu_access ( w_perf[5]   ),
        .i_mdec_busy  ( w_perf[6]                       ), .i_spu_axi    ( w_spu_axi   ),
        .i_axi_ar     ( w_arvalid && w_arready          ),
        .i_axi_aw     ( d_awvalid && d_awready          ),
        .i_mc_hit     ( w_mc_hit                        ), .i_mc_fill    ( w_mc_fill   ),
        .i_vram_hit   ( w_vram_hit                      ), .i_vram_fill  ( w_vram_fill ),
        .i_vram_wait  ( (w_vram_we || w_vram_re) && w_vram_wait ),
        .i_vram_late_tgl ( w_vram_late_tgl              ),
        .i_vram_ar    ( v_arvalid && v_arready          ),
        .i_vram_aw    ( v_awvalid && v_awready          ));

    //-----------------------------------------------------------------------------------
    // Audio: SPU samples to the codec clock
    //-----------------------------------------------------------------------------------
    logic [31:0]          r_aud_hold;           // PS1 clock: the last sample, {left, right}
    logic                 r_aud_tgl;            // PS1 clock: toggles with each sample
    always_ff @(posedge w_clk) begin
        if (!w_ps1_rst_n) begin
            r_aud_hold <= '0;
            r_aud_tgl  <= 1'b0;
        end else if (w_aud_valid) begin
            r_aud_hold <= {w_aud_l, w_aud_r};
            r_aud_tgl  <= !r_aud_tgl;
        end
    end

    (* ASYNC_REG = "TRUE" *) logic [1:0] r_tgl_sync;
    logic                 r_tgl_q;
    logic signed [15:0]   r_left, r_right;      // codec clock
    always_ff @(posedge w_clk_aud) begin
        r_tgl_sync <= {r_tgl_sync[0], r_aud_tgl};
        r_tgl_q    <= r_tgl_sync[1];
        if (!w_rst_aud_n) begin
            r_left  <= '0;
            r_right <= '0;
        end else if (r_tgl_sync[1] != r_tgl_q) begin
            r_left  <= r_aud_hold[31:16];
            r_right <= r_aud_hold[15:0];
        end
    end

    wire                  w_scl_oen;

    // The volume (zedboard_volume): SW3 and Up / Down, 3 dB a step
    wire  signed [15:0]   w_vol_l, w_vol_r;
    zedboard_volume #(
        .CLK_HZ         ( 22_569_000        )
    ) u_volume (
        .i_clk          ( w_clk_aud         ),
        .i_mode         ( w_sw3             ),
        .i_up           ( w_p1[0]           ),
        .i_down         ( w_p1[1]           ),
        .i_left         ( r_left            ),
        .i_right        ( r_right           ),
        .o_left         ( w_vol_l           ),
        .o_right        ( w_vol_r           ),
        .o_level        (                   ),
        .o_bar          (                   ));

    adau1761_out #(
        .WAIT_CLKS      ( CODEC_WAIT        ),
        .SCL_DIV        ( 136               )   // 83 kHz SCL at 22.57 MHz
    ) u_codec (
        .i_clk          ( w_clk_aud         ), .i_rst_n        ( w_rst_aud_n       ),
        .i_left         ( w_vol_l           ), .i_right        ( w_vol_r           ),
        .o_bclk         ( o_i2s_bck         ), .o_lrclk        ( o_i2s_lck         ),
        .o_sdata        ( o_i2s_din         ),
        .o_scl_oen      ( w_scl_oen         ), .i_scl          ( w_scl_oen         ),
        .o_sda_oen      (                   ), .i_sda          ( 1'b0              ),
        .o_ready        (                   ), .o_error        (                   ));
    assign o_i2s_sck = 1'b0;                    // The DAC module makes its master clock

    //-----------------------------------------------------------------------------------
    // LEDs, and the status over JTAG
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_vs_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_vs_sync;     // VSYNC (scan-out clock) on the PS1's
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_late_sync;   // A late scan-out line, sticky
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_port_err_s;  // From the controller's clock
    logic [22:0]          r_fast = '0;          // Error blink, 0.12 s a half
    logic [2:0]           r_led  = '0;          // {D7, D3, D2}
    wire                  w_mem_bad  = w_ddr_err || w_vram_err || w_wr_err || r_port_err_s[1];
    wire                  w_late_bad = w_spu_late || r_late_sync[1];
    always_ff @(posedge w_clk) begin
        r_vs_sync    <= {r_vs_sync[0], w_dvi_vs};
        r_vs_q       <= r_vs_sync[1];
        r_late_sync  <= {r_late_sync[0], w_vram_late};
        r_port_err_s <= {r_port_err_s[0], w_port_err};
        r_fast       <= r_fast + 23'd1;
        if (!w_rst_n) begin
            r_blink_cnt <= '0;
            r_blink     <= 1'b0;
        end else if (r_vs_q && !r_vs_sync[1]) begin
            if (r_blink_cnt == 6'(BLINK - 1)) begin
                r_blink_cnt <= '0;
                r_blink     <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        r_led <= {r_blink, (w_mem_bad || w_late_bad || w_sd_err || w_ld_err || w_sv_err)
                      ? r_fast[21] : (w_sd_busy || w_ld_own || w_sv_pend),
                  w_ps1_rst_n};
    end
    assign {o_led_d7_n, o_led_d3_n, o_led_d2_n} = ~r_led;

    // Pick FFh of the counters' GPIO: what the ZedBoard's LEDs showed
    wire  [55:0]          w_status = {w_sv_valid, w_sv_pend, w_sv_busy, w_sv_err, w_sv_count[3:0], w_ddr_dbg,
                                      w_ld_loaded, w_ld_none, w_ld_wrong, w_ld_err, w_ld_code, w_wr_err,
                                      w_img_present, w_sd_busy, w_sd_err, w_sd_err_code, w_sd_v2, w_sd_hc,
                                      6'd0, w_usb_present, 4'd0, r_port_err_s[1], w_vram_err, w_ddr_err, w_locked,
                                      4'd0, r_late_sync[1], w_spu_late, w_ps1_rst_n, w_boot};
    assign w_gpio_in = (w_gpio_ps[7:0] == 8'hFF) ? {8'hFF, w_status} : w_gpio_pl;

endmodule : ps1_qk7_top
`default_nettype wire
