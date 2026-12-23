//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_zed_core.sv
//  Module:      ng_zed_core
//  Description:
//      The Neo Geo AES (iadtm_ip/units/consoles/ng) and everything ng_zedboard_top puts
//      around it except the Xilinx primitives (MMCM, PS7, ODDR), so a bench can run it
//      with a model of the DDR port.
//
//      ROMs: ng_zed_mem (the cartridge and the system ROM in the PS DDR, behind caches on
//      the fast clock). ng is held in reset until the system ROM is in block RAM. After
//      each power-up and each BTNC, zedboard_sd_loader copies the files from an SD card
//      in a PmodSD (JA, an image tagged "NG") into the DDR through zedboard_ddr_writer;
//      without such a card, whatever make program wrote with xsdb is used. BTNC holds the
//      DDR side until no read burst is outstanding, then resets it with the loader.
//      Video: ng_vga_doubler, VGA on the fast clock, through the
//      scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing; BTNU / BTND step the amount (16 levels, none to
//      black) instead of the pad's Up and Down, and the LEDs show it as a bar. With SW5 up
//      too, they are the volume's.
//      Audio: ng's mix, after zedboard_volume, to adau1761_out on the master clock (the
//      codec's MCLK, fs = MCLK / 512 = 47.2 kHz).
//      Pads (ng: {D, C, B, A, right, left, down, up}, 0 = pressed):
//        Player 1: BTNU / BTND / BTNL / BTNR the stick (with SW5 up, BTNU / BTND are the
//        volume instead), SW0 A, SW1 B, SW2 C, SW3 D, SW7 Start (up =
//        pressed), and the first USB controller. Player 2: the second USB controller.
//        USB (SNES layout): B = A, A = B, Y = C, X = D, Start, Select.
//      LEDs: LD0 blinks every 30 frames (fast while the card is read), LD1 ng running,
//      LD2 codec set up, LD3 the codec never answered, LD4 an SD card error (a card that
//      answered, then failed) or an AXI error, LD5 no cartridge descriptor, LD6 a USB
//      controller ready, LD7 i_locked. With SW5 up: the volume bar.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_zed_core
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [31:0] BASE   = 32'h1000_0000,
    parameter int          CLK_HZ = 24_166_667   // Master clock
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock, 24.17 MHz
    input  wire           i_fclk,               // [CLK] 4 x i_clk, in phase (same MMCM)
    input  wire           i_clk_100,            // [CLK] 100 MHz (the USB host)
    input  wire           i_locked,
    input  wire           i_rst_n,              // On i_clk: BTNC and lock (resets ng)
    input  wire           i_frst_n,             // On i_fclk: lock and the PS (the ROM side)
    //------------------------------------------//---------------------------------------
    // Board                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}, not synchronised
    input  wire  [7:0]    i_sw,
    output logic [7:0]    o_led,
    output logic [3:0]    o_vga_r,              // On i_fclk
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs,
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,
    output wire           o_ac_scl_oen,
    input  wire           i_ac_scl,
    output wire           o_ac_sda_oen,
    input  wire           i_ac_sda,
    inout  wire           io_usb1_dp,
    inout  wire           io_usb1_dn,
    inout  wire           io_usb2_dp,
    inout  wire           io_usb2_dn,
    output wire           o_sd_cs,              // Digilent PmodSD in JA (i_fclk)
    output wire           o_sd_sclk,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    //------------------------------------------//---------------------------------------
    // AXI3 master (i_fclk)                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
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
    output logic          o_run,                // ng is out of reset
    output logic          o_no_rom,
    output logic          o_sd_loaded,          // The cartridge came from the SD card
    output logic          o_frame,              // On i_fclk: a VGA frame began
    output logic          o_vga_de,             // On i_fclk
    output logic          o_spr_late,           // Pulse: a sprite line was not finished
    output logic          o_fix_late,           // Pulse: a fix row came late
    output logic signed [15:0] o_snd_l,
    output logic signed [15:0] o_snd_r,
    output logic          o_halted
);

    localparam int BLINK_FRAMES = 30;

    //-----------------------------------------------------------------------------------
    // Inputs
    //-----------------------------------------------------------------------------------
    logic [1:0][11:0]     r_in_s;
    always_ff @(posedge i_clk) r_in_s <= {r_in_s[0], {i_btn, i_sw}};
    wire  [3:0]           w_dir = r_in_s[1][11:8];      // {U, D, L, R}
    wire  [7:0]           w_sw  = r_in_s[1][7:0];
    // SW6 up: the scanlines. BTNU / BTND set a level, the volume's (SW5) or the scanlines'
    wire                  w_scan_adj = w_sw[6] && !w_sw[5];
    wire                  w_adjust   = w_sw[5] || w_sw[6];      // Then they are not the pad's

    wire  [11:0]          w_p1, w_p2;           // Start Select R L X Y A B Right Left Down Up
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

    // ng's order, 1 = pressed: {D, C, B, A, right, left, down, up}
    function automatic logic [7:0] usb_ng(input logic [11:0] p);
        usb_ng = {p[7], p[6], p[5], p[4], p[3], p[2], p[1], p[0]};
    endfunction

    logic [7:0]           r_p1_n, r_p2_n;
    logic [1:0]           r_start_n, r_select_n;
    always_ff @(posedge i_clk) begin : PADS
        r_p1_n <= ~(usb_ng(w_p1) | {w_sw[3], w_sw[2], w_sw[1], w_sw[0], w_dir[0], w_dir[1],
                                    w_dir[2] && !w_adjust, w_dir[3] && !w_adjust});
        r_p2_n <= ~usb_ng(w_p2);
        r_start_n  <= ~{w_p2[11], w_p1[11] || w_sw[7]};
        r_select_n <= ~{w_p2[10], w_p1[10]};
    end : PADS

    //-----------------------------------------------------------------------------------
    // The DDR side's reset: power-up and the PS, or BTNC once no read burst is outstanding
    //-----------------------------------------------------------------------------------
    wire          w_mem_idle, w_sd_we, w_sd_busy, w_sd_err, w_wr_busy, w_wr_err;
    wire  [31:0]  w_sd_wadr;
    wire  [7:0]   w_sd_wdat;
    wire  [2:0]   w_sd_code;
    logic [1:0]   r_hold_s;
    logic         r_mrst_n;
    always_ff @(posedge i_fclk) begin : MEM_RESET
        r_hold_s <= {r_hold_s[0], !i_rst_n};
        r_mrst_n <= i_frst_n && !(r_hold_s[1] && w_mem_idle && !w_wr_busy);
    end : MEM_RESET

    //-----------------------------------------------------------------------------------
    // The SD card: its files into the DDR (fast clock)
    //-----------------------------------------------------------------------------------
    zedboard_sd_loader #(
        .TAG            ( "NG      "        ),
        .HALF_SLOW      ( 161               ),  // 300 kHz
        .HALF_FAST      ( 6                 )   // 8.06 MHz: the loader samples MISO, two flops
                                                // late, at SCLK's rise, so a bit has a half
                                                // period less 21 ns from SCLK's fall to return
                                                // (41 ns here; 20 at 12.08 MHz, which failed
                                                // part way through a card on some builds)
    ) u_sd (
        .i_clk ( i_fclk ), .i_rst_n ( r_mrst_n ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_we ( w_sd_we ), .o_wadr ( w_sd_wadr ), .o_wdat ( w_sd_wdat ), .o_busy ( w_sd_busy ),
        .o_loaded ( o_sd_loaded ), .o_none ( ), .o_wrong ( ), .o_err ( w_sd_err ),
        .o_err_code ( w_sd_code ), .o_len0 ( ), .o_next_blk ( ));

    zedboard_ddr_writer u_ddr_wr (
        .i_clk ( i_fclk ), .i_rst_n ( r_mrst_n ),
        .i_we ( w_sd_we ), .i_wadr ( w_sd_wadr ), .i_wdat ( w_sd_wdat ),
        .o_busy ( w_wr_busy ), .o_err ( w_wr_err ),
        .o_awaddr ( o_awaddr ), .o_awlen ( o_awlen ), .o_awvalid ( o_awvalid ), .i_awready ( i_awready ),
        .o_wdata ( o_wdata ), .o_wlast ( o_wlast ), .o_wvalid ( o_wvalid ), .i_wready ( i_wready ),
        .i_bresp ( i_bresp ), .i_bvalid ( i_bvalid ), .o_bready ( o_bready ));

    // Status to the master clock
    logic [1:0]   r_sd_busy_s, r_sd_fault_s;
    always_ff @(posedge i_clk) begin
        r_sd_busy_s  <= {r_sd_busy_s[0], w_sd_busy};
        r_sd_fault_s <= {r_sd_fault_s[0], (w_sd_err && w_sd_code != 3'd1) || w_wr_err};
    end

    //-----------------------------------------------------------------------------------
    // ROMs
    //-----------------------------------------------------------------------------------
    wire          w_mem_run, w_mem_err;
    wire          w_prom_req, w_prom_ack, w_mrom_req, w_mrom_ack, w_fix_req, w_fix_ack;
    wire          w_crom_req, w_crom_ack, w_vrom_req, w_vrom_ack, w_vromb_req, w_vromb_ack;
    wire  [23:1]  w_prom_adr;
    wire  [15:0]  w_prom_dat, w_srom_dat;
    wire  [16:1]  w_srom_adr;
    wire  [18:0]  w_mrom_adr;
    wire  [7:0]   w_mrom_dat, w_vrom_dat, w_vromb_dat;
    wire  [16:0]  w_fix_adr;
    wire  [2:0]   w_cart_type;
    wire          w_fix_banked;
    wire  [31:0]  w_fix_dat;
    wire  [23:0]  w_crom_adr, w_vrom_adr, w_vromb_adr;
    wire  [63:0]  w_crom_dat;

    ng_zed_mem #( .BASE ( BASE ) ) u_mem (
        .i_sclk ( i_clk ), .i_fclk ( i_fclk ), .i_frst_n ( r_mrst_n ),
        .o_run ( w_mem_run ), .o_no_rom ( o_no_rom ), .o_err ( w_mem_err ),
        .o_cart_type ( w_cart_type ), .o_fix_banked ( w_fix_banked ),
        .i_hold ( r_hold_s[1] ), .o_idle ( w_mem_idle ), .i_loading ( w_sd_busy || w_wr_busy ),
        .i_prom_req ( w_prom_req ), .i_prom_adr ( w_prom_adr ), .o_prom_ack ( w_prom_ack ), .o_prom_dat ( w_prom_dat ),
        .i_srom_adr ( w_srom_adr ), .o_srom_dat ( w_srom_dat ),
        .i_mrom_req ( w_mrom_req ), .i_mrom_adr ( w_mrom_adr ), .o_mrom_ack ( w_mrom_ack ), .o_mrom_dat ( w_mrom_dat ),
        .i_fix_req ( w_fix_req ), .i_fix_adr ( w_fix_adr ), .o_fix_ack ( w_fix_ack ), .o_fix_dat ( w_fix_dat ),
        .i_crom_req ( w_crom_req ), .i_crom_adr ( w_crom_adr ), .o_crom_ack ( w_crom_ack ), .o_crom_dat ( w_crom_dat ),
        .i_vrom_req ( w_vrom_req ), .i_vrom_adr ( w_vrom_adr ), .o_vrom_ack ( w_vrom_ack ), .o_vrom_dat ( w_vrom_dat ),
        .i_vromb_req ( w_vromb_req ), .i_vromb_adr ( w_vromb_adr ), .o_vromb_ack ( w_vromb_ack ), .o_vromb_dat ( w_vromb_dat ),
        .o_araddr ( o_araddr ), .o_arlen ( o_arlen ), .o_arburst ( o_arburst ), .o_arvalid ( o_arvalid ),
        .i_arready ( i_arready ), .i_rdata ( i_rdata ), .i_rresp ( i_rresp ), .i_rlast ( i_rlast ),
        .i_rvalid ( i_rvalid ), .o_rready ( o_rready ));

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    logic         r_run;
    always_ff @(posedge i_clk) r_run <= i_rst_n && w_mem_run;
    assign o_run = r_run;

    wire          w_vid_ce, w_vid_de, w_vid_hs, w_vid_vs;
    wire  [7:0]   w_vid_r, w_vid_g, w_vid_b;
    wire signed [15:0] w_snd_l, w_snd_r;

    /* verilator lint_off PINCONNECTEMPTY */
    ng u_ng (
        .i_clk         ( i_clk      ), .i_rst_n       ( r_run      ),
        .o_ce_ym       (            ), .o_ce_pix      (            ), .o_ce_z80   (            ),
        .i_romwait     ( 1'b1       ), .i_pwait       ( 2'd1       ),
        .o_prom_rd     (            ), .o_prom_adr    ( w_prom_adr ), .i_prom_dat ( w_prom_dat ),
        .o_prom_req    ( w_prom_req ), .i_prom_ack    ( w_prom_ack ),
        .o_pbank_wr    (            ),
        .i_cart_type   ( w_cart_type ), .i_fix_banked ( w_fix_banked ),
        .o_srom_rd     (            ), .o_srom_adr    ( w_srom_adr ), .i_srom_dat ( w_srom_dat ),
        .o_dev_sel     (            ), .o_dev_rd      (            ), .o_dev_wr   (            ),
        .o_dev_adr     (            ), .o_dev_be      (            ), .o_dev_dat  (            ),
        .i_mcard_dat   ( 16'hFFFF   ),
        .i_p1_n        ( r_p1_n     ), .i_p2_n        ( r_p2_n     ),
        .i_start_n     ( r_start_n  ), .i_select_n    ( r_select_n ), .i_status_a ( 8'hFF      ),
        .o_p1_out      (            ), .o_p2_out      (            ), .o_crdbank  (            ),
        .o_sys_latch   (            ),
        .o_mrom_req    ( w_mrom_req ), .o_mrom_adr    ( w_mrom_adr ), .i_mrom_ack ( w_mrom_ack ),
        .i_mrom_dat    ( w_mrom_dat ),
        .i_pal         ( 1'b0       ), .o_fixrom_req  ( w_fix_req  ), .o_fixrom_adr ( w_fix_adr ),
        .i_fixrom_ack  ( w_fix_ack  ), .i_fixrom_dat  ( w_fix_dat  ),
        .o_crom_req    ( w_crom_req ), .o_crom_adr    ( w_crom_adr ), .i_crom_ack ( w_crom_ack ),
        .i_crom_dat    ( w_crom_dat ),
        .o_vid_ce      ( w_vid_ce   ), .o_vid_de      ( w_vid_de   ), .o_vid_hs   ( w_vid_hs   ),
        .o_vid_vs      ( w_vid_vs   ), .o_vid_r       ( w_vid_r    ), .o_vid_g    ( w_vid_g    ),
        .o_vid_b       ( w_vid_b    ),
        .o_snd_ssg_tick ( ), .o_snd_ssg ( ),
        .o_snd_adpcma_tick ( ), .o_snd_adpcma_l ( ), .o_snd_adpcma_r ( ),
        .o_vrom_req ( w_vrom_req ), .o_vrom_adr ( w_vrom_adr ), .i_vrom_ack ( w_vrom_ack ), .i_vrom_dat ( w_vrom_dat ),
        .o_snd_adpcmb_tick ( ), .o_snd_adpcmb_l ( ), .o_snd_adpcmb_r ( ),
        .o_snd_fm_tick ( ), .o_snd_fm_l ( ), .o_snd_fm_r ( ),
        .o_snd_tick ( ), .o_snd_l ( w_snd_l ), .o_snd_r ( w_snd_r ),
        .o_vromb_req ( w_vromb_req ), .o_vromb_adr ( w_vromb_adr ), .i_vromb_ack ( w_vromb_ack ),
        .i_vromb_dat ( w_vromb_dat ),
        .i_irq_vblank  ( 1'b0 ), .i_irq_timer ( 1'b0 ),
        .o_mon_as_n ( ), .o_mon_rd_wr_n ( ), .o_mon_uds_n ( ), .o_mon_lds_n ( ),
        .o_mon_adr ( ), .o_mon_fc ( ), .o_mon_dat ( ), .o_mon_dtack_n ( ), .o_mon_region ( ),
        .o_mon_pbank ( ), .o_mon_fix_late ( o_fix_late ), .o_mon_spr_late ( o_spr_late ),
        .o_mon_vrom_late ( ),
        .o_mon_bios_vec ( ), .o_mon_ipl_n ( ), .o_mon_irq_pend ( ),
        .o_mon_rst_n ( ), .o_mon_wdog_fired ( ),
        .o_mon_line ( ), .o_mon_hcnt ( ), .o_mon_frame_start ( ),
        .o_mon_lspc_vblank ( ), .o_mon_lspc_timer ( ), .o_mon_auto_anim ( ),
        .o_mon_snd_cmd_wr ( ), .o_mon_snd_cmd ( ),
        .o_zmon_adr ( ), .o_zmon_rdat ( ), .o_zmon_wdat ( ),
        .o_zmon_m1_n ( ), .o_zmon_mreq_n ( ), .o_zmon_iorq_n ( ),
        .o_zmon_rd_n ( ), .o_zmon_wr_n ( ), .o_zmon_nmi_n ( ),
        .o_zmon_int_n ( ), .o_zmon_halt_n ( ),
        .o_zmon_wait_n ( ), .o_zmon_reply ( ),
        .o_zmon_banks ( ), .o_zmon_ym_flags ( ), .o_zmon_ym_tick ( ),
        .o_halted ( o_halted ));
    /* verilator lint_on PINCONNECTEMPTY */

    assign o_snd_l = w_snd_l;
    assign o_snd_r = w_snd_r;

    //-----------------------------------------------------------------------------------
    // Video
    //-----------------------------------------------------------------------------------
    wire          w_vga_hs_n, w_vga_vs_n, w_vga_de;
    wire  [ 3:0]  w_vga_r, w_vga_g, w_vga_b;
    wire  [ 7:0]  w_scan_bar;                   // On i_fclk, 4 x i_clk and in phase

    ng_vga_doubler u_vga (
        .i_sclk ( i_clk ), .i_ce ( w_vid_ce ), .i_de ( w_vid_de ), .i_hs ( w_vid_hs ),
        .i_vs ( w_vid_vs ), .i_r ( w_vid_r ), .i_g ( w_vid_g ), .i_b ( w_vid_b ),
        .i_fclk ( i_fclk ), .o_hsync_n ( w_vga_hs_n ), .o_vsync_n ( w_vga_vs_n ), .o_de ( w_vga_de ),
        .o_r ( w_vga_r ), .o_g ( w_vga_g ), .o_b ( w_vga_b ), .o_frame ( o_frame ));

    zedboard_scanlines #(
        .CLK_HZ         ( 4 * CLK_HZ        ),
        .W              ( 4                 )
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( i_fclk            ),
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
        .o_de           ( o_vga_de          ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));

    //-----------------------------------------------------------------------------------
    // Audio
    //-----------------------------------------------------------------------------------
    wire signed [15:0]    w_vol_l, w_vol_r;
    wire  [7:0]           w_vol_bar;

    zedboard_volume #(
        .CLK_HZ         ( CLK_HZ            )
    ) u_volume (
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

    wire                  w_ac_ready, w_ac_error;

    adau1761_out #(
        .WAIT_CLKS      ( 290000            ),  // 12 ms at 24.17 MHz
        .SCL_DIV        ( 145               )   // 83 kHz SCL
    ) u_codec (
        .i_clk          ( i_clk             ),
        .i_rst_n        ( i_rst_n           ),
        .i_left         ( w_vol_l           ),
        .i_right        ( w_vol_r           ),
        .o_bclk         ( o_ac_bclk         ),
        .o_lrclk        ( o_ac_lrclk        ),
        .o_sdata        ( o_ac_sdata        ),
        .o_scl_oen      ( o_ac_scl_oen      ),
        .i_scl          ( i_ac_scl          ),
        .o_sda_oen      ( o_ac_sda_oen      ),
        .i_sda          ( i_ac_sda          ),
        .o_ready        ( w_ac_ready        ),
        .o_error        ( w_ac_error        ));

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [5:0]           r_blink_cnt;
    logic                 r_blink, r_vs_q;
    logic [21:0]          r_fast;               // About 6 Hz while the card is read
    always_ff @(posedge i_clk) begin : LEDS
        r_vs_q <= w_vid_vs;
        r_fast <= r_fast + 1'b1;
        if (!i_rst_n) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_vid_vs && !r_vs_q) begin
            if (r_blink_cnt == 6'(BLINK_FRAMES - 1)) begin
                r_blink_cnt <= '0; r_blink <= !r_blink;
            end else
                r_blink_cnt <= r_blink_cnt + 6'd1;
        end
        if (w_sw[5]) o_led <= w_vol_bar;
        else if (w_sw[6]) o_led <= w_scan_bar;
        else o_led <= {i_locked, |w_usb_present, o_no_rom, w_mem_err || r_sd_fault_s[1],
                       w_ac_error, w_ac_ready, r_run, r_sd_busy_s[1] ? r_fast[21] : r_blink};
    end : LEDS

endmodule : ng_zed_core
`default_nettype wire
