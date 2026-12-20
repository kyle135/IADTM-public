//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_zed_core_tb.sv
//  Module:      ss_zed_core_tb
//  Description:
//      hdl/ss_zed_core.sv as the board runs it, the PS DDR modelled
//      (iadtm_ip/units/consoles/ss/hvl/ss_axi_ddr_model.sv). The DDR starts as xsdb
//      leaves it: +BIOS=<file> at H'0200_0000 and +WRAMH=<file> at H'0220_0000, raw
//      bytes (make sim gives the dual test, sw/cpu/dual.S, and its WRAM-H words).
//
//      Checks:
//        zed_dual   the dual test passes: STAT_M = 1, STAT_S = 0, SDONE = 2; with
//                   +TEST=scu the BIOS is sw/cpu/scu.S (Saturn Gate 4: the SCU's DMA,
//                   timers and DSP), which passes with its STAT_M (WRAM-H H'10C) = 1;
//                   with +TEST=scu_probe the SCU probe (sw/scu_probe, started by
//                   sw/cpu/wramh_boot.S) runs until its log says DONE, and WRAM-H
//                   H'C_0000-H'D_2FFF (its log and RAM dumps) goes to scu_probe_ram.bin
//                   as raw bytes, for scu_probe_log.py
//        zed_ddr    no AXI protocol error, no address outside the model, no o_ddr_err
//        zed_ce     the clock enables: i_ce_sys never on two clocks in a row, at
//                   26.8465 MHz (o_clk352 is 0 after reset); i_ce_dot on every fourth
//                   i_ce_sys; i_ce_scsp at 22.5792 MHz, i_ce_68k on every other one;
//                   i_ce_smpc at 4 MHz. Each count within 2 of the exact rate's over
//                   the run.
//      +CLK352=1 holds o_clk352 at 1 from reset (as CKCHG352 would leave it): i_ce_sys
//      then comes on every other clock (28.616 MHz for the console's 28.6364).
//      +DDR_RLAT=, +DDR_RGAP=, +DDR_WLAT=, +DDR_JITTER= set the model's latencies;
//      +TIMEOUT= the clocks to wait for the test (default 6,000,000).
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_zed_core_tb;
    localparam real    FAB_HZ = 100.0e6 * 11.375 / 19.875;
    localparam logic [31:0] BASE = 32'h0200_0000, WH = 32'h20_0000;
    localparam int     SHARED = 32'h100 / 4;
    localparam int     I_SDONE = SHARED + 5, I_STAT_M = SHARED + 6, I_STAT_S = SHARED + 7;
    localparam int     I_SCU_STAT = SHARED + 3, I_SCU_PHASE = SHARED + 4;    // scu.S
    localparam int     I_LOG = 32'hC_0000 / 4, N_DUMP = 32'h1_3000 / 4;      // scu_probe

    logic clk = 1'b0, rst_n = 1'b0;
    always #(1.0e9 / FAB_HZ / 2.0) clk = !clk;

    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;
    logic        ddr_err, clk352;
    logic [31:0] h1_araddr;
    logic [5:0]  h1_arid;
    logic [3:0]  h1_arlen;
    logic [1:0]  h1_arsize;
    logic [1:0]  h1_arburst;
    logic        h1_arvalid;
    logic        h1_arready;
    logic [63:0] h1_rdata;
    logic [5:0]  h1_rid;
    logic [1:0]  h1_rresp;
    logic        h1_rlast;
    logic        h1_rvalid;
    logic        h1_rready;
    logic [31:0] h1_awaddr;
    logic [5:0]  h1_awid;
    logic [3:0]  h1_awlen;
    logic [1:0]  h1_awsize;
    logic [1:0]  h1_awburst;
    logic        h1_awvalid;
    logic        h1_awready;
    logic [63:0] h1_wdata;
    logic [5:0]  h1_wid;
    logic [7:0]  h1_wstrb;
    logic        h1_wlast;
    logic        h1_wvalid;
    logic        h1_wready;
    logic [5:0]  h1_bid;
    logic [1:0]  h1_bresp;
    logic        h1_bvalid;
    logic        h1_bready;
    logic [31:0] m_pc, s_pc, ce_count;
    logic [1:0]  owner;

    ss_zed_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_pad1(16'h0), .i_reset_btn(1'b0),
        .o_ddr_err(ddr_err), .o_clk352(clk352), .o_m_pc(m_pc), .o_s_pc(s_pc),
        .o_bus_owner(owner), .o_ce_count(ce_count),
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
        .i_h1_bresp(h1_bresp), .i_h1_bvalid(h1_bvalid), .o_h1_bready(h1_bready));

    ss_axi_hp_model #(.BASE(BASE + 32'h50_0000)) u_v1mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(h1_araddr), .i_arid(h1_arid), .i_arlen(h1_arlen), .i_arsize(h1_arsize),
        .i_arburst(h1_arburst), .i_arvalid(h1_arvalid), .o_arready(h1_arready), .o_rdata(h1_rdata),
        .o_rid(h1_rid), .o_rresp(h1_rresp), .o_rlast(h1_rlast), .o_rvalid(h1_rvalid),
        .i_rready(h1_rready), .i_awaddr(h1_awaddr), .i_awid(h1_awid), .i_awlen(h1_awlen),
        .i_awsize(h1_awsize), .i_awburst(h1_awburst), .i_awvalid(h1_awvalid), .o_awready(h1_awready),
        .i_wdata(h1_wdata), .i_wid(h1_wid), .i_wstrb(h1_wstrb), .i_wlast(h1_wlast),
        .i_wvalid(h1_wvalid), .o_wready(h1_wready), .o_bid(h1_bid), .o_bresp(h1_bresp),
        .o_bvalid(h1_bvalid), .i_bready(h1_bready));

    ss_axi_ddr_model #(.BASE(BASE), .BYTES(6 << 20)) u_mem (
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
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    // Raw bytes into the model at an offset from BASE
    task automatic load(input string file, input int unsigned ofs);
        int fd, c, n = 0;
        fd = $fopen(file, "rb");
        if (fd == 0) $fatal(1, "ss_zed_core_tb: cannot open %s", file);
        c = $fgetc(fd);
        while (c >= 0) begin
            u_mem.mem[ofs + 32'(n)] = 8'(c);
            n++;
            c = $fgetc(fd);
        end
        $fclose(fd);
        $display("ss_zed_core_tb: %s, %0d bytes at %08x", file, n, BASE + ofs);
    endtask

    function automatic logic [31:0] wh_rd(input int i);
        return {u_mem.mem[WH + 32'(4 * i)], u_mem.mem[WH + 32'(4 * i + 1)],
                u_mem.mem[WH + 32'(4 * i + 2)], u_mem.mem[WH + 32'(4 * i + 3)]};
    endfunction

    // The clock enables
    longint n_clk = 0, n_sys = 0, n_dot = 0, n_scsp = 0, n_68k = 0, n_smpc = 0;
    int     sys_since_dot = 0, scsp_since_68k = 0;
    logic   sys_q = 1'b0;
    always @(posedge clk) if (rst_n) begin
        n_clk++;
        if (dut.r_ce_sys && sys_q) fail("zed_ce: i_ce_sys on two clocks in a row");
        sys_q <= dut.r_ce_sys;
        if (dut.r_ce_sys) begin n_sys++; sys_since_dot++; end
        if (dut.r_ce_dot) begin
            n_dot++;
            if (!dut.r_ce_sys || sys_since_dot != 4) fail("zed_ce: i_ce_dot not on every fourth i_ce_sys");
            sys_since_dot = 0;
        end
        if (dut.r_ce_scsp) begin n_scsp++; scsp_since_68k++; end
        if (dut.r_ce_68k) begin
            n_68k++;
            if (!dut.r_ce_scsp || scsp_since_68k != 2) fail("zed_ce: i_ce_68k not on every other i_ce_scsp");
            scsp_since_68k = 0;
        end
        if (dut.r_ce_smpc) n_smpc++;
    end

    task automatic rate(input string name, input longint n, input real hz);
        real want = real'(n_clk) * hz / FAB_HZ;
        $display("check zed_ce: %-5s %0d in %0d clocks (%.1f wanted): %.4f MHz",
                 name, n, n_clk, want, real'(n) * FAB_HZ / real'(n_clk) / 1.0e6);
        if (real'(n) < want - 2.0 || real'(n) > want + 2.0) fail({"zed_ce: ", name});
    endtask

    initial begin
        string bios = "", wramh = "", test = "dual";
        int unsigned timeout = 6000000, clocks = 0, clk352_on = 0;
        real sys_hz;
        void'($value$plusargs("CLK352=%d", clk352_on));
        if (clk352_on != 0) force dut.o_clk352 = 1'b1;
        void'($value$plusargs("BIOS=%s", bios));
        void'($value$plusargs("WRAMH=%s", wramh));
        void'($value$plusargs("TIMEOUT=%d", timeout));
        void'($value$plusargs("TEST=%s", test));
        #1;                                     // after the model clears its memory
        if (bios == "") $fatal(1, "ss_zed_core_tb: +BIOS=<file> is needed");
        load(bios, 0);
        if (wramh != "") load(wramh, WH);
        $display("ss_zed_core_tb: DDR latency: first beat %0d, between beats %0d, write %0d, jitter %0d",
                 u_mem.rlat, u_mem.rgap, u_mem.wlat, u_mem.jitter);
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        if (test == "scu_probe") begin
            int fd;
            while (wh_rd(I_LOG + 2) != 32'hFF && clocks < timeout) begin
                @(posedge clk);
                clocks++;
                if (clocks % 4000000 == 0)
                    $display("ss_zed_core_tb: %0d clocks, probe step %0h, %0d records",
                             clocks, wh_rd(I_LOG + 2), wh_rd(I_LOG + 3));
            end
            $display("check zed_scu_probe: step %0h, %0d records after %0d clocks (%.3f ms)",
                     wh_rd(I_LOG + 2), wh_rd(I_LOG + 3), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_LOG + 2) != 32'hFF) fail("zed_scu_probe");
            fd = $fopen("scu_probe_ram.bin", "wb");
            for (int i = 0; i < N_DUMP; i++) begin
                automatic logic [31:0] w;
                w = wh_rd(I_LOG + i);
                $fwrite(fd, "%c%c%c%c", w[31:24], w[23:16], w[15:8], w[7:0]);
            end
            $fclose(fd);
        end else if (test == "scu") begin
            while (wh_rd(I_SCU_STAT) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            repeat (200) @(posedge clk);
            $display("check zed_scu: STAT_M %08x at step %0d after %0d clocks (%.3f ms)",
                     wh_rd(I_SCU_STAT), wh_rd(I_SCU_PHASE), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_SCU_STAT) != 1) fail("zed_scu");
        end else begin
            while (wh_rd(I_STAT_M) == 0 && wh_rd(I_STAT_S) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            repeat (200) @(posedge clk);
            $display("check zed_dual: STAT_M %08x STAT_S %08x SDONE %0d after %0d clocks (%.3f ms)",
                     wh_rd(I_STAT_M), wh_rd(I_STAT_S), wh_rd(I_SDONE), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_STAT_M) != 1 || wh_rd(I_STAT_S) != 0 || wh_rd(I_SDONE) != 2)
                fail("zed_dual");
        end
        $display("check zed_ddr: %0d AXI reads, %0d writes, %0d protocol, %0d out of range, err %0d",
                 u_mem.n_reads, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad, ddr_err);
        if (u_mem.n_proto != 0 || u_mem.n_bad != 0 || ddr_err) fail("zed_ddr");
        if (clk352 != (clk352_on != 0)) fail("zed_ce: o_clk352");
        if (ce_count != 32'(n_sys)) fail("zed_ce: o_ce_count");
        sys_hz = clk352_on != 0 ? FAB_HZ / 2.0 : 26.8465e6;
        rate("sys",  n_sys,  sys_hz);
        rate("dot",  n_dot,  sys_hz / 4.0);
        rate("scsp", n_scsp, 22.5792e6);
        rate("68k",  n_68k,  11.2896e6);
        rate("smpc", n_smpc, 4.0e6);
        if (errors != 0) $fatal(1, "ss_zed_core_tb: %0d failures", errors);
        $display("ss_zed_core_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
