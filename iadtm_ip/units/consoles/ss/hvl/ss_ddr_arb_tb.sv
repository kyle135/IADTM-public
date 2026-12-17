//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_ddr_arb_tb.sv
//  Module:      ss_ddr_arb_tb
//  Description:
//      Self-checking testbench for ss_ddr_arb in front of ss_ddr and
//      ss_axi_ddr_model (random latency): three requesters at once, each as its real
//      source makes cycles (the request held until ready; the C-bus drops it for a
//      clock, a 16-bit port may present its next cycle on the clock after ready, as
//      ss_b16 does). C-bus cycles go to WRAM-L and WRAM-H, with line fills; sound
//      cycles to all of sound RAM; VDP1 cycles to VRAM and both framebuffers. The
//      references are byte arrays in the Saturn's byte order.
//
//      Named checks:
//        arb_read    every read returns the reference's bytes (32 or 16 bits)
//        arb_layout  at the end, every byte of WRAM-L, WRAM-H, sound RAM and VDP1's
//                    1 MB in the model equals the reference at its base + offset
//        arb_ready   a ready goes to one port at a time, and only to one requesting
//        arb_fair    a waiting port sees at most two other grants before its own, and
//                    every port finishes its cycles
//        arb_solo    with the other two ports quiet, a C-bus request reaches ss_ddr on
//                    its first clock
//        arb_axi     the model saw no protocol error and no out-of-range address
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_ddr_arb_tb;
`include "ss_defs.svh"

    localparam logic [31:0] BASE = 32'h0200_0000;
    localparam int          SNDO = 32'h40_0000;    // offsets of the memories in the model
    localparam int          V1O  = 32'h50_0000;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int unsigned n_cycles = 6000;                   // per port

    // The three ports
    logic        c_req = 1'b0, c_we = 1'b0, c_burst = 1'b0, c_ready;
    logic [4:0]  c_rgn = SS_RGN_WRAML;
    logic [19:0] c_ofs = '0;
    logic [3:0]  c_be = '0;
    logic [31:0] c_wdat = '0, c_rdat;
    logic        s_req = 1'b0, s_we = 1'b0, s_ready;
    logic [18:0] s_adr = '0;
    logic [1:0]  s_be = '0;
    logic [15:0] s_wdat = '0, s_rdat;
    logic        v_req = 1'b0, v_we = 1'b0, v_ready;
    logic [19:0] v_adr = '0;
    logic [1:0]  v_be = '0;
    logic [15:0] v_wdat = '0, v_rdat;

    // ss_ddr's port
    logic        m_req, m_we, m_burst, m_ready, err;
    logic [4:0]  m_rgn;
    logic [19:0] m_ofs;
    logic [3:0]  m_be;
    logic [31:0] m_wdat, m_rdat;

    // AXI
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;

    ss_ddr_arb dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_c_req(c_req), .i_c_rgn(c_rgn), .i_c_ofs(c_ofs), .i_c_we(c_we), .i_c_be(c_be),
        .i_c_wdat(c_wdat), .i_c_burst(c_burst), .o_c_ready(c_ready), .o_c_rdat(c_rdat),
        .i_s_req(s_req), .i_s_adr(s_adr), .i_s_we(s_we), .i_s_be(s_be),
        .i_s_wdat(s_wdat), .o_s_ready(s_ready), .o_s_rdat(s_rdat),
        .i_v_req(v_req), .i_v_adr(v_adr), .i_v_we(v_we), .i_v_be(v_be),
        .i_v_wdat(v_wdat), .o_v_ready(v_ready), .o_v_rdat(v_rdat),
        .o_req(m_req), .o_rgn(m_rgn), .o_ofs(m_ofs), .o_we(m_we), .o_be(m_be),
        .o_wdat(m_wdat), .o_burst(m_burst), .i_ready(m_ready), .i_rdat(m_rdat));

    ss_ddr u_ddr (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(err),
        .i_req(m_req), .i_rgn(m_rgn), .i_ofs(m_ofs), .i_we(m_we), .i_be(m_be),
        .i_wdat(m_wdat), .i_burst(m_burst), .o_ready(m_ready), .o_rdat(m_rdat),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    ss_axi_ddr_model #(.BASE(BASE), .BYTES(6 << 20), .RLAT(6), .RGAP(1), .WLAT(4),
                       .JITTER(3)) u_mem (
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

    // The references, in the Saturn's byte order
    logic [7:0] ref_wl  [1024 * 1024];
    logic [7:0] ref_wh  [1024 * 1024];
    logic [7:0] ref_snd [512 * 1024];
    logic [7:0] ref_v1  [1024 * 1024];

    // Offsets in a few windows so that reads find written data
    function automatic logic [19:0] f_win(input int bits);
        logic [19:0] o;
        o = 20'($urandom_range(0, 511)) << 1;
        case ($urandom_range(0, 3))
            0: ;
            1: o = o + 20'h0_7C00;
            2: o = o + 20'h4_0000;              // VDP1: buffer 0
            default: o = o + 20'hF_FC00;        // the top (VDP1: buffer 1)
        endcase
        return o & 20'((1 << bits) - 1);
    endfunction

    bit solo = 1'b0;                            // the sound and VDP1 ports stay quiet
    bit c_done = 1'b0, s_done = 1'b0, v_done = 1'b0;
    int n_solo = 0;

    // The C-bus requester
    task automatic c_cyc(input logic w, input logic [4:0] g, input logic [19:0] o,
                         input logic [3:0] b, input logic [31:0] d, input logic bu,
                         output logic [31:0] q);
        @(posedge clk);
        c_req <= 1'b1; c_we <= w; c_rgn <= g; c_ofs <= o; c_be <= b; c_wdat <= d;
        c_burst <= bu;
        #1;
        if (solo) begin
            n_solo++;
            if (!(m_req && m_rgn == g && m_ofs == o && m_burst == bu))
                fail("arb_solo: the C-bus request did not reach ss_ddr on its first clock");
        end
        do @(negedge clk); while (!c_ready);
        q = c_rdat;
        @(posedge clk);
        c_req <= 1'b0; c_we <= 1'b0; c_burst <= 1'b0;
    endtask

    function automatic logic [7:0] c_ref(input logic [4:0] g, input logic [19:0] o);
        return g == SS_RGN_WRAML ? ref_wl[o] : ref_wh[o];
    endfunction

    task automatic c_run(input int n);
        logic [31:0] q, d, e;
        logic [19:0] o, ok;
        logic [4:0]  g;
        logic [3:0]  b;
        for (int i = 0; i < n; i++) begin
            g = $urandom_range(0, 1) == 1 ? SS_RGN_WRAML : SS_RGN_WRAMH;
            o = f_win(20) & 20'hF_FFFC;
            unique case ($urandom_range(0, 3))
                0: begin
                    do b = 4'($urandom); while (b == 4'd0);
                    d = $urandom;
                    c_cyc(1'b1, g, o, b, d, 1'b0, q);
                    for (int k = 0; k < 4; k++)
                        if (b[3 - k]) begin
                            if (g == SS_RGN_WRAML) ref_wl[o + 20'(k)] = d[31 - 8*k -: 8];
                            else                   ref_wh[o + 20'(k)] = d[31 - 8*k -: 8];
                        end
                end
                1, 2: begin
                    c_cyc(1'b0, g, o, 4'hF, 32'h0, 1'b0, q);
                    for (int k = 0; k < 4; k++) e[31 - 8*k -: 8] = c_ref(g, o + 20'(k));
                    if (q !== e) fail($sformatf("arb_read: C-bus rgn %0d %05x read %08x, expected %08x", g, o, q, e));
                end
                default: for (int j = 1; j <= 4; j++) begin
                    ok = {o[19:4], 2'(o[3:2] + 2'(j)), 2'b00};
                    c_cyc(1'b0, g, ok, 4'hF, 32'h0, 1'b1, q);
                    for (int k = 0; k < 4; k++) e[31 - 8*k -: 8] = c_ref(g, ok + 20'(k));
                    if (q !== e) fail($sformatf("arb_read: C-bus fill rgn %0d %05x read %08x, expected %08x", g, ok, q, e));
                end
            endcase
        end
    endtask

    // The 16-bit requesters: the next cycle may come on the clock after ready
    initial begin : snd
        logic [18:0] a;
        logic [15:0] d, e;
        logic [1:0]  b;
        logic        w;
        do @(posedge clk); while (!rst_n);
        for (int i = 0; i < n_cycles; i++) begin
            a = 19'(f_win(19));
            w = 1'($urandom_range(0, 1));
            do b = 2'($urandom); while (b == 2'd0);
            d = 16'($urandom);
            s_req <= 1'b1; s_we <= w; s_adr <= a; s_be <= w ? b : 2'b11; s_wdat <= d;
            do @(negedge clk); while (!s_ready);
            if (w) begin
                if (b[1]) ref_snd[a]      = d[15:8];
                if (b[0]) ref_snd[a + 1'b1] = d[7:0];
            end else begin
                e = {ref_snd[a], ref_snd[a + 1'b1]};
                if (s_rdat !== e) fail($sformatf("arb_read: sound %05x read %04x, expected %04x", a, s_rdat, e));
            end
            @(posedge clk);
            // a gap of a clock, or the next cycle at once (as ss_b16's odd half)
            if (i == n_cycles - 1 || $urandom_range(0, 1) == 1) begin
                s_req <= 1'b0; s_we <= 1'b0;
                @(posedge clk);
            end
        end
        s_done = 1'b1;
    end

    initial begin : vdp1
        logic [19:0] a;
        logic [15:0] d, e;
        logic [1:0]  b;
        logic        w;
        do @(posedge clk); while (!rst_n);
        for (int i = 0; i < n_cycles; i++) begin
            a = f_win(20);
            w = 1'($urandom_range(0, 1));
            do b = 2'($urandom); while (b == 2'd0);
            d = 16'($urandom);
            v_req <= 1'b1; v_we <= w; v_adr <= a; v_be <= w ? b : 2'b11; v_wdat <= d;
            do @(negedge clk); while (!v_ready);
            if (w) begin
                if (b[1]) ref_v1[a]      = d[15:8];
                if (b[0]) ref_v1[a + 1'b1] = d[7:0];
            end else begin
                e = {ref_v1[a], ref_v1[a + 1'b1]};
                if (v_rdat !== e) fail($sformatf("arb_read: VDP1 %05x read %04x, expected %04x", a, v_rdat, e));
            end
            @(posedge clk);
            // a gap of a clock, or the next cycle at once (as ss_b16's odd half)
            if (i == n_cycles - 1 || $urandom_range(0, 1) == 1) begin
                v_req <= 1'b0; v_we <= 1'b0;
                @(posedge clk);
            end
        end
        v_done = 1'b1;
    end

    // arb_ready and arb_fair
    int skip [3] = '{0, 0, 0};
    int max_skip = 0;
    // sampled mid-clock, where the values are the ones the next edge acts on
    always @(negedge clk) if (rst_n) begin
        if (int'(c_ready) + int'(s_ready) + int'(v_ready) > 1) fail("arb_ready: two readies");
        if ((c_ready && !c_req) || (s_ready && !s_req) || (v_ready && !v_req))
            fail("arb_ready: a ready to a port not requesting");
        if (!dut.r_busy && dut.w_any) begin
            automatic logic [2:0] rq = {v_req, s_req, c_req};
            for (int p = 0; p < 3; p++)
                if (p == int'(dut.w_pick)) skip[p] = 0;
                else if (rq[p]) begin
                    skip[p]++;
                    if (skip[p] > max_skip) max_skip = skip[p];
                end
        end
    end

    initial begin
        logic [31:0] q;
        void'($value$plusargs("CYCLES=%d", n_cycles));
        for (int k = 0; k < 1024 * 1024; k++) begin
            ref_wl[k] = 8'($urandom); ref_wh[k] = 8'($urandom); ref_v1[k] = 8'($urandom);
            u_mem.mem[32'h10_0000 + k] = ref_wl[k];
            u_mem.mem[32'h20_0000 + k] = ref_wh[k];
            u_mem.mem[V1O + k]         = ref_v1[k];
        end
        for (int k = 0; k < 512 * 1024; k++) begin
            ref_snd[k] = 8'($urandom);
            u_mem.mem[SNDO + k] = ref_snd[k];
        end
        $display("ss_ddr_arb_tb: %0d cycles per port", n_cycles);
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;

        c_run(n_cycles);
        c_done = 1'b1;
        wait (s_done && v_done);

        // arb_solo: the C-bus alone
        solo = 1'b1;
        c_run(200);
        if (n_solo == 0) fail("arb_solo: no cycles");

        // arb_layout
        repeat (4) @(posedge clk);
        for (int k = 0; k < 1024 * 1024; k++) begin
            if (u_mem.mem[32'h10_0000 + k] !== ref_wl[k]) begin fail($sformatf("arb_layout: WRAM-L %05x", k)); break; end
            if (u_mem.mem[32'h20_0000 + k] !== ref_wh[k]) begin fail($sformatf("arb_layout: WRAM-H %05x", k)); break; end
            if (u_mem.mem[V1O + k] !== ref_v1[k]) begin fail($sformatf("arb_layout: VDP1 %05x", k)); break; end
        end
        for (int k = 0; k < 512 * 1024; k++)
            if (u_mem.mem[SNDO + k] !== ref_snd[k]) begin fail($sformatf("arb_layout: sound %05x", k)); break; end

        $display("check arb_fair: at most %0d other grants while a port waited", max_skip);
        if (max_skip > 2) fail("arb_fair");
        $display("check arb_axi: %0d reads, %0d writes, %0d protocol, %0d out of range",
                 u_mem.n_reads, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad);
        if (u_mem.n_proto != 0 || u_mem.n_bad != 0 || err) fail("arb_axi");

        if (errors != 0) $fatal(1, "ss_ddr_arb_tb: %0d failures", errors);
        $display("ss_ddr_arb_tb: PASS");
        $finish;
    end

    initial begin
        #500ms;
        $display("stuck: done c%0d s%0d v%0d; req c%0d s%0d v%0d; busy %0d own %0d; ss_ddr state %0d",
                 c_done, s_done, v_done, c_req, s_req, v_req, dut.r_busy, dut.r_own, u_ddr.r_st);
        $fatal(1, "ss_ddr_arb_tb: timeout (arb_fair: a port never finished)");
    end
endmodule
