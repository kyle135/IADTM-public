//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_zedboard_top.sv
//  Module:      ps1_zedboard_top
//  Description:
//      The PS1 (iadtm_ip/units/consoles/ps1: CPU, GPU, SPU and the rest) on the ZedBoard,
//      with its main RAM, BIOS and sound RAM in the Zynq PS's DDR:
//        * ps1 #(EXT_MEM = 1) hands those memories to ps1_ddr, an AXI3 master on the
//          PS's S_AXI_HP0 port (zedboard_ps7_hp0). DDR map: main RAM 0100_0000h, BIOS
//          0120_0000h, sound RAM 0140_0000h. The BIOS comes from the SD card when it
//          holds a PS1 image (below), else it is what tcl/ps7_program.tcl wrote there
//          before the bitstream was loaded (make program: the demo, sw/ps1_zed_demo.S).
//          The PS1 leaves reset once ps1_ddr has cleared its cache and the card is read.
//        * VRAM (FEAT-091): with EXT_VRAM = 1 (the default) all 512 rows of it are in the
//          PS DDR at 0180_0000h, through ps1_vram_ddr (a 256 KB cache in block RAM, a
//          write buffer, the scan-out's line buffer read ahead) on S_AXI_HP1
//          (ps1_zedboard_ps7: HP0 and HP1). After reset it zeroes the 1 MB (about 4 ms
//          on the board), with the PS1 held in reset meanwhile. With EXT_VRAM = 0, VRAM
//          is block RAM cut to 256 rows, as before.
//        * Clocks (ps1_zedboard_clk): 33.854 MHz for the PS1 and HP0; 22.569 MHz,
//          exactly 2/3 of it, for the codec's MCLK; 25.155 MHz for the VGA scan-out.
//          The SPU's sample rate is 33.854 MHz / 768 = 44.08 kHz, equal to the codec's
//          frame rate.
//        * Audio: each SPU sample is held in a register and a toggle crosses to the
//          codec clock (two flip-flops), which then takes the held sample; it stays
//          stable for 768 PS1 clocks, so the crossing never sees it change.
//          adau1761_out sets up the ADAU1761 over I2C (SCL and SDA synchronised here
//          first) and plays the samples over I2S.
//        * Video: the GPU's 640 x 480 scan-out on the 12-bit VGA port (4 bits a colour).
//      BTNC resets the PS1 and the codec (the DDR keeps its contents, so the demo starts
//      again). LEDs: LD0 blinks about once a second (vsync count), LD1 the PS1 is out of
//      reset, LD2 the codec is set up, LD3 the codec never answered, LD4 an AXI error or
//      timeout in ps1_ddr (or in writing the SD card's files), LD5 an SPU frame overran, LD6 the audio is not silent,
//      LD7 MMCM locked; with EXT_VRAM, LD4 is also an AXI error or timeout in
//      ps1_vram_ddr and LD5 also a scan-out line that came late. With SW0 up (SW1 down) the LEDs show ps1_ddr's debug byte instead: LD7-LD6
//      the first DDR error's cause (1 timeout, 2 read response, 3 write response),
//      LD5-LD3 ps1_ddr's state then (2 address read, 3 read data, 4 write, 5 write
//      response), LD2-LD1 the access (0 CPU, 1 SPU cache fill, 2 SPU write), LD0 a DDR
//      transaction has completed.
//      ps1_ddr and the PS1 stay in reset until the PS releases FCLK_RESET0_N
//      (ps7_post_config, after the level shifters are on).
//      Volume (zedboard_volume): with SW5 up, BTNU / BTND step it 3 dB up and down
//      (16 levels, mute to 0 dB, -12 dB after configuration), and the LEDs show the
//      level as a bar (over everything else).
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing, the dark lines swapping every frame (ALTERNATE,
//      since 2026-12-21); BTNU / BTND step the amount (16 levels, none to
//      black), and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      USB controllers (zedboard_usb_pad, the PMOD-USBHOST in JC) are digital pads in the
//      PS1's controller ports (ps1_digital_pad): one is player 1, a second one player 2.
//      B is Cross, A Circle, Y Square, X Triangle (the same places), L and R are L1 and R1.
//      The SD card, a Digilent PmodSD in JA (FEAT-084), holds either a disc alone (the
//      image sw/tools/ps1_cd_image.py makes, raw from block 0) or a PS1 image (make
//      sd_card: block 0 the shared table tagged "PS1", the BIOS for 0120_0000h, the disc
//      after it, sw/zedboard_sd_image.py --after). After each reset, once the PS has
//      released the PL, zedboard_sd_loader reads the card and zedboard_ddr_writer writes
//      its files into the DDR over HP0's write channels, with the PS1 in reset; ps1_ddr
//      has HP0 back when that is over. Meanwhile tg16_sd_disc is held where it is between
//      commands (never inside a block) and the pins are the loader's. With a PS1 image the
//      disc starts at the loader's o_next_blk; without one (a disc alone, another console's
//      card, no card) nothing is written, the BIOS is xsdb's and the disc starts at block 0.
//      tg16_sd_disc (the TurboDuo's reader, its sector layout is the same) serves the
//      disc. SPI at 5.64 MHz: a sector takes about 4 ms, within the 6.67 ms of double
//      speed, and a 512 KB BIOS about 0.8 s. With SW1 up the LEDs show the disc reader:
//      LD7 set up, LD6 reading, LD5 an error, LD4-LD2 its code (1 CMD0, 2 CMD8, 3 ACMD41,
//      4 CMD58 or CMD16, 5 CMD17, 6 data token), LD1 version 2, LD0 high capacity. With SW0
//      and SW1 up, the loader: LD7 a PS1 image was loaded, LD6 no PS1 image, LD5 another
//      console's image, LD4 the card failed, LD3-LD1 its code (1 CMD0 (no card), 2 CMD8,
//      3 ACMD41, 4 CMD58/CMD16, 5 CMD17/CMD18, 6 data token), LD0 a DDR write error.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_zedboard_top
#(
    parameter int        CODEC_WAIT = 270000,   // MCLKs before the codec setup (12 ms)
    parameter int        SD_HALF_SLOW = 68,     // SD clock: 33.854 MHz / 136 = 249 kHz in
    parameter int        SD_HALF_FAST = 3,      // setup, then / 6 = 5.64 MHz
    parameter bit        EXT_VRAM = 1'b1,       // 1: VRAM in the PS DDR on HP1 (512 rows)
    parameter int        VRAM_CACHE_ROWS = 128, // ps1_vram_ddr's cache: 128 rows, 256 KB
    parameter int        ICACHE_KB = 32,        // the CPU's caches, bigger than the PS1's
    parameter int        DCACHE_KB = 32,        // (block RAM the VRAM cache no longer needs)
    parameter int        POSTED_STORES = 1      // the CPU goes on while a store is on the bus
)
(   //------------------------------------------//---------------------------------------
    // Clock and board I/O                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    input  wire           i_sw0,                // SW0 up: the LEDs show ps1_ddr's debug byte
    input  wire           i_sw1,                // SW1 up: the disc reader's state (with SW0: the loader's)
    input  wire           i_sw5,                // SW5 up: BTNU / BTND are the volume
    input  wire           i_sw6,                // SW6 up: the scanlines
    input  wire           i_btn_u,              // BTNU: louder (with SW5), or darker lines (SW6)
    input  wire           i_btn_d,              // BTND: quieter (with SW5), or lighter lines (SW6)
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
    // Digilent PmodSD in JA (SPI mode)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,              // JA1
    output wire           o_sd_mosi,            // JA2
    input  wire           i_sd_miso,            // JA3
    output wire           o_sd_sclk             // JA4
);

    localparam int BLINK = 30;                  // vsyncs a blink half-period

    //-----------------------------------------------------------------------------------
    // Clocks and resets
    //-----------------------------------------------------------------------------------
    wire                  w_clk, w_rst_n, w_clk_aud, w_rst_aud_n, w_clk_vga, w_locked;

    ps1_zedboard_clk u_clk (
        .i_clk_100   ( i_clk_100   ), .i_rst_btn   ( i_btn_c     ),
        .o_clk       ( w_clk       ), .o_rst_n     ( w_rst_n     ),
        .o_clk_aud   ( w_clk_aud   ), .o_rst_aud_n ( w_rst_aud_n ),
        .o_clk_vga   ( w_clk_vga   ), .o_locked    ( w_locked    ));

    // ps1_ddr and the PS1 wait for the PS's FCLK_RESET0_N, which ps7_post_config releases
    // after turning the PS-PL level shifters on: before that HP0 cannot see a request.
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
    logic                 r_boot = 1'b0;        // The SD card has been read (FEAT-084)
    wire                  w_ps1_rst_n = w_sys_rst_n && r_ddr_ready && r_boot;

    //-----------------------------------------------------------------------------------
    // USB controllers as digital pads in the controller ports
    //-----------------------------------------------------------------------------------
    wire  [11:0]          w_p1, w_p2;           // Start Select R L X Y A B Right Left Down Up
    wire  [1:0]           w_usb_present;
    wire                  w_two;
    wire  [1:0]           w_ctl_cmd, w_ctl_dat, w_ctl_att_n, w_ctl_clk, w_ctl_ack_n;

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

    // {Square, Cross, Circle, Triangle, R1, L1, R2, L2, Left, Down, Right, Up, Start, R3, L3, Select}
    function automatic logic [15:0] pad_order(input logic [11:0] b);
        return {b[6], b[4], b[5], b[7], b[9], b[8], 2'b00, b[2], b[1], b[3], b[0], b[11], 2'b00, b[10]};
    endfunction

    ps1_digital_pad u_pad1 (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_present      ( |w_usb_present    ), .i_buttons      ( pad_order(w_p1)   ),
        .i_att_n        ( w_ctl_att_n[0]    ), .i_sck          ( w_ctl_clk[0]      ),
        .i_cmd          ( w_ctl_cmd[0]      ), .o_dat          ( w_ctl_dat[0]      ),
        .o_ack_n        ( w_ctl_ack_n[0]    ));

    ps1_digital_pad u_pad2 (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .i_present      ( w_two             ), .i_buttons      ( pad_order(w_p2)   ),
        .i_att_n        ( w_ctl_att_n[1]    ), .i_sck          ( w_ctl_clk[1]      ),
        .i_cmd          ( w_ctl_cmd[1]      ), .o_dat          ( w_ctl_dat[1]      ),
        .o_ack_n        ( w_ctl_ack_n[1]    ));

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
        .POSTED_STORES  ( POSTED_STORES     )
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
    // The disc: an SD card (tg16_sd_disc serves the drive's image port)
    //-----------------------------------------------------------------------------------
    wire                  w_disc_cs, w_disc_sclk, w_disc_mosi, w_disc_parked;
    logic [31:0]          r_disc_base = '0;     // The disc's first block on the card

    tg16_sd_disc #(
        .HALF_SLOW      ( SD_HALF_SLOW      ),
        .HALF_FAST      ( SD_HALF_FAST      ),
        .HALF_ALT       ( 2 * SD_HALF_FAST  )
    ) u_sd (
        .i_clk          ( w_clk             ), .i_rst_n        ( w_ps1_rst_n       ),
        .o_cs           ( w_disc_cs         ), .o_sclk         ( w_disc_sclk       ),
        .o_mosi         ( w_disc_mosi       ), .i_miso         ( i_sd_miso         ),
        .i_slow         ( 1'b0              ),
        .i_base         ( r_disc_base       ), .i_hold         ( !r_boot           ),
        .o_parked       ( w_disc_parked     ),
        .o_present      ( w_img_present     ),
        .i_req          ( w_img_req         ), .i_hdr          ( w_img_hdr         ),
        .i_lba          ( w_img_lba         ),
        .o_valid        ( w_img_valid       ), .o_data         ( w_img_data        ),
        .o_busy         ( w_sd_busy         ), .o_err          ( w_sd_err          ),
        .o_err_code     ( w_sd_err_code     ),
        .o_v2           ( w_sd_v2           ), .o_hc           ( w_sd_hc           ));

    // The scanlines, on the VGA clock (the module synchronises the switch and the buttons)
    wire  [23:0]          w_scan_rgb;
    wire  [7:0]           w_scan_bar;
    zedboard_scanlines #(
        .CLK_HZ         ( 25_155_000        ),
        .W              ( 8                 ),
        .ALTERNATE      ( 1'b1              )   // The dark lines swap every frame
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk_vga         ),
        .i_mode         ( i_sw6             ),
        .i_up           ( i_btn_u && !i_sw5 ),
        .i_down         ( i_btn_d && !i_sw5 ),
        .i_rgb          ( {w_r, w_g, w_b}   ),
        .i_hsync        ( w_vga_hs          ),
        .i_vsync        ( w_vga_vs          ),
        .i_de           ( w_vga_de          ),
        .o_rgb          ( w_scan_rgb        ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));
    assign o_vga_r = w_scan_rgb[23:20];
    assign o_vga_g = w_scan_rgb[15:12];
    assign o_vga_b = w_scan_rgb[7:4];

    //-----------------------------------------------------------------------------------
    // Main RAM, BIOS and sound RAM in the PS DDR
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
    wire  [63:0]          w_gpio_ps, w_gpio_pl; // EMIO GPIO: the PS's outputs, the counters'
    // ps1_ddr's write channels, before HP0's are shared with the SD card's files (FEAT-084)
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
    // The SD card's files into the DDR (FEAT-084): zedboard_sd_loader, then
    // zedboard_ddr_writer on HP0's write channels while the PS1 is in reset
    //-----------------------------------------------------------------------------------
    // The loader starts once the disc reader has parked (no block of its open), so the
    // pins and the card are the loader's until it has finished; then the PS1 may start,
    // with the disc after the loaded image or, with no PS1 image, from block 0.
    // The DDR port is not reset by BTNC, so nothing may cut a burst short: the loader
    // starts only once ps1_ddr has finished its last one, and a reset during a load waits
    // until the writer's has been answered.
    logic                 r_ld_rst_n = 1'b0;
    wire                  w_ld_cs, w_ld_sclk, w_ld_mosi, w_ld_we, w_ld_busy;
    wire                  w_ld_loaded, w_ld_none, w_ld_wrong, w_ld_err;
    wire  [2:0]           w_ld_code;
    wire  [31:0]          w_ld_wadr, w_ld_next;
    wire  [7:0]           w_ld_wdat;
    wire                  w_wr_busy, w_wr_err;
    wire  [31:0]          l_awaddr;
    wire  [3:0]           l_awlen;
    wire  [63:0]          l_wdata;
    wire                  l_awvalid, l_wlast, l_wvalid, l_bready;

    always_ff @(posedge w_clk) begin
        r_ld_rst_n <= r_ld_rst_n ? (w_sys_rst_n || w_wr_busy || w_ld_we)
                                 : (w_sys_rst_n && w_disc_parked && !w_ddr_busy);
        r_boot     <= w_sys_rst_n && (r_boot || (r_ld_rst_n && !w_ld_busy && !w_wr_busy));
        if (r_ld_rst_n && !w_ld_busy && !r_boot)
            r_disc_base <= w_ld_loaded ? w_ld_next : 32'd0;
    end

    wire                  w_ld_own = r_ld_rst_n && w_ld_busy;   // the loader has the pins
    assign o_sd_cs   = w_ld_own ? w_ld_cs   : w_disc_cs;
    assign o_sd_sclk = w_ld_own ? w_ld_sclk : w_disc_sclk;
    assign o_sd_mosi = w_ld_own ? w_ld_mosi : w_disc_mosi;

    zedboard_sd_loader #(
        .TAG            ( "PS1     "        ),
        .HALF_SLOW      ( SD_HALF_SLOW      ),
        .HALF_FAST      ( SD_HALF_FAST      ),
        .FILES          ( 4                 )   // the card has one, the BIOS
    ) u_sd_ld (
        .i_clk ( w_clk ), .i_rst_n ( r_ld_rst_n ),
        .o_cs ( w_ld_cs ), .o_sclk ( w_ld_sclk ), .o_mosi ( w_ld_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_ld_we ), .o_wadr ( w_ld_wadr ), .o_wdat ( w_ld_wdat ), .o_busy ( w_ld_busy ),
        .o_loaded ( w_ld_loaded ), .o_none ( w_ld_none ), .o_wrong ( w_ld_wrong ),
        .o_err ( w_ld_err ), .o_err_code ( w_ld_code ), .o_len0 ( ), .o_next_blk ( w_ld_next ));

    zedboard_ddr_writer u_sd_wr (
        .i_clk ( w_clk ), .i_rst_n ( r_ld_rst_n ),
        .i_we ( w_ld_we ), .i_wadr ( w_ld_wadr ), .i_wdat ( w_ld_wdat ),
        .o_busy ( w_wr_busy ), .o_err ( w_wr_err ),
        .o_awaddr ( l_awaddr ), .o_awlen ( l_awlen ), .o_awvalid ( l_awvalid ), .i_awready ( l_awready ),
        .o_wdata ( l_wdata ), .o_wlast ( l_wlast ), .o_wvalid ( l_wvalid ), .i_wready ( l_wready ),
        .i_bresp ( w_bresp ), .i_bvalid ( l_bvalid ), .o_bready ( l_bready ));

    // HP0's write channels: the writer's while a load runs, else ps1_ddr's, which after a
    // reset may still have a burst to finish (its read channels are always its own)
    wire                  w_wr_sel = r_ld_rst_n && !r_boot;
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
    // VRAM in the PS DDR (FEAT-091): ps1_vram_ddr on HP1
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

    ps1_zedboard_ps7 u_ps7 (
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
        .o_fclk_resetn ( w_fclk_resetn ),
        .i_gpio        ( w_gpio_pl ), .o_gpio        ( w_gpio_ps ));

    //-----------------------------------------------------------------------------------
    // Performance counters (FEAT-087), read by xsdb over EMIO GPIO: sw/ps1_perf.tcl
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

    wire                  w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;

    // SCL and SDA from the pins, two flip-flops on the codec clock before the I2C master
    // (its state machine takes them directly)
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_scl_sync = 2'b11, r_sda_sync = 2'b11;
    always_ff @(posedge w_clk_aud) begin
        r_scl_sync <= {r_scl_sync[0], io_ac_scl};
        r_sda_sync <= {r_sda_sync[0], io_ac_sda};
    end

    // The volume (zedboard_volume): SW5 up, BTNU / BTND, 3 dB a step
    wire  signed [15:0]   w_vol_l, w_vol_r;
    wire  [7:0]           w_vol_bar;
    zedboard_volume #(
        .CLK_HZ         ( 22_569_000        )
    ) u_volume (
        .i_clk          ( w_clk_aud         ),
        .i_mode         ( i_sw5             ),
        .i_up           ( i_btn_u           ),
        .i_down         ( i_btn_d           ),
        .i_left         ( r_left            ),
        .i_right        ( r_right           ),
        .o_left         ( w_vol_l           ),
        .o_right        ( w_vol_r           ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));

    adau1761_out #(
        .WAIT_CLKS      ( CODEC_WAIT        ),
        .SCL_DIV        ( 136               )   // 83 kHz SCL at 22.57 MHz
    ) u_codec (
        .i_clk          ( w_clk_aud         ), .i_rst_n        ( w_rst_aud_n       ),
        .i_left         ( w_vol_l           ), .i_right        ( w_vol_r           ),
        .o_bclk         ( o_ac_bclk         ), .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( w_scl_oen         ), .i_scl          ( r_scl_sync[1]     ),
        .o_sda_oen      ( w_sda_oen         ), .i_sda          ( r_sda_sync[1]     ),
        .o_ready        ( w_ac_ready        ), .o_error        ( w_ac_error        ));

    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;

`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK = the codec clock
        .C ( w_clk_aud ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = w_clk_aud;
`endif

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_vs_q, r_loud;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_vs_sync;     // VSYNC (VGA clock) on the PS1 clock
    logic [15:0]          r_loud_cnt;           // samples since the last loud one
    logic [1:0]           r_sw0, r_sw1, r_sw5, r_sw6;  // The switches, synchronised
    logic [7:0]           r_vol_bar;            // The volume bar (codec clock; it changes slowly)
    logic [7:0]           r_scan_bar;           // The scanlines' bar (VGA clock, likewise)
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_late_sync;   // a late scan-out line (VGA clock, sticky)
    always_ff @(posedge w_clk) begin
        r_vs_sync <= {r_vs_sync[0], o_vga_vs};
        r_vs_q    <= r_vs_sync[1];
        if (!w_rst_n) begin
            r_blink_cnt <= '0;
            r_blink     <= 1'b0;
            r_loud      <= 1'b0;
            r_loud_cnt  <= '0;
        end else begin
            if (r_vs_q && !r_vs_sync[1]) begin
                if (r_blink_cnt == 6'(BLINK - 1)) begin
                    r_blink_cnt <= '0;
                    r_blink     <= !r_blink;
                end else
                    r_blink_cnt <= r_blink_cnt + 6'd1;
            end
            // LD6: a sample above 1/64 of full scale in the last 2^15 samples (1 s)
            if (w_aud_valid) begin
                if ((w_aud_l[15:9] != {7{w_aud_l[15]}}) || (w_aud_r[15:9] != {7{w_aud_r[15]}})) begin
                    r_loud     <= 1'b1;
                    r_loud_cnt <= '0;
                end else if (r_loud_cnt[15])
                    r_loud     <= 1'b0;
                else
                    r_loud_cnt <= r_loud_cnt + 16'd1;
            end
        end
        r_late_sync <= {r_late_sync[0], w_vram_late};
        r_sw0 <= {r_sw0[0], i_sw0};
        r_sw1 <= {r_sw1[0], i_sw1};
        r_sw5 <= {r_sw5[0], i_sw5};
        r_sw6 <= {r_sw6[0], i_sw6};
        r_vol_bar <= w_vol_bar;
        r_scan_bar <= w_scan_bar;
        o_led <= r_sw5[1] ? r_vol_bar
                          : r_sw6[1] ? r_scan_bar
                          : (r_sw0[1] && r_sw1[1]) ? {w_ld_loaded, w_ld_none, w_ld_wrong, w_ld_err, w_ld_code, w_wr_err}
                          : r_sw0[1] ? w_ddr_dbg
                          : r_sw1[1] ? {w_img_present, w_sd_busy, w_sd_err, w_sd_err_code, w_sd_v2, w_sd_hc}
                          : {w_locked, r_loud, w_spu_late || r_late_sync[1], w_ddr_err || w_vram_err || w_wr_err,
                             w_ac_error, w_ac_ready,
                             w_ps1_rst_n, r_blink};
    end

endmodule : ps1_zedboard_top
`default_nettype wire
