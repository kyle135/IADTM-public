//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_hp0_zedboard.sv
//  Module:      ss_hp0_zedboard
//  Description:
//      Saturn Gate 3 step 4 (iadtm_ip/units/consoles/ss/doc/SS_GATE3.md): measures the
//      PS DDR's latency through S_AXI_HP0 on a ZedBoard, at the Saturn's fabric clock
//      (57.23 MHz, D7), with hdl/ss_hp0_probe.sv. Loaded by `make probe_program` (xsdb:
//      ps7_init, the bitstream, ps7_post_config); `make probe_read` starts runs and
//      prints the results through the PS GPIO's EMIO pins (sw/ss_hp0_probe.tcl):
//        EMIO 2:0 (from the PS) pick the result, EMIO 3 rising starts a run;
//        EMIO 63:0 (to the PS) show the result.
//      With PROBE_HP1 defined it measures S_AXI_HP1 instead (`make probe_bit PROBE_HP=1`,
//      Gate 6 step 2).
//      The probe also runs once as the PS releases the PL.
//      LEDs: LD0 a run has finished, LD1 an error (a mismatch, a bad response or no
//      answer), LD2 the PS has released the PL (FCLK_RESET0_N), LD7 blinks (the clock
//      runs).
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_hp0_zedboard
(   input  wire          i_clk_100,             // 100 MHz GCLK
    output logic [7:0]   o_led                  // LD7-LD0
);
    // Clock: 57.23 MHz from the 100 MHz GCLK (VCO 1137.5 MHz / 19.875), as Gate 2's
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

    // AXI
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;
    logic        w_fclk_resetn;
    logic [63:0] w_res, w_gpio;

`ifdef PROBE_HP1
    ss_zedboard_ps7 u_ps7 (                     // the probe on HP1, HP0 idle
        .i_aclk(w_clk),
        .i_h0_araddr('0), .i_h0_arid('0), .i_h0_arlen('0),
        .i_h0_arsize('0), .i_h0_arburst('0), .i_h0_arvalid('0),
        .o_h0_arready(), .o_h0_rdata(), .o_h0_rid(),
        .o_h0_rresp(), .o_h0_rlast(), .o_h0_rvalid(),
        .i_h0_rready('0), .i_h0_awaddr('0), .i_h0_awid('0),
        .i_h0_awlen('0), .i_h0_awsize('0), .i_h0_awburst('0),
        .i_h0_awvalid('0), .o_h0_awready(), .i_h0_wdata('0),
        .i_h0_wid('0), .i_h0_wstrb('0), .i_h0_wlast('0),
        .i_h0_wvalid('0), .o_h0_wready(), .o_h0_bid(),
        .o_h0_bresp(), .o_h0_bvalid(), .i_h0_bready('0),
        .i_h1_araddr(araddr), .i_h1_arid(arid), .i_h1_arlen(arlen),
        .i_h1_arsize(arsize), .i_h1_arburst(arburst), .i_h1_arvalid(arvalid),
        .o_h1_arready(arready), .o_h1_rdata(rdata), .o_h1_rid(rid),
        .o_h1_rresp(rresp), .o_h1_rlast(rlast), .o_h1_rvalid(rvalid),
        .i_h1_rready(rready), .i_h1_awaddr(awaddr), .i_h1_awid(awid),
        .i_h1_awlen(awlen), .i_h1_awsize(awsize), .i_h1_awburst(awburst),
        .i_h1_awvalid(awvalid), .o_h1_awready(awready), .i_h1_wdata(wdata),
        .i_h1_wid(wid), .i_h1_wstrb(wstrb), .i_h1_wlast(wlast),
        .i_h1_wvalid(wvalid), .o_h1_wready(wready), .o_h1_bid(bid),
        .o_h1_bresp(bresp), .o_h1_bvalid(bvalid), .i_h1_bready(bready),
        .o_fclk_resetn(w_fclk_resetn), .i_gpio(w_res), .o_gpio(w_gpio));
`else
    zedboard_ps7_hp0 u_ps7 (
        .i_aclk(w_clk),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp), .o_rlast(rlast),
        .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid), .o_wready(wready),
        .o_bid(bid), .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready),
        .o_fclk_resetn(w_fclk_resetn), .i_gpio(w_res), .o_gpio(w_gpio));
`endif

    // Reset: the MMCM locked and the PS's FCLK_RESET0_N, both synchronised.
    /* verilator lint_off PROCASSINIT */
    logic [2:0]  r_rs = '0;
    logic [3:0]  r_g_s [2];
    logic [25:0] r_blink = '0;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge w_clk) begin
        r_rs     <= {r_rs[1:0], w_locked && w_fclk_resetn};
        r_g_s[0] <= w_gpio[3:0];
        r_g_s[1] <= r_g_s[0];
        r_blink  <= r_blink + 26'd1;
    end

    logic w_done, w_err;
    ss_hp0_probe u_probe (
        .i_clk(w_clk), .i_rst_n(r_rs[2]), .i_start(r_g_s[1][3]), .i_sel(r_g_s[1][2:0]),
        .o_res(w_res), .o_done(w_done), .o_err(w_err),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    always_ff @(posedge w_clk)
        o_led <= {r_blink[25], 4'd0, r_rs[2], w_err, w_done};

    wire unused = &{1'b0, w_gpio[63:4]};
endmodule
`default_nettype wire
