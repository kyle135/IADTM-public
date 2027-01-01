//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_ddr_tb.sv
//  Module:      ss_ddr_tb
//  Description:
//      Self-checking testbench for ss_ddr alone (Saturn Gate 3 step 4, doc/SS_GATE3.md):
//      random C-bus cycles, driven as ss_cbus makes them (the request held until ready,
//      dropped on the next clock), into ss_ddr and ss_axi_ddr_model (+DDR_JITTER
//      sets random latency). The reference is a byte array per memory in the Saturn's
//      byte order, written from the C-bus side only, so the DDR's layout and lane order
//      are checked by reading the model's bytes back.
//
//      Named checks:
//        ddr_read    every read returns the reference's four bytes (BIOS, WRAM-L,
//                    WRAM-H, backup RAM, the cartridge's four regions); other regions read 0
//        ddr_layout  at the end, every byte of each memory in the model equals the
//                    reference at the region's base + offset
//        ddr_bios    BIOS writes change nothing and answer
//        ddr_fill    a line fill (four reads of one line, from any longword, wrapping)
//                    is one 2-beat AXI burst on a 16-byte boundary (none when the
//                    one before filled the same line); its other three reads answer
//                    on the clock after their request
//        ddr_axi     the model saw no protocol error and no out-of-range address
//        ddr_timeout with nothing answering, a cycle ends after TIMEOUT clocks with
//                    o_err set and read data 0
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_ddr_tb;
`include "ss_defs.svh"

    localparam logic [31:0] BASE = 32'h0200_0000;
    localparam int TMO = 200;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int unsigned n_cycles = 20000;

    // The C-bus side
    logic        req = 1'b0, we = 1'b0, burst = 1'b0;
    logic [4:0]  rgn = '0;
    logic [19:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0;
    logic        ready, err;
    logic [31:0] rdat;

    // AXI
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;

    ss_ddr #(.TIMEOUT(TMO)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(err),
        .i_req(req), .i_rgn(rgn), .i_ofs(ofs), .i_we(we), .i_be(be), .i_wdat(wdat),
        .i_burst(burst), .o_ready(ready), .o_rdat(rdat),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    // A dead slave for ddr_timeout: the bench switches the DUT's inputs to it.
    logic dead = 1'b0;
    logic m_arready, m_rlast, m_rvalid, m_awready, m_wready, m_bvalid;
    logic [63:0] m_rdata;
    logic [1:0]  m_rresp, m_bresp;
    logic [5:0]  m_rid, m_bid;
    assign arready = !dead && m_arready;
    assign rvalid  = !dead && m_rvalid;
    assign awready = !dead && m_awready;
    assign wready  = !dead && m_wready;
    assign bvalid  = !dead && m_bvalid;
    assign rdata = m_rdata; assign rlast = m_rlast; assign rresp = m_rresp;
    assign rid = m_rid; assign bid = m_bid; assign bresp = m_bresp;

    ss_axi_ddr_model #(.BASE(BASE), .BYTES(10 << 20), .RLAT(6), .RGAP(1), .WLAT(4)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid && !dead), .o_arready(m_arready),
        .o_rdata(m_rdata), .o_rid(m_rid), .o_rresp(m_rresp), .o_rlast(m_rlast),
        .o_rvalid(m_rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid && !dead), .o_awready(m_awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid && !dead), .o_wready(m_wready),
        .o_bid(m_bid), .o_bresp(m_bresp), .o_bvalid(m_bvalid), .i_bready(bready));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    // The reference, in the Saturn's byte order
    logic [7:0] ref_bios [512 * 1024];
    logic [7:0] ref_wl   [1024 * 1024];
    logic [7:0] ref_wh   [1024 * 1024];
    logic [7:0] ref_bk   [64 * 1024];
    logic [7:0] ref_ct   [4096 * 1024];          // SS_RGN_CART + 0-3
    function automatic bit is_cart(input logic [4:0] g); return g >= SS_RGN_CART && g <= SS_RGN_CART + 5'd3; endfunction

    function automatic logic [31:0] f_base(input logic [4:0] g);
        case (g)
            SS_RGN_BIOS:   return BASE;
            SS_RGN_WRAML:  return BASE + 32'h10_0000;
            SS_RGN_WRAMH:  return BASE + 32'h20_0000;
            SS_RGN_BACKUP: return BASE + 32'h30_0000;
            default:       return is_cart(g) ? BASE + 32'h60_0000 + (32'(g - SS_RGN_CART) << 20) : 32'hFFFF_FFFF;
        endcase
    endfunction

    function automatic logic [7:0] ref_rd(input logic [4:0] g, input logic [19:0] o);
        case (g)
            SS_RGN_BIOS:   return ref_bios[o[18:0]];
            SS_RGN_WRAML:  return ref_wl[o];
            SS_RGN_WRAMH:  return ref_wh[o];
            SS_RGN_BACKUP: return ref_bk[o[15:0]];
            default:       return is_cart(g) ? ref_ct[{2'(g - SS_RGN_CART), o}] : 8'h00;
        endcase
    endfunction

    task automatic ref_wr(input logic [4:0] g, input logic [19:0] o, input logic [7:0] d);
        case (g)
            SS_RGN_WRAML:  ref_wl[o] = d;
            SS_RGN_WRAMH:  ref_wh[o] = d;
            SS_RGN_BACKUP: ref_bk[o[15:0]] = d;
            default: if (is_cart(g)) ref_ct[{2'(g - SS_RGN_CART), o}] = d;
        endcase
    endtask

    // One cycle as ss_cbus makes it; returns the clocks from the request to ready.
    task automatic cyc(input logic w, input logic [4:0] g, input logic [19:0] o,
                       input logic [3:0] b, input logic [31:0] d, input logic bu,
                       output logic [31:0] q, output int lat);
        @(posedge clk);
        req <= 1'b1; we <= w; rgn <= g; ofs <= o; be <= b; wdat <= d; burst <= bu;
        lat = 0;
        do begin @(posedge clk); lat++; end while (!ready);
        q = rdat;
        req <= 1'b0; we <= 1'b0; burst <= 1'b0;
    endtask

    task automatic check_read(input logic [4:0] g, input logic [19:0] o,
                              input logic [31:0] q);
        logic [31:0] e;
        for (int k = 0; k < 4; k++) e[31 - 8*k -: 8] = ref_rd(g, o + 20'(k));
        if (q !== e)
            fail($sformatf("ddr_read: rgn %0d ofs %05x read %08x, expected %08x", g, o, q, e));
    endtask

    // The AR channel, for ddr_fill
    int n_ar = 0, n_ar_fill = 0;
    always @(posedge clk) if (arvalid && arready) begin
        n_ar++;
        if (arlen == 4'd1) begin
            n_ar_fill++;
            if (araddr[3:0] != 4'd0) fail($sformatf("ddr_fill: burst at %h", araddr));
        end else if (arlen != 4'd0) fail($sformatf("ddr_fill: arlen %0d", arlen));
    end

    function automatic logic [4:0] f_rgn(input int k);
        case (k)
            0: return SS_RGN_BIOS;
            1: return SS_RGN_WRAML;
            2: return SS_RGN_WRAMH;
            3: return SS_RGN_BACKUP;
            5, 6, 7, 8: return SS_RGN_CART + 5'(k - 5);
            default: return SS_RGN_SMPC;
        endcase
    endfunction

    // Offsets stay in a few small windows so reads find written data.
    function automatic logic [19:0] f_ofs(input logic [4:0] g);
        logic [19:0] o;
        o = 20'($urandom_range(0, 255)) << 2;
        case ($urandom_range(0, 2))
            0: ;
            1: o = o + 20'h3_F000;
            default: o = o + 20'hF_F000;
        endcase
        // the high bits above BIOS (512 KB) and backup RAM (64 KB) at random: the
        // bridge must mask them (the C-bus doesn't send them, ss_map masks them first)
        if (g == SS_RGN_BIOS)   o[19] = 1'($urandom);
        if (g == SS_RGN_BACKUP) o[19:16] = 4'($urandom);
        return o;
    endfunction

    initial begin
        logic [31:0] q, d;
        logic [19:0] o;
        logic [4:0]  g;
        logic [3:0]  b;
        int lat, fills = 0, fill_ar0, fill_bursts = 0;
        logic [20:0] last_fill = '1;              // {rgn, line} of the last op, if a fill
        void'($value$plusargs("CYCLES=%d", n_cycles));
        for (int k = 0; k < 512 * 1024; k++) ref_bios[k] = 8'($urandom);
        for (int k = 0; k < 1024 * 1024; k++) begin ref_wl[k] = 8'($urandom); ref_wh[k] = 8'($urandom); end
        for (int k = 0; k < 64 * 1024; k++) ref_bk[k] = 8'($urandom);
        for (int k = 0; k < 4096 * 1024; k++) ref_ct[k] = 8'($urandom);
        // the model starts with the same contents
        for (int k = 0; k < 4096 * 1024; k++) u_mem.mem[32'h60_0000 + k] = ref_ct[k];
        for (int k = 0; k < 512 * 1024; k++) u_mem.mem[k] = ref_bios[k];
        for (int k = 0; k < 1024 * 1024; k++) begin
            u_mem.mem[32'h10_0000 + k] = ref_wl[k];
            u_mem.mem[32'h20_0000 + k] = ref_wh[k];
        end
        for (int k = 0; k < 64 * 1024; k++) u_mem.mem[32'h30_0000 + k] = ref_bk[k];
        $display("ss_ddr_tb: %0d cycles", n_cycles);
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;

        for (int n = 0; n < n_cycles; n++) begin
            g = f_rgn($urandom_range(0, 8));
            o = f_ofs(g);
            unique case ($urandom_range(0, 3))
                0: begin                                        // write
                    // the line buffer empties on a write that reaches the DDR
                    if (g == SS_RGN_WRAML || g == SS_RGN_WRAMH || g == SS_RGN_BACKUP || is_cart(g))
                        last_fill = '1;
                    do b = 4'($urandom); while (b == 4'd0);
                    d = $urandom;
                    cyc(1'b1, g, o, b, d, 1'b0, q, lat);
                    for (int k = 0; k < 4; k++)
                        if (b[3 - k]) ref_wr(g, o + 20'(k), d[31 - 8*k -: 8]);
                end
                1, 2: begin                                     // read
                    if (g != SS_RGN_SMPC) last_fill = '1;   // a read of the DDR
                    cyc(1'b0, g, o, 4'hF, 32'h0, 1'b0, q, lat);
                    check_read(g, o, q);
                end
                default: begin                                  // line fill
                    if (g == SS_RGN_SMPC) g = SS_RGN_WRAMH;
                    fill_ar0 = n_ar_fill;
                    for (int k = 1; k <= 4; k++) begin
                        automatic logic [19:0] ok;
                        ok = {o[19:4], 2'(o[3:2] + 2'(k)), 2'b00};
                        cyc(1'b0, g, ok, 4'hF, 32'h0, 1'b1, q, lat);
                        check_read(g, ok, q);
                        if (k > 1 && lat != 2)
                            fail($sformatf("ddr_fill: read %0d of a fill took %0d clocks", k, lat));
                    end
                    // one burst, or none when the last op filled the same line
                    if (n_ar_fill != fill_ar0 + (last_fill == {g, o[19:4]} ? 0 : 1))
                        fail("ddr_fill: not one burst");
                    if (last_fill != {g, o[19:4]}) fill_bursts++;
                    last_fill = {g, o[19:4]};
                    fills++;
                end
            endcase
        end

        // ddr_bios: a write, then the same bytes read back unchanged
        cyc(1'b1, SS_RGN_BIOS, 20'h00100, 4'hF, 32'h1234_5678, 1'b0, q, lat);
        cyc(1'b0, SS_RGN_BIOS, 20'h00100, 4'hF, 32'h0, 1'b0, q, lat);
        check_read(SS_RGN_BIOS, 20'h00100, q);

        // ddr_layout
        for (int k = 0; k < 512 * 1024; k++)
            if (u_mem.mem[k] !== ref_bios[k]) begin fail($sformatf("ddr_layout: BIOS %05x", k)); break; end
        for (int k = 0; k < 1024 * 1024; k++) begin
            if (u_mem.mem[32'h10_0000 + k] !== ref_wl[k]) begin fail($sformatf("ddr_layout: WRAM-L %05x", k)); break; end
            if (u_mem.mem[32'h20_0000 + k] !== ref_wh[k]) begin fail($sformatf("ddr_layout: WRAM-H %05x", k)); break; end
        end
        for (int k = 0; k < 64 * 1024; k++)
            if (u_mem.mem[32'h30_0000 + k] !== ref_bk[k]) begin fail($sformatf("ddr_layout: backup %04x", k)); break; end
        for (int k = 0; k < 4096 * 1024; k++)
            if (u_mem.mem[32'h60_0000 + k] !== ref_ct[k]) begin fail($sformatf("ddr_layout: cartridge %06x", k)); break; end

        // ddr_axi
        $display("check ddr_axi: %0d reads (%0d fills), %0d writes, %0d protocol, %0d out of range",
                 u_mem.n_reads, n_ar_fill, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad);
        if (u_mem.n_proto != 0 || u_mem.n_bad != 0) fail("ddr_axi");
        if (fills == 0 || n_ar_fill != fill_bursts) fail("ddr_fill: count");
        if (err) fail("ddr_axi: o_err");

        // ddr_timeout
        dead <= 1'b1;
        cyc(1'b0, SS_RGN_WRAML, 20'h00040, 4'hF, 32'h0, 1'b0, q, lat);
        if (!err || q !== 32'h0 || lat < TMO)
            fail($sformatf("ddr_timeout: err %0d, data %08x, after %0d clocks", err, q, lat));

        if (errors != 0) $fatal(1, "ss_ddr_tb: %0d failures", errors);
        $display("ss_ddr_tb: PASS");
        $finish;
    end

    initial begin
        #200ms;
        $fatal(1, "ss_ddr_tb: timeout (a cycle never ended)");
    end
endmodule
`default_nettype wire
