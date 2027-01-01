//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_core_tb.sv
//  Module:      ss_qk7_core_tb
//  Description:
//      hdl/ss_qk7_core.sv as the board runs it, the DDR modelled
//      (iadtm_ip/units/consoles/ss/hvl/ss_axi_ddr_model.sv). The DDR starts as the
//      card or JTAG leaves it: +BIOS=<file> at H'0200_0000 and +WRAMH=<file> at H'0220_0000, raw
//      bytes (make sim gives the dual test, sw/cpu/dual.S, and its WRAM-H words).
//
//      Checks:
//        core_dual   the dual test passes: STAT_M = 1, STAT_S = 0, SDONE = 2; with
//                   +TEST=scu the BIOS is sw/cpu/scu.S (Saturn Gate 4: the SCU's DMA,
//                   timers and DSP), which passes with its STAT_M (WRAM-H H'10C) = 1;
//                   with +TEST=scu_probe the SCU probe (sw/scu_probe, started by
//                   sw/cpu/wramh_boot.S) runs until its log says DONE, and WRAM-H
//                   H'C_0000-H'D_2FFF (its log and RAM dumps) goes to scu_probe_ram.bin
//                   as raw bytes, for scu_probe_log.py
//        core_pad    with +TEST=pad the BIOS is sw/cpu/pad.S (Saturn Gate 9 step 3), and the
//                   bench is two USB controllers in zedboard_usb_pad's order: for each of
//                   its cases (none; each of four groups of buttons on player 1 and its
//                   complement, so that every two buttons differ in one case; Select with
//                   L and R; player 2; both) the words the program reads (WRAM-H H'150
//                   and H'154) must be each port's status byte and the standard pad's two
//                   data bytes as the SMPC manual's table 3.10 lays them out (pressed =
//                   0), for the buttons that the Mega Drive layout (doc/SS_GATE9.md,
//                   decision 1) gives, written out here by name
//        core_cart   with +TEST=cart the BIOS is sw/cpu/cart.S (Saturn Gate 12) and +CART=0, 1, 2
//                   the slot: it passes (WRAM-H H'10C = 1) with that cartridge's ID at H'110,
//                   and the DDR holds the RAM's bytes at +6 MB + the Saturn's address
//        core_tone   with +TEST=tone the BIOS is sw/cpu/snd_pcm.S with sw/snd/snd_tone.s
//                   attached (SS_TEST=tone, Gate 7 step 6): after its STAT_M (WRAM-H H'10C) = 1, 1.2 million
//                   clocks of o_snd_l / o_snd_r are a tone (500 changes or more, peak
//                   4,000 or more), left = right, and HP2 has seen reads and writes
//        core_ddr    no AXI protocol error, no address outside the model, no o_ddr_err, on
//                   HP0 and on HP2 (sound RAM, Gate 7 step 6)
//        core_ce     the clock enables: i_ce_sys never on two clocks in a row, at
//                   427 in 910 clocks, 26.855 MHz (o_clk352 is 0 after reset); i_ce_dot on every fourth
//                   i_ce_sys; i_ce_scsp 512 in 1298 clocks (22.574 MHz, a sample in the
//                   codec's frame), i_ce_68k with each (bus states);
//                   i_ce_smpc at 4 MHz. Each count within 2 of the exact rate's over
//                   the run.
//      +CLK352=1 holds o_clk352 at 1 from reset (as CKCHG352 would leave it): i_ce_sys
//      then comes on every other clock (28.616 MHz for the console's 28.6364).
//      +DDR_RLAT=, +DDR_RGAP=, +DDR_WLAT=, +DDR_JITTER= set the model's latencies;
//      +TIMEOUT= the clocks to wait for the test (default 6,000,000).
//  Date:        2026-12-27 (the XC7K325T board's core)
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_core_tb;
    localparam real    FAB_HZ = 100.0e6 * 11.375 / 19.875;
    localparam logic [31:0] BASE = 32'h0200_0000, WH = 32'h20_0000;
    localparam int     SHARED = 32'h100 / 4;
    localparam int     I_SDONE = SHARED + 5, I_STAT_M = SHARED + 6, I_STAT_S = SHARED + 7;
    localparam int     I_SCU_STAT = SHARED + 3, I_SCU_PHASE = SHARED + 4;    // scu.S
    localparam int     I_LOG = 32'hC_0000 / 4, N_DUMP = 32'h1_3000 / 4;      // scu_probe

    logic clk = 1'b0, rst_n = 1'b0;
    logic [11:0] usb_p1 = '0, usb_p2 = '0;
    logic [1:0]  usb_on = '0, cart_kind = '0;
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
    logic [31:0] h2_araddr;
    logic [5:0]  h2_arid;
    logic [3:0]  h2_arlen;
    logic [1:0]  h2_arsize;
    logic [1:0]  h2_arburst;
    logic        h2_arvalid;
    logic        h2_arready;
    logic [63:0] h2_rdata;
    logic [5:0]  h2_rid;
    logic [1:0]  h2_rresp;
    logic        h2_rlast;
    logic        h2_rvalid;
    logic        h2_rready;
    logic [31:0] h2_awaddr;
    logic [5:0]  h2_awid;
    logic [3:0]  h2_awlen;
    logic [1:0]  h2_awsize;
    logic [1:0]  h2_awburst;
    logic        h2_awvalid;
    logic        h2_awready;
    logic [63:0] h2_wdata;
    logic [5:0]  h2_wid;
    logic [7:0]  h2_wstrb;
    logic        h2_wlast;
    logic        h2_wvalid;
    logic        h2_wready;
    logic [5:0]  h2_bid;
    logic [1:0]  h2_bresp;
    logic        h2_bvalid;
    logic        h2_bready;
    logic [15:0] snd_l, snd_r;
    logic [31:0] m_pc, s_pc, ce_count;
    logic [1:0]  owner;

    ss_qk7_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_reset_btn(1'b0),
        .i_usb_p1(usb_p1), .i_usb_p2(usb_p2), .i_usb_on(usb_on), .i_cart_kind(cart_kind), .i_area(4'h4),
        .i_bk_adr('0), .i_bk_we(1'b0), .i_bk_wdat('0), .o_bk_rdat(), .o_bk_dirty(), .i_bk_clean(1'b0),
        .o_cdb_on(), .o_cdb_cmd(), .o_cdb_cr(), .i_cdb_set(1'b0), .i_cdb_resp(1'b0), .i_cdb_peri(1'b0),
        .i_cdb_cr(64'd0), .i_cdb_hirq(16'd0), .i_cdb_rd_more(1'b0), .i_cdb_rd_valid(1'b0), .i_cdb_rd_data(16'd0),
        .o_cdb_rd_take(), .o_cdb_wr_valid(), .o_cdb_wr_data(), .i_cdb_wr_ready(1'b1),
        .o_ddr_err(ddr_err), .o_clk352(clk352), .o_m_pc(m_pc), .o_s_pc(s_pc),
        .o_bus_owner(owner), .o_ce_count(ce_count), .o_snd_l(snd_l), .o_snd_r(snd_r),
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

    // Sound RAM on HP2 (Gate 7 step 6)
    ss_axi_ddr_model #(.BASE(BASE + 32'h40_0000), .BYTES(1 << 19)) u_smem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(h2_araddr), .i_arid(h2_arid), .i_arlen(h2_arlen), .i_arsize(h2_arsize),
        .i_arburst(h2_arburst), .i_arvalid(h2_arvalid), .o_arready(h2_arready),
        .o_rdata(h2_rdata), .o_rid(h2_rid), .o_rresp(h2_rresp), .o_rlast(h2_rlast),
        .o_rvalid(h2_rvalid), .i_rready(h2_rready),
        .i_awaddr(h2_awaddr), .i_awid(h2_awid), .i_awlen(h2_awlen), .i_awsize(h2_awsize),
        .i_awburst(h2_awburst), .i_awvalid(h2_awvalid), .o_awready(h2_awready),
        .i_wdata(h2_wdata), .i_wid(h2_wid), .i_wstrb(h2_wstrb), .i_wlast(h2_wlast),
        .i_wvalid(h2_wvalid), .o_wready(h2_wready),
        .o_bid(h2_bid), .o_bresp(h2_bresp), .o_bvalid(h2_bvalid), .i_bready(h2_bready));

    ss_axi_ddr_model #(.BASE(BASE), .BYTES(10 << 20)) u_mem (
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
        if (fd == 0) $fatal(1, "ss_qk7_core_tb: cannot open %s", file);
        c = $fgetc(fd);
        while (c >= 0) begin
            u_mem.mem[ofs + 32'(n)] = 8'(c);
            n++;
            c = $fgetc(fd);
        end
        $fclose(fd);
        $display("ss_qk7_core_tb: %s, %0d bytes at %08x", file, n, BASE + ofs);
    endtask

    function automatic logic [31:0] wh_rd(input int i);
        return {u_mem.mem[WH + 32'(4 * i)], u_mem.mem[WH + 32'(4 * i + 1)],
                u_mem.mem[WH + 32'(4 * i + 2)], u_mem.mem[WH + 32'(4 * i + 3)]};
    endfunction

    // The clock enables
    longint n_clk = 0, n_sys = 0, n_dot = 0, n_scsp = 0, n_68k = 0, n_smpc = 0;
    int     sys_since_dot = 0;
    logic   sys_q = 1'b0, scsp_q = 1'b0;   // the multicycle paths need both (the XDC)
    always @(posedge clk) if (rst_n) begin
        n_clk++;
        if (dut.r_ce_sys && sys_q) fail("core_ce: i_ce_sys on two clocks in a row");
        sys_q <= dut.r_ce_sys;
        if (dut.r_ce_sys) begin n_sys++; sys_since_dot++; end
        if (dut.r_ce_dot) begin
            n_dot++;
            if (!dut.r_ce_sys || sys_since_dot != 4) fail("core_ce: i_ce_dot not on every fourth i_ce_sys");
            sys_since_dot = 0;
        end
        if (dut.r_ce_scsp) n_scsp++;
        if (dut.r_ce_scsp && scsp_q) fail("core_ce: i_ce_scsp on two clocks in a row");
        scsp_q <= dut.r_ce_scsp;
        if (dut.r_ce_68k) n_68k++;
        if (dut.r_ce_68k != dut.r_ce_scsp) fail("core_ce: i_ce_68k not with i_ce_scsp");
        if (dut.r_ce_smpc) n_smpc++;
    end

    task automatic rate(input string name, input longint n, input real hz);
        real want = real'(n_clk) * hz / FAB_HZ;
        $display("check core_ce: %-5s %0d in %0d clocks (%.1f wanted): %.4f MHz",
                 name, n, n_clk, want, real'(n) * FAB_HZ / real'(n_clk) / 1.0e6);
        if (real'(n) < want - 2.0 || real'(n) > want + 2.0) fail({"core_ce: ", name});
    endtask

    //-----------------------------------------------------------------------------------
    // +TEST=pad: what a USB controller's buttons must read as (zedboard_usb_pad's order:
    // [11] Start [10] Select [9] R [8] L [7] X [6] Y [5] A [4] B [3] Right [2] Left
    // [1] Down [0] Up). Decision 1: Y = A, B = B, A = C, L = X, X = Y, R = Z; with Select,
    // L = L and R = R. Table 3.10: 1st data bits 7-0 Right, Left, Down, Up, Start, A, C, B;
    // 2nd data bits 7-3 R, X, Y, Z, L, bits 2-0 1; pressed = 0. A port: H'F1 and the two
    // bytes, or H'F0 and H'FFFF when empty.
    //-----------------------------------------------------------------------------------
    localparam int U_UP = 0, U_DOWN = 1, U_LEFT = 2, U_RIGHT = 3, U_B = 4, U_A = 5, U_Y = 6,
                   U_X = 7, U_L = 8, U_R = 9, U_SELECT = 10, U_START = 11;
    function automatic logic [31:0] pad_word(input logic [11:0] u, input logic on);
        logic sel = u[U_SELECT];
        logic s_right = u[U_RIGHT], s_left = u[U_LEFT], s_down = u[U_DOWN], s_up = u[U_UP];
        logic s_start = u[U_START];
        logic s_a = u[U_Y], s_b = u[U_B], s_c = u[U_A];
        logic s_x = u[U_L] && !sel, s_y = u[U_X], s_z = u[U_R] && !sel;
        logic s_l = u[U_L] && sel, s_r = u[U_R] && sel;
        logic [7:0] d1 = ~{s_right, s_left, s_down, s_up, s_start, s_a, s_c, s_b};
        logic [7:0] d2 = ~{s_r, s_x, s_y, s_z, s_l, 3'b000};
        if (!on) return 32'h00F0_FFFF;
        return {8'h00, 8'hF1, d1, d2};
    endfunction
    localparam int I_PAD1 = 32'h150 / 4, I_PAD2 = 32'h154 / 4, I_NREAD = 32'h158 / 4;

    task automatic pad_case(input logic [11:0] p1, input logic [11:0] p2, input logic [1:0] on,
                            input string name);
        int unsigned n0, k = 0;
        logic [31:0] w1, w2, e1 = pad_word(p1, on[0]), e2 = pad_word(p2, on[1]);
        usb_p1 = p1; usb_p2 = p2; usb_on = on;
        n0 = wh_rd(I_NREAD);
        while (wh_rd(I_NREAD) < n0 + 2 && k < 4_000_000) begin @(posedge clk); k++; end
        w1 = wh_rd(I_PAD1); w2 = wh_rd(I_PAD2);
        $display("check core_pad: %-28s P1 %03x P2 %03x on %b: read %08x %08x, want %08x %08x",
                 name, p1, p2, on, w1, w2, e1, e2);
        if (k >= 4_000_000) fail({"core_pad: no reads, ", name});
        if (w1 != e1 || w2 != e2) fail({"core_pad: ", name});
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
        void'($value$plusargs("CART=%d", cart_kind));
        #1;                                     // after the model clears its memory
        if (bios == "") $fatal(1, "ss_qk7_core_tb: +BIOS=<file> is needed");
        load(bios, 0);
        if (wramh != "") load(wramh, WH);
        $display("ss_qk7_core_tb: DDR latency: first beat %0d, between beats %0d, write %0d, jitter %0d",
                 u_mem.rlat, u_mem.rgap, u_mem.wlat, u_mem.jitter);
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        if (test == "scu_probe") begin
            int fd;
            while (wh_rd(I_LOG + 2) != 32'hFF && clocks < timeout) begin
                @(posedge clk);
                clocks++;
                if (clocks % 4000000 == 0)
                    $display("ss_qk7_core_tb: %0d clocks, probe step %0h, %0d records",
                             clocks, wh_rd(I_LOG + 2), wh_rd(I_LOG + 3));
            end
            $display("check core_scu_probe: step %0h, %0d records after %0d clocks (%.3f ms)",
                     wh_rd(I_LOG + 2), wh_rd(I_LOG + 3), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_LOG + 2) != 32'hFF) fail("core_scu_probe");
            fd = $fopen("scu_probe_ram.bin", "wb");
            for (int i = 0; i < N_DUMP; i++) begin
                automatic logic [31:0] w;
                w = wh_rd(I_LOG + i);
                $fwrite(fd, "%c%c%c%c", w[31:24], w[23:16], w[15:8], w[7:0]);
            end
            $fclose(fd);
        end else if (test == "pad") begin
            // the first read, then the cases
            while (wh_rd(I_SCU_STAT) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            if (wh_rd(I_SCU_STAT) != 1) fail($sformatf("core_pad: STAT_M %08x", wh_rd(I_SCU_STAT)));
            pad_case(12'h000, 12'h000, 2'b00, "no controllers");
            pad_case(12'h000, 12'h000, 2'b01, "player 1, nothing pressed");
            // every button gets a 4-bit code; group g presses those with bit g set
            begin
                int code [12] = '{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12};
                for (int g = 0; g < 4; g++) begin
                    logic [11:0] p = '0;
                    for (int b = 0; b < 12; b++) p[b] = code[b][g];
                    p[U_SELECT] = 1'b0;         // Select changes L and R: alone below
                    pad_case(p, 12'h000, 2'b01, $sformatf("player 1, group %0d", g));
                    pad_case(~p & ~(12'(1) << U_SELECT), 12'h000, 2'b01,
                             $sformatf("player 1, group %0d's others", g));
                end
            end
            pad_case(12'(1) << U_SELECT, 12'h000, 2'b01, "player 1, Select alone");
            pad_case((12'(1) << U_SELECT) | (12'(1) << U_L), 12'h000, 2'b01, "player 1, Select and L");
            pad_case((12'(1) << U_SELECT) | (12'(1) << U_R), 12'h000, 2'b01, "player 1, Select and R");
            pad_case(12'h000, (12'(1) << U_B) | (12'(1) << U_DOWN), 2'b10, "player 2 alone");
            pad_case((12'(1) << U_A) | (12'(1) << U_UP), (12'(1) << U_START) | (12'(1) << U_X),
                     2'b11, "both players");
        end else if (test == "tone") begin
            // SS_TEST=tone (Gate 7 step 6): the master starts the 68000 on snd_tone.s
            // (loaded into sound RAM, HP2, through the B-bus), which plays C4 at once;
            // 1.2 million clocks (21 ms, 900 samples) of o_snd must be a tone, L = R
            int changes, lr_diff, peak;
            logic [15:0] last;
            changes = 0; lr_diff = 0; peak = 0; last = '0;
            while (wh_rd(I_SCU_STAT) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            repeat (1_200_000) begin
                @(posedge clk);
                if (snd_l != last) begin
                    changes++;
                    if (snd_l != snd_r) lr_diff++;
                    if ($signed(snd_l) > peak) peak = $signed(snd_l);
                    if (-$signed(snd_l) > peak) peak = -$signed(snd_l);
                    last = snd_l;
                end
            end
            $display("check core_tone: STAT_M %08x after %0d clocks; then %0d output changes, peak %0d, left/right differ in %0d",
                     wh_rd(I_SCU_STAT), clocks, changes, peak, lr_diff);
            if (wh_rd(I_SCU_STAT) != 1 || changes < 500 || peak < 4000 || lr_diff != 0 ||
                u_smem.n_writes == 0 || u_smem.n_reads == 0) fail("core_tone");
        end else if (test == "cart") begin
            automatic logic [31:0] id = cart_kind == 2'd1 ? 32'h5A : cart_kind == 2'd2 ? 32'h5C : 32'hFF;
            automatic int ofs [4] = '{0, 32'h10_0000, 32'h20_0000, 32'h3F_FFFC};
            while (wh_rd(I_SCU_STAT) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            $display("check core_cart: cartridge %0d, STAT_M %08x, ID %02x after %0d clocks; address %08x read %08x due %08x",
                     cart_kind, wh_rd(I_SCU_STAT), wh_rd(I_SCU_PHASE), clocks, wh_rd(I_SCU_PHASE + 1),
                     wh_rd(I_SCU_PHASE + 2), wh_rd(I_SCU_PHASE + 3));
            if (wh_rd(I_SCU_STAT) != 1 || wh_rd(I_SCU_PHASE) != id) fail("core_cart");
            for (int k = 0; k < 4; k++) begin   // the walk's values, where they are due
                automatic int a = 32'h60_0000 + ofs[k];
                automatic logic [31:0] got = {u_mem.mem[a], u_mem.mem[a + 1], u_mem.mem[a + 2], u_mem.mem[a + 3]};
                automatic logic [31:0] due = (cart_kind == 2'd2 || (cart_kind == 2'd1 && !k[0])) ? 32'h5A17_C3E8 + ofs[k] : '0;
                if (got != due) fail($sformatf("core_cart: DDR +%h has %h, due %h", a, got, due));
            end
        end else if (test == "scu") begin
            while (wh_rd(I_SCU_STAT) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            repeat (200) @(posedge clk);
            $display("check core_scu: STAT_M %08x at step %0d after %0d clocks (%.3f ms)",
                     wh_rd(I_SCU_STAT), wh_rd(I_SCU_PHASE), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_SCU_STAT) != 1) fail("core_scu");
        end else begin
            while (wh_rd(I_STAT_M) == 0 && wh_rd(I_STAT_S) == 0 && clocks < timeout) begin
                @(posedge clk);
                clocks++;
            end
            repeat (200) @(posedge clk);
            $display("check core_dual: STAT_M %08x STAT_S %08x SDONE %0d after %0d clocks (%.3f ms)",
                     wh_rd(I_STAT_M), wh_rd(I_STAT_S), wh_rd(I_SDONE), clocks,
                     real'(clocks) / FAB_HZ * 1.0e3);
            if (wh_rd(I_STAT_M) != 1 || wh_rd(I_STAT_S) != 0 || wh_rd(I_SDONE) != 2)
                fail("core_dual");
        end
        $display("check core_ddr: %0d AXI reads, %0d writes, %0d protocol, %0d out of range, err %0d; sound RAM (HP2) %0d reads, %0d writes, %0d protocol, %0d out of range",
                 u_mem.n_reads, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad, ddr_err,
                 u_smem.n_reads, u_smem.n_writes, u_smem.n_proto, u_smem.n_bad);
        if (u_mem.n_proto != 0 || u_mem.n_bad != 0 || ddr_err || u_smem.n_proto != 0 ||
            u_smem.n_bad != 0) fail("core_ddr");
        if (clk352 != (clk352_on != 0)) fail("core_ce: o_clk352");
        if (ce_count != 32'(n_sys)) fail("core_ce: o_ce_count");
        sys_hz = clk352_on != 0 ? FAB_HZ / 2.0 : FAB_HZ * 427.0 / 910.0;
        rate("sys",  n_sys,  sys_hz);
        rate("dot",  n_dot,  sys_hz / 4.0);
        rate("scsp", n_scsp, FAB_HZ * 512.0 / 1298.0);
        rate("68k",  n_68k,  FAB_HZ * 512.0 / 1298.0);
        rate("smpc", n_smpc, 4.0e6);
        if (errors != 0) $fatal(1, "ss_qk7_core_tb: %0d failures", errors);
        $display("ss_qk7_core_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
