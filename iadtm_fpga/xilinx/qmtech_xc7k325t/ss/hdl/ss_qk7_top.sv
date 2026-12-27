//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_top.sv
//  Module:      ss_qk7_top
//  Description:
//      The Saturn (iadtm_ip ss) on the QMTECH XC7K325T board: ss_qk7_core with its three
//      memory masters in the DDR3 through the memory port (qk7_ddr3_hp: port 0 the C-bus
//      memories, 1 VDP1's, 2 sound RAM), and
//        J11  Sipeed PMOD DVI: 640 x 480
//        J12  iCESugar PMOD-USBHOST: a controller in either socket, or one for each player
//        J13  Digilent PmodSD: the card with the BIOS (make sd_card)
//        JP5  an I2S DAC module that makes its own master clock (as a PCM5102A): pin 5 its
//             SCK (held low), 7 BCK, 9 DIN, 11 LCK; ground on pin 1, 3.3 V on pin 3
//      No disc yet: the CD block answers that there is none (Gate 8).
//
//      Clocks: 57.2327 MHz for the console (50 MHz x 22.75 / 19.875), as on the ZedBoard. A
//      console line of 3,640 of them is then exactly 2 x 795 pixels of 25 MHz, so
//      qk7_line_scaler shows the picture without a frame buffer. Its 640 pixels are the
//      console's 320 or 352 dots.
//      Sound: I2S of 64 bits a frame at the SCSP's sample rate, 57.2327 MHz / 1298 = 44,093 Hz.
//
//      Start: once the DDR3 is ready the card is read (zedboard_sd_loader, tag "SATURN") and
//      its files, the BIOS at 0200_0000h, are written to the DDR3; then the console starts.
//      Without a card for it the console waits. JTAG can take the card's place (make load):
//      bit 9 below, then nothing is read and the DDR3 is taken as it is.
//
//      Backup RAM is kept on the card: its 32 KB are the image's file at 0230_0000h, which goes
//      into block RAM, and is written back 0.6 s after the console's last write, or before SW2
//      reads the card again (zedboard_sd_save). A console started over JTAG saves nothing.
//
//      Pads: ss_qk7_core's layout: Y B A are A B C, L X R are X Y Z, Start; with Select held L
//      and R are the Saturn's L and R.
//      SW2: everything starts again, and the card is read again.
//      SW3 held: player 1's Up and Down set the volume (zedboard_volume, 3 dB a step), Left and
//      Right the scanlines (zedboard_scanlines, none after configuration), Start is the
//      console's reset button; the Saturn doesn't see these five meanwhile.
//      LEDs: D2 lit: the console runs. D3 lit while the card is read or written, blinking while there is
//      nothing to start or after an error of the card or the DDR3. D7 changes every 32 frames.
//      Over JTAG: make gpio. Written, 1:0 choose what is read (the RESULTS block below), 8
//      stops the console and holds it in reset, 9 starts it without the card, 10 puts a pad
//      in port 1, 27:16 press its buttons (Start Select R L X Y A B Right Left Down Up).
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_top
#(  parameter int         SD_HALF    = 4,       // The card's SPI clock: 57.2327 MHz / (2 x SD_HALF)
    parameter int         SAVE_QUIET = 25       // log2 clocks without a write before backup RAM is saved
)
(   //------------------------------------------//---------------------------------------
    // Clock, buttons and LEDs                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    input  wire           i_sw2_n,              // SW2, 0 while pressed: everything starts again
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

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    localparam int        CLK_HZ = 57_232_704;
    wire                  w_clk_25, w_clk_125, w_clk_200, w_rst25_n;
    wire                  w_clk, w_locked;      // The console's
    wire                  w_fclk_resetn;        // The DDR3 is ready, on w_clk

    qk7_clk_rst u_clk_rst
    (   .i_clk_50 ( i_clk_50 ), .o_clk_25 ( w_clk_25 ), .o_clk_200 ( w_clk_200 ),
        .o_clk_app ( ), .o_clk_125 ( w_clk_125 ), .o_locked ( ), .o_rst_n ( w_rst25_n ));

    qk7_console_clk #( .MULT ( 22.75 ), .DIV ( 1 ), .OUT_DIV ( 19.875 ), .SIM_HALF_NS ( 8.736264 ) )
    u_console_clk ( .i_clk_50 ( i_clk_50 ), .o_clk ( w_clk ), .o_locked ( w_locked ));

    //-----------------------------------------------------------------------------------
    // Reset. The memory port doesn't see it: on SW2 the guards let what is in flight end, and
    // only then does r_run fall. The card isn't cut off either: a load runs to its end first.
    //-----------------------------------------------------------------------------------
    wire  [63:0]          w_remote;             // Written over JTAG
    (* ASYNC_REG = "TRUE" *) logic [1:0][3:0] r_in_s = '0;  // {locked, DDR3 ready, SW3, SW2}
    wire                  w_port_rst_n = r_in_s[1][3] && r_in_s[1][2];
    wire                  w_sw3        = r_in_s[1][1];
    wire                  w_ask_stop   = r_in_s[1][0] || w_remote[8];
    wire                  w_ld_busy;            // The card is being read
    logic                 r_asked = 1'b0;       // Asked, and not yet done
    logic                 r_run = 1'b0;         // The loader, then the console
    logic [3:0]           r_wait = '0;          // Clocks in reset at least
    logic                 r_no_card;            // Start with what the DDR3 has
    wire                  w_reading = w_ld_busy && !r_no_card;  // The loader is busy in its reset too
    wire                  w_stop = (r_asked && !w_reading) || !r_run;
    wire  [2:0]           w_quiet;

    always_ff @(posedge w_clk) begin : RESET
        r_in_s <= {r_in_s[0], {w_locked, w_fclk_resetn, !i_sw3_n, !i_sw2_n}};
        if (!w_port_rst_n)           begin r_run <= 1'b0; r_wait <= '0; end
        else if (r_run)              begin r_wait <= '0; if (&w_quiet) r_run <= 1'b0; end
        else if (w_ask_stop)         r_wait <= '0;
        else if (r_wait != 4'd15)    r_wait <= r_wait + 4'd1;
        else                         r_run <= 1'b1;
        r_asked <= r_run && (r_asked || w_ask_stop);
        if (!r_run) r_no_card <= w_remote[9];
    end : RESET

    //-----------------------------------------------------------------------------------
    // The card's files into the DDR3, then the console starts
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SAVE_ADR = 32'h0230_0000;   // The backup RAM's file
    wire                  w_ld_req_n = r_run && !r_no_card;
    wire                  w_ld_rst_n;                   // The same, held for a save under way
    wire                  w_ld_cs, w_ld_sclk, w_ld_mosi, w_ld_hc, w_ld_mem_we;
    wire  [31:0]          w_ld_blk;
    wire  [13:0]          w_bk_adr;
    wire                  w_bk_we, w_bk_dirty, w_bk_clean, w_sv_pend, w_sv_busy, w_sv_err;
    wire  [15:0]          w_bk_wdat, w_bk_rdat;
    wire  [7:0]           w_sv_nblk, w_sv_count;
    wire                  w_ld_we, w_ld_loaded, w_ld_none, w_ld_wrong, w_ld_err;
    wire  [2:0]           w_ld_err_code;
    wire  [31:0]          w_ld_wadr;
    wire  [7:0]           w_ld_wdat;
    wire                  w_wr_busy, w_wr_err;
    logic [3:0]           r_loaded;             // For a few clocks, the last burst answered
    logic                 r_go;                 // The console runs

    zedboard_sd_loader #( .TAG ( "SATURN  " ), .HALF_SLOW ( 100 ), .HALF_FAST ( SD_HALF ) ) u_loader
    (   .i_clk ( w_clk ), .i_rst_n ( w_ld_rst_n ), .o_cs ( w_ld_cs ), .o_sclk ( w_ld_sclk ),
        .o_mosi ( w_ld_mosi ), .i_miso ( i_sd_miso ), .o_we ( w_ld_we ), .o_wadr ( w_ld_wadr ),
        .o_wdat ( w_ld_wdat ), .o_busy ( w_ld_busy ), .o_loaded ( w_ld_loaded ),
        .o_none ( w_ld_none ), .o_wrong ( w_ld_wrong ), .o_err ( w_ld_err ),
        .o_err_code ( w_ld_err_code ), .o_len0 ( ), .o_next_blk ( ), .o_blk ( w_ld_blk ), .o_hc ( w_ld_hc ));

    zedboard_sd_save #( .SAVE_ADR ( SAVE_ADR ), .AW ( 14 ), .HALF ( SD_HALF ), .QUIET ( SAVE_QUIET ) ) u_save
    (   .i_clk ( w_clk ), .i_rst_n ( w_port_rst_n ), .i_ld_req_n ( w_ld_req_n ), .o_ld_rst_n ( w_ld_rst_n ),
        .i_ld_we ( w_ld_we ), .i_ld_wadr ( w_ld_wadr ), .i_ld_wdat ( w_ld_wdat ), .i_ld_blk ( w_ld_blk ),
        .i_ld_hc ( w_ld_hc ), .i_ld_busy ( w_ld_busy ), .i_ld_loaded ( w_ld_loaded ),
        .i_ld_cs ( w_ld_cs ), .i_ld_sclk ( w_ld_sclk ), .i_ld_mosi ( w_ld_mosi ), .o_we ( w_ld_mem_we ),
        .o_cs ( o_sd_cs ), .o_sclk ( o_sd_sclk ), .o_mosi ( o_sd_mosi ), .i_miso ( i_sd_miso ),
        .o_madr ( w_bk_adr ), .o_mwr ( w_bk_we ), .o_mdat ( w_bk_wdat ), .i_mrdat ( w_bk_rdat ),
        .i_dirty ( w_bk_dirty && !r_no_card ), .o_clean ( w_bk_clean ),
        .o_nblk ( w_sv_nblk ), .o_pend ( w_sv_pend ), .o_busy ( w_sv_busy ), .o_err ( w_sv_err ),
        .o_err_code ( ), .o_count ( w_sv_count ));

    always_ff @(posedge w_clk) begin : START
        if (!r_run) begin r_loaded <= '0; r_go <= 1'b0; end
        else begin
            r_loaded <= {r_loaded[2:0], w_ld_loaded && !w_ld_busy && !w_wr_busy && !w_wr_err};
            if (r_no_card || (&r_loaded)) r_go <= 1'b1;
        end
    end : START

    //-----------------------------------------------------------------------------------
    // The controllers: {Start, Select, R, L, X, Y, A, B, Right, Left, Down, Up}
    //-----------------------------------------------------------------------------------
    wire  [11:0]          w_usb_p1, w_usb_p2;
    wire  [1:0]           w_usb_present;
    wire                  w_usb_two;
    wire  [11:0]          w_p1 = (w_usb_p1 & (w_sw3 ? 12'h7F0 : 12'hFFF)) | w_remote[27:16];

    zedboard_usb_pad #( .CLK_IN_MHZ ( 50 ) ) u_usb_pad
    (   .i_clk_100 ( i_clk_50 ), .i_clk ( w_clk ),
        .io_usb1_dp ( io_usb1_dp ), .io_usb1_dn ( io_usb1_dn ),
        .io_usb2_dp ( io_usb2_dp ), .io_usb2_dn ( io_usb2_dn ),
        .o_pad1 ( ), .o_pad2 ( ), .o_present ( w_usb_present ),
        .o_p1 ( w_usb_p1 ), .o_p2 ( w_usb_p2 ), .o_two ( w_usb_two ));

    //-----------------------------------------------------------------------------------
    // The Saturn
    //-----------------------------------------------------------------------------------
    wire  [63:0]          m0_rdata, m0_wdata;
    wire  [31:0]          m0_araddr, m0_awaddr;
    wire  [7:0]           m0_wstrb;
    wire  [5:0]           m0_arid, m0_rid, m0_awid, m0_wid, m0_bid;
    wire  [3:0]           m0_arlen, m0_awlen;
    wire  [1:0]           m0_arsize, m0_arburst, m0_rresp, m0_awsize, m0_awburst, m0_bresp;
    wire                  m0_arvalid, m0_arready, m0_rlast, m0_rvalid, m0_rready, m0_awvalid,
                          m0_awready, m0_wlast, m0_wvalid, m0_wready, m0_bvalid, m0_bready;
    wire  [63:0]          m1_rdata, m1_wdata;
    wire  [31:0]          m1_araddr, m1_awaddr;
    wire  [7:0]           m1_wstrb;
    wire  [5:0]           m1_arid, m1_rid, m1_awid, m1_wid, m1_bid;
    wire  [3:0]           m1_arlen, m1_awlen;
    wire  [1:0]           m1_arsize, m1_arburst, m1_rresp, m1_awsize, m1_awburst, m1_bresp;
    wire                  m1_arvalid, m1_arready, m1_rlast, m1_rvalid, m1_rready, m1_awvalid,
                          m1_awready, m1_wlast, m1_wvalid, m1_wready, m1_bvalid, m1_bready;
    wire  [63:0]          m2_rdata, m2_wdata;
    wire  [31:0]          m2_araddr, m2_awaddr;
    wire  [7:0]           m2_wstrb;
    wire  [5:0]           m2_arid, m2_rid, m2_awid, m2_wid, m2_bid;
    wire  [3:0]           m2_arlen, m2_awlen;
    wire  [1:0]           m2_arsize, m2_arburst, m2_rresp, m2_awsize, m2_awburst, m2_bresp;
    wire                  m2_arvalid, m2_arready, m2_rlast, m2_rvalid, m2_rready, m2_awvalid,
                          m2_awready, m2_wlast, m2_wvalid, m2_wready, m2_bvalid, m2_bready;
    wire                  w_ddr_err, w_clk352, w_vga_hs, w_vga_vs, w_vga_de;
    wire  [23:0]          w_vga_rgb;
    wire  [31:0]          w_m_pc, w_s_pc, w_ce_count, w_crc, w_frames;
    wire  [1:0]           w_owner;
    wire  [15:0]          w_snd_l, w_snd_r;

    ss_qk7_core u_core (
        .i_clk ( w_clk ), .i_rst_n ( r_go ), .i_reset_btn ( w_sw3 && w_usb_p1[11] ),
        .i_usb_p1 ( w_p1 ), .i_usb_p2 ( w_usb_p2 ),
        .i_usb_on ( {w_usb_two, (|w_usb_present) || w_remote[10]} ),
        .i_bk_adr ( w_bk_adr ), .i_bk_we ( w_bk_we ), .i_bk_wdat ( w_bk_wdat ), .o_bk_rdat ( w_bk_rdat ),
        .o_bk_dirty ( w_bk_dirty ), .i_bk_clean ( w_bk_clean || r_no_card ),
        .o_ddr_err ( w_ddr_err ), .o_clk352 ( w_clk352 ), .o_m_pc ( w_m_pc ), .o_s_pc ( w_s_pc ),
        .o_bus_owner ( w_owner ), .o_ce_count ( w_ce_count ), .o_crc ( w_crc ),
        .o_frames ( w_frames ), .o_vga_rgb ( w_vga_rgb ), .o_vga_de ( w_vga_de ),
        .o_vga_hs ( w_vga_hs ), .o_vga_vs ( w_vga_vs ), .o_snd_l ( w_snd_l ), .o_snd_r ( w_snd_r ),
        .o_araddr ( m0_araddr ), .o_arid ( m0_arid ), .o_arlen ( m0_arlen ),
        .o_arsize ( m0_arsize ), .o_arburst ( m0_arburst ), .o_arvalid ( m0_arvalid ),
        .i_arready ( m0_arready ), .i_rdata ( m0_rdata ), .i_rid ( m0_rid ),
        .i_rresp ( m0_rresp ), .i_rlast ( m0_rlast ), .i_rvalid ( m0_rvalid ),
        .o_rready ( m0_rready ), .o_awaddr ( m0_awaddr ), .o_awid ( m0_awid ),
        .o_awlen ( m0_awlen ), .o_awsize ( m0_awsize ), .o_awburst ( m0_awburst ),
        .o_awvalid ( m0_awvalid ), .i_awready ( m0_awready ), .o_wdata ( m0_wdata ),
        .o_wid ( m0_wid ), .o_wstrb ( m0_wstrb ), .o_wlast ( m0_wlast ),
        .o_wvalid ( m0_wvalid ), .i_wready ( m0_wready ), .i_bid ( m0_bid ),
        .i_bresp ( m0_bresp ), .i_bvalid ( m0_bvalid ), .o_bready ( m0_bready ),
        .o_h1_araddr ( m1_araddr ), .o_h1_arid ( m1_arid ), .o_h1_arlen ( m1_arlen ),
        .o_h1_arsize ( m1_arsize ), .o_h1_arburst ( m1_arburst ), .o_h1_arvalid ( m1_arvalid ),
        .i_h1_arready ( m1_arready ), .i_h1_rdata ( m1_rdata ), .i_h1_rid ( m1_rid ),
        .i_h1_rresp ( m1_rresp ), .i_h1_rlast ( m1_rlast ), .i_h1_rvalid ( m1_rvalid ),
        .o_h1_rready ( m1_rready ), .o_h1_awaddr ( m1_awaddr ), .o_h1_awid ( m1_awid ),
        .o_h1_awlen ( m1_awlen ), .o_h1_awsize ( m1_awsize ), .o_h1_awburst ( m1_awburst ),
        .o_h1_awvalid ( m1_awvalid ), .i_h1_awready ( m1_awready ), .o_h1_wdata ( m1_wdata ),
        .o_h1_wid ( m1_wid ), .o_h1_wstrb ( m1_wstrb ), .o_h1_wlast ( m1_wlast ),
        .o_h1_wvalid ( m1_wvalid ), .i_h1_wready ( m1_wready ), .i_h1_bid ( m1_bid ),
        .i_h1_bresp ( m1_bresp ), .i_h1_bvalid ( m1_bvalid ), .o_h1_bready ( m1_bready ),
        .o_h2_araddr ( m2_araddr ), .o_h2_arid ( m2_arid ), .o_h2_arlen ( m2_arlen ),
        .o_h2_arsize ( m2_arsize ), .o_h2_arburst ( m2_arburst ), .o_h2_arvalid ( m2_arvalid ),
        .i_h2_arready ( m2_arready ), .i_h2_rdata ( m2_rdata ), .i_h2_rid ( m2_rid ),
        .i_h2_rresp ( m2_rresp ), .i_h2_rlast ( m2_rlast ), .i_h2_rvalid ( m2_rvalid ),
        .o_h2_rready ( m2_rready ), .o_h2_awaddr ( m2_awaddr ), .o_h2_awid ( m2_awid ),
        .o_h2_awlen ( m2_awlen ), .o_h2_awsize ( m2_awsize ), .o_h2_awburst ( m2_awburst ),
        .o_h2_awvalid ( m2_awvalid ), .i_h2_awready ( m2_awready ), .o_h2_wdata ( m2_wdata ),
        .o_h2_wid ( m2_wid ), .o_h2_wstrb ( m2_wstrb ), .o_h2_wlast ( m2_wlast ),
        .o_h2_wvalid ( m2_wvalid ), .i_h2_wready ( m2_wready ), .i_h2_bid ( m2_bid ),
        .i_h2_bresp ( m2_bresp ), .i_h2_bvalid ( m2_bvalid ), .o_h2_bready ( m2_bready ));

    //-----------------------------------------------------------------------------------
    // Memory: port 0's writes are the loader's until the console starts; then the guards,
    // then the DDR3
    //-----------------------------------------------------------------------------------
    wire  [63:0]          x0_rdata, x0_wdata;
    wire  [31:0]          x0_araddr, x0_awaddr;
    wire  [7:0]           x0_wstrb;
    wire  [5:0]           x0_arid, x0_rid, x0_awid, x0_wid, x0_bid;
    wire  [3:0]           x0_arlen, x0_awlen;
    wire  [1:0]           x0_arsize, x0_arburst, x0_rresp, x0_awsize, x0_awburst, x0_bresp;
    wire                  x0_arvalid, x0_arready, x0_rlast, x0_rvalid, x0_rready, x0_awvalid,
                          x0_awready, x0_wlast, x0_wvalid, x0_wready, x0_bvalid, x0_bready;
    wire                  l_awvalid, l_wlast, l_wvalid, l_bready;
    wire  [31:0]          l_awaddr;
    wire  [3:0]           l_awlen;
    wire  [63:0]          l_wdata;

    zedboard_ddr_writer u_writer
    (   .i_clk ( w_clk ), .i_rst_n ( w_ld_req_n ), .i_we ( w_ld_mem_we ), .i_wadr ( w_ld_wadr ),
        .i_wdat ( w_ld_wdat ), .o_busy ( w_wr_busy ), .o_err ( w_wr_err ),
        .o_awaddr ( l_awaddr ), .o_awlen ( l_awlen ), .o_awvalid ( l_awvalid ),
        .i_awready ( x0_awready && !r_go ), .o_wdata ( l_wdata ), .o_wlast ( l_wlast ),
        .o_wvalid ( l_wvalid ), .i_wready ( x0_wready && !r_go ), .i_bresp ( x0_bresp ),
        .i_bvalid ( x0_bvalid && !r_go ), .o_bready ( l_bready ));

    assign {x0_araddr, x0_arid, x0_arlen, x0_arsize, x0_arburst, x0_arvalid, x0_rready} =
           {m0_araddr, m0_arid, m0_arlen, m0_arsize, m0_arburst, m0_arvalid && r_go, m0_rready};
    assign m0_arready = x0_arready;
    assign {m0_rdata, m0_rid, m0_rresp, m0_rlast, m0_rvalid} =
           {x0_rdata, x0_rid, x0_rresp, x0_rlast, x0_rvalid};
    assign {x0_awaddr, x0_awid, x0_awlen, x0_awsize, x0_awburst, x0_awvalid} = r_go ?
           {m0_awaddr, m0_awid, m0_awlen, m0_awsize, m0_awburst, m0_awvalid} :
           {l_awaddr, 6'd0, l_awlen, 2'b11, 2'b01, l_awvalid};
    assign {x0_wdata, x0_wid, x0_wstrb, x0_wlast, x0_wvalid, x0_bready} = r_go ?
           {m0_wdata, m0_wid, m0_wstrb, m0_wlast, m0_wvalid, m0_bready} :
           {l_wdata, 6'd0, 8'hFF, l_wlast, l_wvalid, l_bready};
    assign {m0_awready, m0_wready, m0_bvalid} = {x0_awready, x0_wready, x0_bvalid} & {3{r_go}};
    assign {m0_bid, m0_bresp} = {x0_bid, x0_bresp};

    wire                  s0_arvalid, s0_arready, s0_awvalid, s0_awready, s0_wvalid, s0_wready;
    wire                  s1_arvalid, s1_arready, s1_awvalid, s1_awready, s1_wvalid, s1_wready;
    wire                  s2_arvalid, s2_arready, s2_awvalid, s2_awready, s2_wvalid, s2_wready;
    qk7_axi_guard u_guard0
    (   .i_clk ( w_clk ), .i_rst_n ( w_port_rst_n ), .i_stop ( w_stop ), .o_quiet ( w_quiet[0] ),
        .i_arvalid ( x0_arvalid ), .o_arready ( x0_arready ), .i_awvalid ( x0_awvalid ),
        .o_awready ( x0_awready ), .i_wvalid ( x0_wvalid ), .i_wlast ( x0_wlast ), .o_wready ( x0_wready ),
        .o_arvalid ( s0_arvalid ), .i_arready ( s0_arready ), .o_awvalid ( s0_awvalid ),
        .i_awready ( s0_awready ), .o_wvalid ( s0_wvalid ), .i_wready ( s0_wready ),
        .i_rvalid ( x0_rvalid ), .i_rready ( x0_rready ), .i_rlast ( x0_rlast ),
        .i_bvalid ( x0_bvalid ), .i_bready ( x0_bready ));
    qk7_axi_guard u_guard1
    (   .i_clk ( w_clk ), .i_rst_n ( w_port_rst_n ), .i_stop ( w_stop ), .o_quiet ( w_quiet[1] ),
        .i_arvalid ( m1_arvalid ), .o_arready ( m1_arready ), .i_awvalid ( m1_awvalid ),
        .o_awready ( m1_awready ), .i_wvalid ( m1_wvalid ), .i_wlast ( m1_wlast ), .o_wready ( m1_wready ),
        .o_arvalid ( s1_arvalid ), .i_arready ( s1_arready ), .o_awvalid ( s1_awvalid ),
        .i_awready ( s1_awready ), .o_wvalid ( s1_wvalid ), .i_wready ( s1_wready ),
        .i_rvalid ( m1_rvalid ), .i_rready ( m1_rready ), .i_rlast ( m1_rlast ),
        .i_bvalid ( m1_bvalid ), .i_bready ( m1_bready ));
    qk7_axi_guard u_guard2
    (   .i_clk ( w_clk ), .i_rst_n ( w_port_rst_n ), .i_stop ( w_stop ), .o_quiet ( w_quiet[2] ),
        .i_arvalid ( m2_arvalid ), .o_arready ( m2_arready ), .i_awvalid ( m2_awvalid ),
        .o_awready ( m2_awready ), .i_wvalid ( m2_wvalid ), .i_wlast ( m2_wlast ), .o_wready ( m2_wready ),
        .o_arvalid ( s2_arvalid ), .i_arready ( s2_arready ), .o_awvalid ( s2_awvalid ),
        .i_awready ( s2_awready ), .o_wvalid ( s2_wvalid ), .i_wready ( s2_wready ),
        .i_rvalid ( m2_rvalid ), .i_rready ( m2_rready ), .i_rlast ( m2_rlast ),
        .i_bvalid ( m2_bvalid ), .i_bready ( m2_bready ));

    logic [63:0]          r_res;
    wire                  w_port_err;
    qk7_ddr3_hp #( .HP2 ( 1'b1 ) ) u_mem
    (   .i_aclk ( w_clk ),
        .i_hp0_araddr ( x0_araddr ), .i_hp0_arid ( x0_arid ), .i_hp0_arlen ( x0_arlen ),
        .i_hp0_arsize ( x0_arsize ), .i_hp0_arburst ( x0_arburst ),
        .i_hp0_arvalid ( s0_arvalid ), .o_hp0_arready ( s0_arready ),
        .o_hp0_rdata ( x0_rdata ), .o_hp0_rid ( x0_rid ), .o_hp0_rresp ( x0_rresp ),
        .o_hp0_rlast ( x0_rlast ), .o_hp0_rvalid ( x0_rvalid ), .i_hp0_rready ( x0_rready ),
        .i_hp0_awaddr ( x0_awaddr ), .i_hp0_awid ( x0_awid ), .i_hp0_awlen ( x0_awlen ),
        .i_hp0_awsize ( x0_awsize ), .i_hp0_awburst ( x0_awburst ),
        .i_hp0_awvalid ( s0_awvalid ), .o_hp0_awready ( s0_awready ),
        .i_hp0_wdata ( x0_wdata ), .i_hp0_wid ( x0_wid ), .i_hp0_wstrb ( x0_wstrb ),
        .i_hp0_wlast ( x0_wlast ), .i_hp0_wvalid ( s0_wvalid ), .o_hp0_wready ( s0_wready ),
        .o_hp0_bid ( x0_bid ), .o_hp0_bresp ( x0_bresp ), .o_hp0_bvalid ( x0_bvalid ),
        .i_hp0_bready ( x0_bready ),
        .i_hp1_araddr ( m1_araddr ), .i_hp1_arid ( m1_arid ), .i_hp1_arlen ( m1_arlen ),
        .i_hp1_arsize ( m1_arsize ), .i_hp1_arburst ( m1_arburst ),
        .i_hp1_arvalid ( s1_arvalid ), .o_hp1_arready ( s1_arready ),
        .o_hp1_rdata ( m1_rdata ), .o_hp1_rid ( m1_rid ), .o_hp1_rresp ( m1_rresp ),
        .o_hp1_rlast ( m1_rlast ), .o_hp1_rvalid ( m1_rvalid ), .i_hp1_rready ( m1_rready ),
        .i_hp1_awaddr ( m1_awaddr ), .i_hp1_awid ( m1_awid ), .i_hp1_awlen ( m1_awlen ),
        .i_hp1_awsize ( m1_awsize ), .i_hp1_awburst ( m1_awburst ),
        .i_hp1_awvalid ( s1_awvalid ), .o_hp1_awready ( s1_awready ),
        .i_hp1_wdata ( m1_wdata ), .i_hp1_wid ( m1_wid ), .i_hp1_wstrb ( m1_wstrb ),
        .i_hp1_wlast ( m1_wlast ), .i_hp1_wvalid ( s1_wvalid ), .o_hp1_wready ( s1_wready ),
        .o_hp1_bid ( m1_bid ), .o_hp1_bresp ( m1_bresp ), .o_hp1_bvalid ( m1_bvalid ),
        .i_hp1_bready ( m1_bready ),
        .i_hp2_araddr ( m2_araddr ), .i_hp2_arid ( m2_arid ), .i_hp2_arlen ( m2_arlen ),
        .i_hp2_arsize ( m2_arsize ), .i_hp2_arburst ( m2_arburst ),
        .i_hp2_arvalid ( s2_arvalid ), .o_hp2_arready ( s2_arready ),
        .o_hp2_rdata ( m2_rdata ), .o_hp2_rid ( m2_rid ), .o_hp2_rresp ( m2_rresp ),
        .o_hp2_rlast ( m2_rlast ), .o_hp2_rvalid ( m2_rvalid ), .i_hp2_rready ( m2_rready ),
        .i_hp2_awaddr ( m2_awaddr ), .i_hp2_awid ( m2_awid ), .i_hp2_awlen ( m2_awlen ),
        .i_hp2_awsize ( m2_awsize ), .i_hp2_awburst ( m2_awburst ),
        .i_hp2_awvalid ( s2_awvalid ), .o_hp2_awready ( s2_awready ),
        .i_hp2_wdata ( m2_wdata ), .i_hp2_wid ( m2_wid ), .i_hp2_wstrb ( m2_wstrb ),
        .i_hp2_wlast ( m2_wlast ), .i_hp2_wvalid ( s2_wvalid ), .o_hp2_wready ( s2_wready ),
        .o_hp2_bid ( m2_bid ), .o_hp2_bresp ( m2_bresp ), .o_hp2_bvalid ( m2_bvalid ),
        .i_hp2_bready ( m2_bready ),
        .o_fclk_resetn ( w_fclk_resetn ), .i_gpio ( r_res ), .o_gpio ( w_remote ),
        .i_clk_200     ( w_clk_200 ), .i_mig_rst_n ( w_rst25_n ), .o_err ( w_port_err ),
        .ddr3_dq, .ddr3_dqs_p, .ddr3_dqs_n, .ddr3_addr, .ddr3_ba, .ddr3_ras_n, .ddr3_cas_n,
        .ddr3_we_n, .ddr3_reset_n, .ddr3_ck_p, .ddr3_ck_n, .ddr3_cke, .ddr3_dm, .ddr3_odt);

    //-----------------------------------------------------------------------------------
    // Picture: scanlines on the console's doubled lines, then 640 x 480
    //-----------------------------------------------------------------------------------
    wire  [23:0]          w_scan_rgb, w_dvi_rgb;
    wire                  w_scan_hs, w_scan_vs, w_scan_de, w_dvi_hs, w_dvi_vs, w_dvi_de;

    zedboard_scanlines #( .CLK_HZ ( CLK_HZ ), .W ( 8 ), .START ( 4'd0 ), .USE_DE ( 1'b0 ),
                          .HS_ODD ( 1'b1 ) ) u_scanlines (
        .i_clk ( w_clk ), .i_mode ( 1'b1 ),
        .i_up ( w_sw3 && w_usb_p1[3] ), .i_down ( w_sw3 && w_usb_p1[2] ),
        .i_rgb ( w_vga_rgb ), .i_hsync ( w_vga_hs ), .i_vsync ( w_vga_vs ), .i_de ( w_vga_de ),
        .o_rgb ( w_scan_rgb ), .o_hsync ( w_scan_hs ), .o_vsync ( w_scan_vs ), .o_de ( w_scan_de ),
        .o_level ( ), .o_bar ( ));

    // A dot is four clocks: its second one counts
    logic [1:0]           r_dot;
    always_ff @(posedge w_clk) r_dot <= w_scan_de ? r_dot + 2'd1 : 2'd0;

    // 240 lines fill the 480; 224 have 16 black ones above and below
    qk7_line_scaler #( .H_TOTAL ( 795 ), .V_TOTAL ( 526 ), .V_OFFSET ( 36 ) ) u_scaler (
        .i_clk ( w_clk ), .i_rst_n ( r_go ), .i_ce ( r_dot == 2'd1 ), .i_de ( w_scan_de ),
        .i_hsync ( w_scan_hs ), .i_vsync ( w_scan_vs ), .i_rgb ( w_scan_rgb ),
        .i_pclk ( w_clk_25 ), .i_prst_n ( w_rst25_n ), .o_rgb ( w_dvi_rgb ),
        .o_hsync ( w_dvi_hs ), .o_vsync ( w_dvi_vs ), .o_de ( w_dvi_de ), .o_resync ( ));

    qk7_dvi_out u_dvi (
        .i_clk ( w_clk_25 ), .i_clk_5x ( w_clk_125 ), .i_rst_n ( w_rst25_n ),
        .i_rgb ( w_dvi_rgb ), .i_hsync ( w_dvi_hs ), .i_vsync ( w_dvi_vs ), .i_de ( w_dvi_de ),
        .o_tmds_clk_p, .o_tmds_clk_n, .o_tmds_d_p, .o_tmds_d_n);

    //-----------------------------------------------------------------------------------
    // Sound. adau1761_out for its I2S: a frame is the SCSP's sample; the codec it would set up
    // is not here, and is told it was taken.
    //-----------------------------------------------------------------------------------
    wire signed [15:0]    w_vol_l, w_vol_r;
    logic signed [15:0]   r_aud_l, r_aud_r;
    wire                  w_scl_oen;

    zedboard_volume #( .CLK_HZ ( CLK_HZ ) ) u_volume (
        .i_clk ( w_clk ), .i_mode ( w_sw3 ), .i_up ( w_usb_p1[0] ), .i_down ( w_usb_p1[1] ),
        .i_left ( w_snd_l ), .i_right ( w_snd_r ), .o_left ( w_vol_l ), .o_right ( w_vol_r ),
        .o_level ( ), .o_bar ( ));
    always_ff @(posedge w_clk) begin r_aud_l <= w_vol_l; r_aud_r <= w_vol_r; end

    adau1761_out #( .WAIT_CLKS ( 690_000 ), .SCL_DIV ( 340 ), .FRAME_CLKS ( 1298 ), .PLL_ENA ( 1'b1 ),
                    .PLL_X ( 2 ), .PLL_R ( 4 ), .PLL_N ( 476 ), .PLL_M ( 649 ), .AVERAGE ( 1'b0 ) )
    u_i2s (
        .i_clk ( w_clk ), .i_rst_n ( r_run ), .i_left ( r_aud_l ), .i_right ( r_aud_r ),
        .o_bclk ( o_i2s_bck ), .o_lrclk ( o_i2s_lck ), .o_sdata ( o_i2s_din ),
        .o_scl_oen ( w_scl_oen ), .i_scl ( w_scl_oen ), .o_sda_oen ( ), .i_sda ( 1'b0 ),
        .o_ready ( ), .o_error ( ));
    assign o_i2s_sck = 1'b0;

    //-----------------------------------------------------------------------------------
    // What JTAG reads (ss/sw/ss_read.tcl), and the LEDs
    //-----------------------------------------------------------------------------------
    logic                 r_m_ran, r_s_ran;     // Past the reset vector; the slave's PC moved
    logic [31:0]          r_s_pc0, r_clocks;
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_port_err_s = '0;     // From the controller's clock
    logic [24:0]          r_blink = '0;
    logic [2:0]           r_led   = '0;         // {D7, D3, D2}
    wire                  w_bad = w_ld_none || w_ld_err || w_sv_err || w_wr_err || w_ddr_err || r_port_err_s[1];
    wire  [31:0]          w_status = {w_sv_err, w_sv_busy, w_sv_pend, |w_sv_nblk, w_sv_count, w_ld_err_code, r_no_card, w_reading, w_ld_loaded, w_ld_none, w_ld_wrong,
                                      w_ld_err, w_wr_err, r_port_err_s[1], 1'b0,
                                      1'b0, |w_usb_present, r_run, w_clk352, r_s_ran, r_m_ran, r_go, w_ddr_err};

    always_ff @(posedge w_clk) begin : RESULTS
        r_port_err_s <= {r_port_err_s[0], w_port_err};
        r_blink      <= r_blink + 25'd1;
        if (!r_go) begin
            r_m_ran <= 1'b0; r_s_ran <= 1'b0; r_s_pc0 <= w_s_pc; r_clocks <= '0;
        end
        else begin
            r_clocks <= r_clocks + 32'd1;
            if (w_m_pc[31:10] != 22'd0) r_m_ran <= 1'b1;
            if (w_s_pc != r_s_pc0)      r_s_ran <= 1'b1;
        end
        case (w_remote[1:0])
            2'd0:    r_res <= {w_s_pc, w_m_pc};
            2'd1:    r_res <= {w_ce_count, w_status};
            2'd2:    r_res <= {r_clocks, w_status};
            default: r_res <= {w_frames, w_crc};
        endcase
        r_led <= {w_frames[5], w_bad ? r_blink[24] : (w_reading || w_sv_busy), r_go};
    end : RESULTS
    assign {o_led_d7_n, o_led_d3_n, o_led_d2_n} = ~r_led;

    wire                  w_unused_ok = &{1'b0, w_owner, w_remote[63:28], w_remote[15:11], w_remote[7:2]};

endmodule : ss_qk7_top
`default_nettype wire
