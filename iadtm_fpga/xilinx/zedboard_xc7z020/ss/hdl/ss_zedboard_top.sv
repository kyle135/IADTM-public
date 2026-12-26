//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_zedboard_top.sv
//  Module:      ss_zedboard_top
//  Description:
//      The Saturn on the ZedBoard (Saturn Gate 3 step 4): the 57.23 MHz fabric clock
//      (an MMCM from the 100 MHz GCLK, decision D7), the PS7 for its DDR (S_AXI_HP0) and
//      the core (hdl/ss_zed_core.sv). `make program` runs ps7_init, writes the BIOS into
//      the DDR, loads the bitstream and runs ps7_post_config; the PS then releases the
//      fabric (FCLK_RESET0_N) and both SH-2s start from the BIOS.
//
//      The picture is on the VGA port, 4 bits a colour (Gate 5). Sound (Gate 7 step 6):
//      the SCSP through the ADAU1761 codec (line out and headphones) at 44.093 kHz;
//      with SW5 up BTNU / BTND set the volume (3 dB a step) and the LEDs show it as a bar.
//      Sound RAM is on S_AXI_HP2.
//      The pads (Gate 9 step 3): USB controllers in JC (zedboard_usb_pad, the iCESugar
//      PMOD-USBHOST), mapped in ss_zed_core. What can be seen besides:
//        LD0  the DDR has answered with an error or not at all (sticky)
//        LD1  the PS has released the fabric and the MMCM has locked
//        LD2  the master SH-2 has left the reset vector (PC outside the first 1 KB)
//        LD3  the slave SH-2 has run (its PC has changed)
//        LD4  352-dot mode (CKCHG)
//        LD5  the codec is set up (it answered every write)
//        LD6  a USB controller is ready
//        LD7  blinks (the clock runs)
//      BTNC is the console's reset button.
//      The scanlines (zedboard_scanlines): with SW6 up every second VGA line is darkened, an
//      interlaced look on the same timing; BTNU / BTND step the amount (16 levels, none to
//      black), and the LEDs show it as a bar (unless SW5 is up: then the buttons and LEDs
//      are the volume's).
//      `make read` (xsdb) reads more through the PS GPIO's EMIO pins: EMIO 1:0 from the
//      PS pick what EMIO 63:0 show:
//        0  {slave PC, master PC}         1  {i_ce_sys count, status}
//        2  {clocks since reset, status}  3  {frames, the last frame's CRC-32}
//      status = {24'd0, LD7..LD0}.
//  Date:        2026-12-25 (Gate 7 step 6: sound)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_zedboard_top
(   input  wire          i_clk_100,             // 100 MHz GCLK
    input  wire          i_btnc,                // BTNC: the console's reset button
    input  wire          i_sw5,                 // SW5 up: the volume
    input  wire          i_sw6,                 // SW6 up: the scanlines
    input  wire          i_btn_u,               // BTNU: darker lines (with SW6)
    input  wire          i_btn_d,               // BTND: lighter lines (with SW6)
    output logic [7:0]   o_led,                 // LD7-LD0
    output logic [3:0]   o_vga_r,               // VGA
    output logic [3:0]   o_vga_g,
    output logic [3:0]   o_vga_b,
    output logic         o_vga_hs,
    output logic         o_vga_vs,
    inout  wire          io_usb1_dp,            // JC2: PMOD-USBHOST USB-1 (top socket) D+
    inout  wire          io_usb1_dn,            // JC8: USB-1 D-
    inout  wire          io_usb2_dp,            // JC1: USB-2 (bottom socket) D+
    inout  wire          io_usb2_dn,            // JC7: USB-2 D-
    output wire          o_ac_mclk,             // ADAU1761: master clock, forwarded
    output wire          o_ac_bclk,
    output wire          o_ac_lrclk,
    output wire          o_ac_sdata,            // To the DACs
    output wire          o_ac_adr0,             // I2C address bits: 1, 1 = 0x3B
    output wire          o_ac_adr1,
    inout  wire          io_ac_scl,
    inout  wire          io_ac_sda
);
    // Clock: 57.23 MHz from the 100 MHz GCLK (VCO 1137.5 MHz / 19.875)
    wire                 w_clk;
    wire                 w_locked;
`ifdef XILINX_VIVADO
    wire                 w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0   ),
        .CLKFBOUT_MULT_F  ( 11.375 ),
        .DIVCLK_DIVIDE    ( 1      ),
        .CLKOUT0_DIVIDE_F ( 19.875 )
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    assign w_clk    = i_clk_100;
    assign w_locked = 1'b1;
`endif

    // AXI: HP0, then HP1 (VDP1's)
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;
    logic [31:0] h1_araddr, h1_awaddr;
    logic [5:0]  h1_arid, h1_rid, h1_awid, h1_wid, h1_bid;
    logic [3:0]  h1_arlen, h1_awlen;
    logic [1:0]  h1_arsize, h1_arburst, h1_rresp, h1_awsize, h1_awburst, h1_bresp;
    logic        h1_arvalid, h1_arready, h1_rlast, h1_rvalid, h1_rready, h1_awvalid, h1_awready;
    logic [63:0] h1_rdata, h1_wdata;
    logic [7:0]  h1_wstrb;
    logic        h1_wlast, h1_wvalid, h1_wready, h1_bvalid, h1_bready;
    logic [31:0] h2_araddr, h2_awaddr;
    logic [5:0]  h2_arid, h2_rid, h2_awid, h2_wid, h2_bid;
    logic [3:0]  h2_arlen, h2_awlen;
    logic [1:0]  h2_arsize, h2_arburst, h2_rresp, h2_awsize, h2_awburst, h2_bresp;
    logic        h2_arvalid, h2_arready, h2_rlast, h2_rvalid, h2_rready, h2_awvalid, h2_awready;
    logic [63:0] h2_rdata, h2_wdata;
    logic [7:0]  h2_wstrb;
    logic        h2_wlast, h2_wvalid, h2_wready, h2_bvalid, h2_bready;
    logic        w_fclk_resetn;
    logic [63:0] r_res, w_gpio;

    ss_zedboard_ps7 u_ps7 (
        .i_aclk(w_clk),
        .i_h0_araddr(araddr), .i_h0_arid(arid), .i_h0_arlen(arlen),
        .i_h0_arsize(arsize), .i_h0_arburst(arburst), .i_h0_arvalid(arvalid),
        .o_h0_arready(arready), .o_h0_rdata(rdata), .o_h0_rid(rid),
        .o_h0_rresp(rresp), .o_h0_rlast(rlast), .o_h0_rvalid(rvalid),
        .i_h0_rready(rready), .i_h0_awaddr(awaddr), .i_h0_awid(awid),
        .i_h0_awlen(awlen), .i_h0_awsize(awsize), .i_h0_awburst(awburst),
        .i_h0_awvalid(awvalid), .o_h0_awready(awready), .i_h0_wdata(wdata),
        .i_h0_wid(wid), .i_h0_wstrb(wstrb), .i_h0_wlast(wlast),
        .i_h0_wvalid(wvalid), .o_h0_wready(wready), .o_h0_bid(bid),
        .o_h0_bresp(bresp), .o_h0_bvalid(bvalid), .i_h0_bready(bready),
        .i_h1_araddr(h1_araddr), .i_h1_arid(h1_arid), .i_h1_arlen(h1_arlen),
        .i_h1_arsize(h1_arsize), .i_h1_arburst(h1_arburst), .i_h1_arvalid(h1_arvalid),
        .o_h1_arready(h1_arready), .o_h1_rdata(h1_rdata), .o_h1_rid(h1_rid),
        .o_h1_rresp(h1_rresp), .o_h1_rlast(h1_rlast), .o_h1_rvalid(h1_rvalid),
        .i_h1_rready(h1_rready), .i_h1_awaddr(h1_awaddr), .i_h1_awid(h1_awid),
        .i_h1_awlen(h1_awlen), .i_h1_awsize(h1_awsize), .i_h1_awburst(h1_awburst),
        .i_h1_awvalid(h1_awvalid), .o_h1_awready(h1_awready), .i_h1_wdata(h1_wdata),
        .i_h1_wid(h1_wid), .i_h1_wstrb(h1_wstrb), .i_h1_wlast(h1_wlast),
        .i_h1_wvalid(h1_wvalid), .o_h1_wready(h1_wready), .o_h1_bid(h1_bid),
        .o_h1_bresp(h1_bresp), .o_h1_bvalid(h1_bvalid), .i_h1_bready(h1_bready),
        .i_h2_araddr(h2_araddr), .i_h2_arid(h2_arid), .i_h2_arlen(h2_arlen),
        .i_h2_arsize(h2_arsize), .i_h2_arburst(h2_arburst), .i_h2_arvalid(h2_arvalid),
        .o_h2_arready(h2_arready), .o_h2_rdata(h2_rdata), .o_h2_rid(h2_rid),
        .o_h2_rresp(h2_rresp), .o_h2_rlast(h2_rlast), .o_h2_rvalid(h2_rvalid),
        .i_h2_rready(h2_rready), .i_h2_awaddr(h2_awaddr), .i_h2_awid(h2_awid),
        .i_h2_awlen(h2_awlen), .i_h2_awsize(h2_awsize), .i_h2_awburst(h2_awburst),
        .i_h2_awvalid(h2_awvalid), .o_h2_awready(h2_awready), .i_h2_wdata(h2_wdata),
        .i_h2_wid(h2_wid), .i_h2_wstrb(h2_wstrb), .i_h2_wlast(h2_wlast),
        .i_h2_wvalid(h2_wvalid), .o_h2_wready(h2_wready), .o_h2_bid(h2_bid),
        .o_h2_bresp(h2_bresp), .o_h2_bvalid(h2_bvalid), .i_h2_bready(h2_bready),
        .o_fclk_resetn(w_fclk_resetn), .i_gpio(r_res), .o_gpio(w_gpio));

    // Reset: the MMCM locked and the PS's FCLK_RESET0_N, both synchronised. The
    // button and the EMIO select are synchronised too.
    /* verilator lint_off PROCASSINIT */
    logic [2:0]  r_rs = '0;
    logic [2:0]  r_btn = '0;
    logic [1:0]  r_sw6 = '0;
    logic [1:0]  r_sw5 = '0;
    logic [1:0]  r_g_s [2];
    logic [25:0] r_blink = '0;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge w_clk) begin
        r_rs     <= {r_rs[1:0], w_locked && w_fclk_resetn};
        r_btn    <= {r_btn[1:0], i_btnc};
        r_sw6    <= {r_sw6[0], i_sw6};
        r_sw5    <= {r_sw5[0], i_sw5};
        r_g_s[0] <= w_gpio[1:0];
        r_g_s[1] <= r_g_s[0];
        r_blink  <= r_blink + 26'd1;
    end

    // The USB controllers: player 1 and 2, pressed = 1 (zedboard_usb_pad)
    logic [11:0] w_usb_p1, w_usb_p2;
    logic [1:0]  w_usb_present;
    logic        w_usb_two;
    zedboard_usb_pad u_usb_pad (
        .i_clk_100  ( i_clk_100     ),
        .i_clk      ( w_clk         ),
        .io_usb1_dp ( io_usb1_dp    ),
        .io_usb1_dn ( io_usb1_dn    ),
        .io_usb2_dp ( io_usb2_dp    ),
        .io_usb2_dn ( io_usb2_dn    ),
        .o_pad1     (               ),
        .o_pad2     (               ),
        .o_present  ( w_usb_present ),
        .o_p1       ( w_usb_p1      ),
        .o_p2       ( w_usb_p2      ),
        .o_two      ( w_usb_two     ));

    logic        w_ddr_err, w_clk352;
    logic [3:0]  w_vga_r, w_vga_g, w_vga_b;
    logic        w_vga_hs, w_vga_vs;
    logic [7:0]  w_scan_bar;
    logic [31:0] w_m_pc, w_s_pc, w_ce_count, w_crc, w_frames;
    logic [1:0]  w_owner;
    logic [15:0] w_snd_l, w_snd_r;
    ss_zed_core u_core (
        .i_clk(w_clk), .i_rst_n(r_rs[2]), .i_reset_btn(r_btn[2]),
        .i_usb_p1(w_usb_p1), .i_usb_p2(w_usb_p2), .i_usb_on({w_usb_two, |w_usb_present}),
        .o_ddr_err(w_ddr_err), .o_clk352(w_clk352), .o_m_pc(w_m_pc), .o_s_pc(w_s_pc),
        .o_bus_owner(w_owner), .o_ce_count(w_ce_count),
        .o_crc(w_crc), .o_frames(w_frames), .o_vga_r(w_vga_r), .o_vga_g(w_vga_g),
        .o_vga_b(w_vga_b), .o_vga_hs(w_vga_hs), .o_vga_vs(w_vga_vs),
        .o_snd_l(w_snd_l), .o_snd_r(w_snd_r),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready),
        .o_h1_araddr(h1_araddr), .o_h1_arid(h1_arid), .o_h1_arlen(h1_arlen),
        .o_h1_arsize(h1_arsize), .o_h1_arburst(h1_arburst), .o_h1_arvalid(h1_arvalid),
        .i_h1_arready(h1_arready), .i_h1_rdata(h1_rdata), .i_h1_rid(h1_rid),
        .i_h1_rresp(h1_rresp), .i_h1_rlast(h1_rlast), .i_h1_rvalid(h1_rvalid),
        .o_h1_rready(h1_rready), .o_h1_awaddr(h1_awaddr), .o_h1_awid(h1_awid),
        .o_h1_awlen(h1_awlen), .o_h1_awsize(h1_awsize), .o_h1_awburst(h1_awburst),
        .o_h1_awvalid(h1_awvalid), .i_h1_awready(h1_awready), .o_h1_wdata(h1_wdata),
        .o_h1_wid(h1_wid), .o_h1_wstrb(h1_wstrb), .o_h1_wlast(h1_wlast),
        .o_h1_wvalid(h1_wvalid), .i_h1_wready(h1_wready), .i_h1_bid(h1_bid),
        .i_h1_bresp(h1_bresp), .i_h1_bvalid(h1_bvalid), .o_h1_bready(h1_bready),
        .o_h2_araddr(h2_araddr), .o_h2_arid(h2_arid), .o_h2_arlen(h2_arlen),
        .o_h2_arsize(h2_arsize), .o_h2_arburst(h2_arburst), .o_h2_arvalid(h2_arvalid),
        .i_h2_arready(h2_arready), .i_h2_rdata(h2_rdata), .i_h2_rid(h2_rid),
        .i_h2_rresp(h2_rresp), .i_h2_rlast(h2_rlast), .i_h2_rvalid(h2_rvalid),
        .o_h2_rready(h2_rready), .o_h2_awaddr(h2_awaddr), .o_h2_awid(h2_awid),
        .o_h2_awlen(h2_awlen), .o_h2_awsize(h2_awsize), .o_h2_awburst(h2_awburst),
        .o_h2_awvalid(h2_awvalid), .i_h2_awready(h2_awready), .o_h2_wdata(h2_wdata),
        .o_h2_wid(h2_wid), .o_h2_wstrb(h2_wstrb), .o_h2_wlast(h2_wlast),
        .o_h2_wvalid(h2_wvalid), .i_h2_wready(h2_wready), .i_h2_bid(h2_bid),
        .i_h2_bresp(h2_bresp), .i_h2_bvalid(h2_bvalid), .o_h2_bready(h2_bready));

    // The scanlines. The core gives no DE: a line of the console is two VGA lines, so the
    // lines from the vertical sync to the picture are always an even number.
    zedboard_scanlines #(
        .CLK_HZ         ( 57_232_704        ),
        .W              ( 4                 ),
        .USE_DE         ( 1'b0              ),
        .HS_ODD         ( 1'b1              )
    ) u_scanlines (                             // SW6 up: BTNU / BTND, 16 levels
        .i_clk          ( w_clk             ),
        .i_mode         ( i_sw6             ),
        .i_up           ( i_btn_u && !r_sw5[1] ),  // with SW5 up they are the volume's
        .i_down         ( i_btn_d && !r_sw5[1] ),
        .i_rgb          ( {w_vga_r, w_vga_g, w_vga_b} ),
        .i_hsync        ( w_vga_hs          ),
        .i_vsync        ( w_vga_vs          ),
        .i_de           ( 1'b0              ),
        .o_rgb          ( {o_vga_r, o_vga_g, o_vga_b} ),
        .o_hsync        ( o_vga_hs          ),
        .o_vsync        ( o_vga_vs          ),
        .o_de           (                   ),
        .o_level        (                   ),
        .o_bar          ( w_scan_bar        ));

    // Sound: the SCSP's samples, the volume (SW5 up: BTNU / BTND, 3 dB a step), then the
    // codec on the fabric clock. Its frame is FRAME_CLKS = 1298 clocks, the SCSP's sample
    // (ss_zed_core's i_ce_scsp), so they keep step: 44.093 kHz. MCLK is half the fabric
    // clock (28.62 MHz, an ODDR from a flop that toggles); the codec's PLL makes 1024 x fs
    // from it: MCLK / 3 x (4 + 476 / 649) = 1024 x 57.2327 MHz / 1298.
    wire signed [15:0]   w_vol_l, w_vol_r;
    wire  [7:0]          w_vol_bar;
    logic signed [15:0]  r_aud_l, r_aud_r;
    wire                 w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;
    zedboard_volume #(
        .CLK_HZ         ( 57_232_704        )
    ) u_volume (
        .i_clk          ( w_clk             ),
        .i_mode         ( i_sw5             ),
        .i_up           ( i_btn_u           ),
        .i_down         ( i_btn_d           ),
        .i_left         ( w_snd_l           ),
        .i_right        ( w_snd_r           ),
        .o_left         ( w_vol_l           ),
        .o_right        ( w_vol_r           ),
        .o_level        (                   ),
        .o_bar          ( w_vol_bar         ));
    always_ff @(posedge w_clk) begin
        r_aud_l <= w_vol_l;
        r_aud_r <= w_vol_r;
    end
    adau1761_out #(
        .WAIT_CLKS      ( 690_000           ),  // 12 ms
        .SCL_DIV        ( 340               ),  // 84 kHz SCL
        .FRAME_CLKS     ( 1298              ),
        .PLL_ENA        ( 1'b1              ),
        .PLL_X          ( 2                 ),
        .PLL_R          ( 4                 ),
        .PLL_N          ( 476               ),
        .PLL_M          ( 649               ),
        .AVERAGE        ( 1'b0              )   // the frame is the SCSP's sample
    ) u_codec (
        .i_clk          ( w_clk             ),
        .i_rst_n        ( r_rs[2]           ),
        .i_left         ( r_aud_l           ),
        .i_right        ( r_aud_r           ),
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
    /* verilator lint_off PROCASSINIT */
    logic                r_mclk = 1'b0;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge w_clk) r_mclk <= !r_mclk;
`ifdef XILINX_VIVADO
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (     // MCLK: half the fabric clock
        .C ( w_clk ), .CE ( 1'b1 ), .D1 ( r_mclk ), .D2 ( r_mclk ), .R ( 1'b0 ),
        .S ( 1'b0 ), .Q ( o_ac_mclk ));
`else
    assign o_ac_mclk = r_mclk;
`endif

    // Progress: the master past the reset vector; the slave's PC has changed
    logic        r_m_ran, r_s_ran;
    logic [31:0] r_s_pc0, r_clocks;
    always_ff @(posedge w_clk) begin
        if (!r_rs[2]) begin
            r_m_ran <= 1'b0; r_s_ran <= 1'b0; r_s_pc0 <= w_s_pc; r_clocks <= '0;
        end else begin
            r_clocks <= r_clocks + 32'd1;
            if (w_m_pc[31:10] != 22'd0) r_m_ran <= 1'b1;
            if (w_s_pc != r_s_pc0)      r_s_ran <= 1'b1;
        end
    end

    logic [7:0] w_status;
    assign w_status = {r_blink[25], |w_usb_present, w_ac_ready && !w_ac_error, w_clk352, r_s_ran,
                       r_m_ran, r_rs[2], w_ddr_err};

    always_ff @(posedge w_clk) begin
        o_led <= r_sw5[1] ? w_vol_bar : r_sw6[1] ? w_scan_bar : w_status;
        case (r_g_s[1])
            2'd0:    r_res <= {w_s_pc, w_m_pc};
            2'd1:    r_res <= {w_ce_count, 24'd0, w_status};
            2'd2:    r_res <= {r_clocks, 24'd0, w_status};
            default: r_res <= {w_frames, w_crc};
        endcase
    end

    wire unused = &{1'b0, w_gpio[63:2], w_owner};
endmodule
`default_nettype wire
