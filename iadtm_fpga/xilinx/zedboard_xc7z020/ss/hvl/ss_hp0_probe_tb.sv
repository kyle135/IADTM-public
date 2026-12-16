//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_hp0_probe_tb.sv
//  Module:      ss_hp0_probe_tb
//  Description:
//      Self-checking testbench for hdl/ss_hp0_probe.sv (Saturn Gate 3 step 4,
//      iadtm_ip/units/consoles/ss/doc/SS_GATE3.md) on ss_axi_ddr_model. With no jitter
//      the probe must measure the model's own latencies exactly, which also ties the
//      model's parameters to what the probe reports from the board: a board measurement
//      of rd1 = R, gap = G and wr = W is run in simulation as +DDR_RLAT=R +DDR_RGAP=G
//      +DDR_WLAT=W.
//
//      Named checks:
//        probe_lat    without jitter, each latency's min = max = the model's, sum = N x
//                     that (2N for arw), for two settings; the port's accept time (arw,
//                     aww) is 1
//        probe_data   no mismatch and no bad response, o_err 0, o_done 1, one run
//        probe_range  with jitter J, every min and max within [L, L + J]
//        probe_start  a rising i_start runs it again (runs 2)
//        probe_err    a corrupted DDR byte gives a mismatch and o_err
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_hp0_probe_tb;
    localparam int N = 64;
    localparam logic [31:0] BASE = 32'h0200_0000;

    logic clk = 1'b0, rst_n = 1'b0, start = 1'b0;
    always #5 clk = ~clk;
    logic [2:0]  sel = '0;
    logic [63:0] res;
    logic        done, err;

    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;

    ss_hp0_probe #(.BASE(BASE), .N(N)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_start(start), .i_sel(sel), .o_res(res),
        .o_done(done), .o_err(err),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    ss_axi_ddr_model #(.BASE(BASE), .BYTES(4 << 20)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp), .o_rlast(rlast),
        .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid), .o_wready(wready),
        .o_bid(bid), .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    string names [6] = '{"rd1", "rd2", "gap", "wr", "arw", "aww"};

    task automatic get(input int i, output int mn, output int mx, output longint sm);
        sel = 3'(i);
        #1;
        mn = int'(res[63:48]); mx = int'(res[47:32]); sm = longint'(res[31:0]);
    endtask

    task automatic run_once();
        start <= 1'b1;
        repeat (2) @(posedge clk);
        start <= 1'b0;
        @(posedge clk);
        while (!done) @(posedge clk);
    endtask

    // Without jitter: each latency exactly the model's.
    task automatic exact(input int rl, input int rg, input int wl, input int runs);
        int mn, mx; longint sm;
        int want [6];
        u_mem.rlat = rl; u_mem.rgap = rg; u_mem.wlat = wl; u_mem.jitter = 0;
        run_once();
        want = '{rl, rl, rg, wl, 1, 1};
        for (int i = 0; i < 6; i++) begin
            get(i, mn, mx, sm);
            $display("check probe_lat: RLAT %0d RGAP %0d WLAT %0d: %s min %0d max %0d mean %0.2f",
                     rl, rg, wl, names[i], mn, mx, real'(sm) / N);
            if (mn != want[i] || mx != want[i] || sm != longint'(i == 4 ? 2 * N : N) * want[i])
                fail($sformatf("probe_lat %s: %0d/%0d/%0d, expected %0d", names[i], mn, mx,
                               sm, want[i]));
        end
        get(6, mn, mx, sm);
        if (res[63:48] != 16'(N) || res[47:40] != 8'(runs) || !res[32] || res[33])
            fail($sformatf("probe_data: status %h", res));
        get(7, mn, mx, sm);
        if (res != 64'd0 || err) fail($sformatf("probe_data: mismatches/bad %h", res));
    endtask

    initial begin
        int mn, mx; longint sm;
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        // the run after reset, at the model's defaults, then by i_start
        @(posedge clk);
        while (!done) @(posedge clk);
        exact(11, 1, 7, 2);                     // probe_start: the second run
        exact(25, 3, 14, 3);

        // probe_range
        u_mem.rlat = 12; u_mem.rgap = 2; u_mem.wlat = 6; u_mem.jitter = 5;
        run_once();
        begin
            int lo [4] = '{12, 12, 2, 6};
            for (int i = 0; i < 4; i++) begin
                get(i, mn, mx, sm);
                $display("check probe_range: %s min %0d max %0d mean %0.2f", names[i], mn,
                         mx, real'(sm) / N);
                if (mn < lo[i] || mx > lo[i] + 5 || mn == mx)
                    fail($sformatf("probe_range %s: %0d..%0d", names[i], mn, mx));
            end
        end

        // probe_err: corrupt one written byte between the write and the reads
        u_mem.jitter = 0;
        start <= 1'b1;
        repeat (2) @(posedge clk);
        start <= 1'b0;
        while (dut.r_ph != 3'd2) @(posedge clk);  // P_RD1: the writes are done
        u_mem.mem[3 * 32'h1040 + 5] = ~u_mem.mem[3 * 32'h1040 + 5];
        while (!done) @(posedge clk);
        get(7, mn, mx, sm);
        $display("check probe_err: %0d mismatches, err %0d", res[63:32], err);
        if (res[63:32] != 32'd2 || !err) fail("probe_err");   // the single and the burst

        if (errors != 0) $fatal(1, "ss_hp0_probe_tb: %0d failures", errors);
        $display("ss_hp0_probe_tb: PASS");
        $finish;
    end

    initial begin
        #20ms;
        $fatal(1, "ss_hp0_probe_tb: timeout");
    end
endmodule
`default_nettype wire
