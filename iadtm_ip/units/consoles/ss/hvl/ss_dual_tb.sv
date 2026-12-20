//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_dual_tb.sv
//  Module:      ss_dual_tb
//  Description:
//      Saturn Gate 3 step 1 (doc/SS_GATE3.md): the master and slave SH-2 on the C-bus,
//      on the whole ss top. The BIOS slot holds sw/cpu/dual.S (+ROM=<hex>), which the
//      master runs first and the slave once the SMPC's SSHON lets it out of reset; the
//      two pass values back and forth through WRAM-H, waking each other with MINIT and
//      SINIT. WRAM-H and WRAM-L are modelled here; each C-bus memory cycle is answered
//      0 to +LAT fabric clocks after it appears. i_ce_sys comes every 2 to 2 + CE_GAP
//      clocks (+CE_GAP), and +CACHE=1 makes the program turn both caches on. +TRACE=1
//      prints every memory cycle.
//
//      +DDR=1 (Gate 3 step 4): the C-bus memories are instead ss_ddr and
//      ss_axi_ddr_model, the PS DDR as the ZedBoard reaches it through HP0, with the
//      model's latency (+DDR_RLAT, +DDR_RGAP, +DDR_WLAT, +DDR_JITTER). The ROM is loaded
//      into the model and the shared words read from it.
//
//      Named checks:
//        dual_result     the master's status is 1 (both rounds passed), the slave's 0,
//                        and the slave finished two rounds
//        dual_slave_off  the slave makes no bus request while the SMPC holds it off,
//                        and the SMPC let it out exactly twice
//        dual_init       36 MINIT and 36 SINIT writes (32 + 4 exchanges)
//        dual_hold       a memory cycle doesn't change while it waits for ready
//        dual_ddr        (+DDR=1) the bridge saw no AXI error, the model no protocol
//                        error or address out of range
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_dual_tb;
`include "ss_defs.svh"

    localparam int SHARED = 32'h100 / 4;        // WRAM-H longword index of the words
    localparam int I_SDONE = SHARED + 5, I_STAT_M = SHARED + 6, I_STAT_S = SHARED + 7;
    localparam int I_CFG = SHARED + 8;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int unsigned ce_gap = 0, lat = 0, cache = 0, timeout = 4000000, trace = 0, ddr = 0;
    initial void'($value$plusargs("DDR=%d", ddr));
    string rom_file = "dual.hex";

    // i_ce_sys: one clock in 2 to 2 + ce_gap. The other enables as in ss_tb.
    logic ce_sys = 1'b0;
    int   ce_wait = 0;
    always @(negedge clk) begin
        if (ce_wait == 0) begin
            ce_sys  = 1'b1;
            ce_wait = 1 + int'($urandom_range(0, ce_gap));
        end else begin
            ce_sys  = 1'b0;
            ce_wait--;
        end
    end
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce_dot = n[0], ce_scsp = n[0], ce_68k = (n[1:0] == 2'd3);
    wire ce_smpc = (n[3:0] == 4'd15);

    logic        v1_req, v1_we, v1_gnt, v1_rvalid, v1_rlast;
    logic [19:3] v1_adr;
    logic [3:0]  v1_len;
    logic [63:0] v1_wdat, v1_rdat;
    logic [7:0]  v1_wstrb;
    logic        clk352, cmem_req, cmem_we, cart_req, cart_we;
    logic        s_req, s_we, cd_req, cd_we, sec_req, pix_ce, hs, vs, de, smp_ce;
    logic [4:0]  cmem_rgn, cart_rgn;
    logic [19:0] cmem_ofs;
    logic [24:0] cart_ofs;
    logic [3:0]  cmem_be, cart_be;
    logic [31:0] cmem_wdat, cart_wdat, sec_lba, m_pc, s_pc;
    logic [18:0] s_adr, cd_adr;
    logic [1:0]  s_be, cd_be, owner;
    logic [15:0] s_wdat, cd_wdat, snd_l, snd_r;
    logic [7:0]  r, g, b;
    logic        cmem_ready = 1'b0;
    logic [31:0] cmem_rdat = '0;
    logic        cmem_burst, d_ready, d_err;
    logic [31:0] d_rdat;
    wire         cmem_ready_in = ddr ? d_ready : cmem_ready;
    wire  [31:0] cmem_rdat_in  = ddr ? d_rdat  : cmem_rdat;

    ss dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat),
        .o_cmem_burst(cmem_burst),
        .i_cmem_ready(cmem_ready_in), .i_cmem_rdat(cmem_rdat_in),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(32'hFFFF_FFFF),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_req), .i_smem_rdat(16'h0),
        .o_cdmem_req(cd_req), .o_cdmem_adr(cd_adr), .o_cdmem_we(cd_we),
        .o_cdmem_be(cd_be), .o_cdmem_wdat(cd_wdat), .i_cdmem_ready(cd_req),
        .i_cdmem_rdat(16'h0),
        .o_sec_req(sec_req), .o_sec_lba(sec_lba), .i_sec_ack(1'b0), .i_sec_valid(1'b0),
        .i_sec_dat(8'h0), .i_sec_done(1'b0), .i_disc_present(1'b0),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de),
        .o_smp_ce(smp_ce), .o_snd_l(snd_l), .o_snd_r(snd_r),
        .i_pad1(16'h0), .i_pad2(16'h0), .i_reset_btn(1'b0),
        .o_m_pc(m_pc), .o_s_pc(s_pc), .o_bus_owner(owner));

    ss_v1mem_model u_v1mem (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(v1_req), .i_we(v1_we), .i_adr(v1_adr),
        .i_len(v1_len), .i_wdat(v1_wdat), .i_wstrb(v1_wstrb), .o_gnt(v1_gnt),
        .o_rvalid(v1_rvalid), .o_rlast(v1_rlast), .o_rdat(v1_rdat));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    // Memories: BIOS (512 KB), WRAM-L and WRAM-H (1 MB each); backup RAM reads 0.
    logic [31:0] bios  [131072];
    logic [31:0] wraml [262144];
    logic [31:0] wramh [262144];

    function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] d,
                                          input logic [3:0] be);
        for (int k = 0; k < 4; k++) if (be[k]) old[8*k +: 8] = d[8*k +: 8];
        return old;
    endfunction

    int cycles = 0;
    initial begin
        logic [4:0] rg; logic [19:0] of; logic w; logic [3:0] be; logic [31:0] d;
        forever begin
            @(negedge clk);
            cmem_ready = 1'b0;
            if (cmem_req && !ddr) begin
                rg = cmem_rgn; of = cmem_ofs; w = cmem_we; be = cmem_be; d = cmem_wdat;
                repeat ($urandom_range(0, lat)) begin
                    @(negedge clk);
                    if (!cmem_req || cmem_rgn != rg || cmem_ofs != of || cmem_we != w ||
                        cmem_be != be || (w && cmem_wdat != d)) fail("dual_hold");
                end
                cmem_rdat = '0;
                case (rg)
                    SS_RGN_BIOS:  cmem_rdat = bios[of[18:2]];
                    SS_RGN_WRAML: if (w) wraml[of[19:2]] = merge(wraml[of[19:2]], d, be);
                                  else   cmem_rdat = wraml[of[19:2]];
                    SS_RGN_WRAMH: if (w) wramh[of[19:2]] = merge(wramh[of[19:2]], d, be);
                                  else   cmem_rdat = wramh[of[19:2]];
                    default: ;
                endcase
                cmem_ready = 1'b1;
                cycles++;
                if (trace) $display("mem %0t owner %0d rgn %0d ofs %05x %s be %x %08x",
                                    $time, owner, rg, of, w ? "W" : "R", be,
                                    w ? d : cmem_rdat);
            end
        end
    end

    // +DDR=1: the bridge and the DDR model (WRAM-H at H'0220_0000).
    localparam logic [31:0] DDR_BASE = 32'h0200_0000, WH = 32'h20_0000;
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;

    ss_ddr #(.BIOS_BASE(DDR_BASE), .WRAML_BASE(DDR_BASE + 32'h10_0000),
             .WRAMH_BASE(DDR_BASE + WH), .BACKUP_BASE(DDR_BASE + 32'h30_0000)) u_ddr (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(d_err),
        .i_req(cmem_req && ddr != 0), .i_rgn(cmem_rgn), .i_ofs(cmem_ofs), .i_we(cmem_we),
        .i_be(cmem_be), .i_wdat(cmem_wdat), .i_burst(cmem_burst), .o_ready(d_ready),
        .o_rdat(d_rdat),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    ss_axi_ddr_model #(.BASE(DDR_BASE), .BYTES(4 << 20)) u_mem (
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

    // The cycle on ss's side holds until ready (dual_hold), and the cycles count.
    logic [4:0]  h_rg; logic [19:0] h_of; logic h_w; logic [3:0] h_be; logic [31:0] h_d;
    logic        h_on = 1'b0;
    always @(posedge clk) if (ddr != 0 && rst_n) begin
        if (h_on && (!cmem_req || cmem_rgn != h_rg || cmem_ofs != h_of || cmem_we != h_w ||
                     cmem_be != h_be || (h_w && cmem_wdat != h_d))) fail("dual_hold");
        h_on <= cmem_req && !d_ready;
        h_rg <= cmem_rgn; h_of <= cmem_ofs; h_w <= cmem_we; h_be <= cmem_be; h_d <= cmem_wdat;
        if (d_ready) cycles++;
        if (trace && d_ready)
            $display("mem %0t owner %0d rgn %0d ofs %05x %s be %x %08x", $time, owner,
                     cmem_rgn, cmem_ofs, cmem_we ? "W" : "R", cmem_be,
                     cmem_we ? cmem_wdat : d_rdat);
    end

    // A shared word: the bench's WRAM-H, or the DDR model's bytes (big-endian).
    function automatic logic [31:0] wh_rd(input int i);
        if (ddr == 0) return wramh[i];
        return {u_mem.mem[WH + 32'(4 * i)], u_mem.mem[WH + 32'(4 * i + 1)],
                u_mem.mem[WH + 32'(4 * i + 2)], u_mem.mem[WH + 32'(4 * i + 3)]};
    endfunction

    task automatic wh_wr(input int i, input logic [31:0] v);
        wramh[i] = v;
        for (int k = 0; k < 4; k++) u_mem.mem[WH + 32'(4 * i + k)] = v[31 - 8*k -: 8];
    endtask

    // The slave and the SMPC; MINIT and SINIT writes.
    int slave_on_edges = 0, minit = 0, sinit = 0;
    logic slave_on_q = 1'b0;
    always @(posedge clk) if (rst_n) begin
        if (!dut.r_s_rst_n && dut.w_m_req[2]) fail("dual_slave_off: a request while off");
        if (dut.w_slave_on && !slave_on_q) slave_on_edges++;
        slave_on_q <= dut.w_slave_on;
        if (dut.w_c_req && dut.w_c_we && dut.w_c_ready) begin
            if (dut.w_rgn == SS_RGN_MINIT) minit++;
            if (dut.w_rgn == SS_RGN_SINIT) sinit++;
        end
    end

    initial begin
        int clocks = 0;
        void'($value$plusargs("CE_GAP=%d", ce_gap));
        void'($value$plusargs("LAT=%d", lat));
        void'($value$plusargs("CACHE=%d", cache));
        void'($value$plusargs("TIMEOUT=%d", timeout));
        void'($value$plusargs("ROM=%s", rom_file));
        void'($value$plusargs("TRACE=%d", trace));
        for (int k = 0; k < 131072; k++) bios[k] = '0;
        for (int k = 0; k < 262144; k++) begin wraml[k] = '0; wramh[k] = '0; end
        $readmemh(rom_file, bios);
        for (int k = 0; k < 131072; k++)
            for (int b = 0; b < 4; b++) u_mem.mem[4 * k + b] = bios[k][31 - 8*b -: 8];
        wh_wr(I_CFG, cache);
        $display("ss_dual_tb: ROM %s, CE_GAP %0d, LAT %0d, CACHE %0d, DDR %0d",
                 rom_file, ce_gap, lat, cache, ddr);
        if (ddr != 0)
            $display("ss_dual_tb: DDR latency: first beat %0d, between beats %0d, write %0d, jitter %0d",
                     u_mem.rlat, u_mem.rgap, u_mem.wlat, u_mem.jitter);
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        while (wh_rd(I_STAT_M) == 0 && wh_rd(I_STAT_S) == 0 && clocks < timeout) begin
            @(posedge clk);
            clocks++;
        end
        repeat (200) @(posedge clk);
        $display("check dual_result: STAT_M %08x STAT_S %08x SDONE %0d after %0d clocks, %0d memory cycles",
                 wh_rd(I_STAT_M), wh_rd(I_STAT_S), wh_rd(I_SDONE), clocks, cycles);
        if (wh_rd(I_STAT_M) != 1 || wh_rd(I_STAT_S) != 0 || wh_rd(I_SDONE) != 2)
            fail("dual_result");
        if (ddr != 0) begin
            $display("check dual_ddr: %0d AXI reads, %0d writes, %0d protocol, %0d out of range, err %0d",
                     u_mem.n_reads, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad, d_err);
            if (u_mem.n_proto != 0 || u_mem.n_bad != 0 || d_err) fail("dual_ddr");
        end
        $display("check dual_slave_off: the slave let out %0d times", slave_on_edges);
        if (slave_on_edges != 2 || dut.w_slave_on) fail("dual_slave_off");
        $display("check dual_init: %0d MINIT, %0d SINIT", minit, sinit);
        if (minit != 36 || sinit != 36) fail("dual_init");
        if (errors != 0) $fatal(1, "ss_dual_tb: %0d failures", errors);
        $display("ss_dual_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
