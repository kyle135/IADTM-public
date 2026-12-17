//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_b16_tb.sv
//  Module:      ss_b16_tb
//  Description:
//      Self-checking testbench for hdl/ss_b16.sv (Saturn Gate 3 step 5,
//      doc/SS_GATE3.md): random B-bus cycles (longword, word and byte, as the SH-2
//      makes them) through ss_b16 onto a 16-bit memory that answers 0 to 5 clocks late,
//      against a byte-level reference (big-endian: byte 0 is lanes 31-24).
//
//      Named checks:
//        b16_read    each read returns the reference's bytes on its enabled lanes
//        b16_cycles  one memory cycle per half with a byte enabled, even half first,
//                    each held unchanged until ready
//        b16_ready   o_ready only after the last memory cycle, and it holds while the
//                    request does
//        b16_final   the memory equals the reference at the end
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_b16_tb;
    localparam int AW = 12, N = 3000;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic          req = 1'b0, we = 1'b0, ready, m_req, m_we, m_ready = 1'b0;
    logic [AW-1:0] adr = '0, m_adr;
    logic [3:0]    be = '0;
    logic [31:0]   wdat = '0, rdat;
    logic [1:0]    m_be;
    logic [15:0]   m_wdat, m_rdat = '0;

    ss_b16 #(.AW(AW)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_adr(adr), .i_we(we), .i_be(be),
        .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat), .o_mem_req(m_req),
        .o_mem_adr(m_adr), .o_mem_we(m_we), .o_mem_be(m_be), .o_mem_wdat(m_wdat),
        .i_mem_ready(m_ready), .i_mem_rdat(m_rdat));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    logic [7:0] mem [1 << AW];                  // the memory behind the port
    logic [7:0] ref_m [1 << AW];                // the reference

    // The memory: each cycle answered 0 to 5 clocks after it appears, held meanwhile
    int n_mcyc = 0;
    logic [AW-1:0] mc_adr [2];
    logic [1:0]    mc_be  [2];
    initial begin
        logic [AW-1:0] a; logic w; logic [1:0] b; logic [15:0] d;
        forever begin
            @(negedge clk);
            m_ready = 1'b0;
            if (m_req) begin
                a = m_adr; w = m_we; b = m_be; d = m_wdat;
                if (a[0]) fail("b16_cycles: odd address");
                repeat ($urandom_range(0, 5)) begin
                    @(negedge clk);
                    if (!m_req || m_adr != a || m_we != w || m_be != b || (w && m_wdat != d))
                        fail("b16_cycles: the cycle changed before ready");
                end
                if (n_mcyc < 2) begin mc_adr[n_mcyc] = a; mc_be[n_mcyc] = b; end
                n_mcyc++;
                m_rdat = {mem[a], mem[a + 1]};
                if (w) begin
                    if (b[1]) mem[a]     = d[15:8];
                    if (b[0]) mem[a + 1] = d[7:0];
                end
                m_ready = 1'b1;
                @(negedge clk);
                m_ready = 1'b0;
            end
        end
    end

    initial begin
        int sz, waited;
        logic [AW-1:0] base;
        logic [31:0] want;
        logic [3:0]  b;
        for (int k = 0; k < (1 << AW); k++) begin
            mem[k] = 8'($urandom); ref_m[k] = mem[k];
        end
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
        for (int i = 0; i < N; i++) begin
            sz   = $urandom_range(0, 2);        // 0 longword, 1 word, 2 byte
            base = AW'($urandom) & ~AW'(3);
            unique case (sz)
                0: b = 4'b1111;
                1: b = $urandom_range(0, 1) ? 4'b1100 : 4'b0011;
                default: b = 4'b1000 >> $urandom_range(0, 3);
            endcase
            @(posedge clk);
            req <= 1'b1; we <= 1'($urandom); be <= b; wdat <= $urandom;
            adr <= base | AW'($urandom_range(0, 3) & (sz == 0 ? 0 : sz == 1 ? 2 : 3));
            n_mcyc = 0;
            @(posedge clk);
            waited = 0;
            while (!ready) begin
                @(posedge clk);
                if (++waited > 40) begin fail("b16_ready: no ready"); break; end
            end
            // b16_cycles: one per half enabled, even half first
            if (n_mcyc != int'(|b[3:2]) + int'(|b[1:0]))
                fail($sformatf("b16_cycles: %0d memory cycles for be %b", n_mcyc, b));
            else begin
                if (|b[3:2] && (mc_adr[0] != base || mc_be[0] != b[3:2]))
                    fail("b16_cycles: the even half");
                if (|b[1:0] && (mc_adr[n_mcyc - 1] != base + 2 || mc_be[n_mcyc - 1] != b[1:0]))
                    fail("b16_cycles: the odd half");
            end
            if (!we) begin
                want = {ref_m[base], ref_m[base + 1], ref_m[base + 2], ref_m[base + 3]};
                for (int k = 0; k < 4; k++)
                    if (b[k] && rdat[8*k +: 8] != want[8*k +: 8])
                        fail($sformatf("b16_read: %03x be %b read %08x, expected %08x",
                                       base, b, rdat, want));
            end else
                for (int k = 0; k < 4; k++)
                    if (b[k]) ref_m[base + AW'(3 - k)] = wdat[8*k +: 8];
            // b16_ready: holds while the request does
            repeat ($urandom_range(0, 2)) begin
                @(posedge clk);
                if (!ready) fail("b16_ready: dropped while requested");
            end
            req <= 1'b0;
            @(posedge clk);
            if (m_req) fail("b16_cycles: a memory cycle after the end");
        end
        repeat (4) @(posedge clk);
        for (int k = 0; k < (1 << AW); k++)
            if (mem[k] != ref_m[k]) begin fail($sformatf("b16_final: byte %03x", k)); break; end
        $display("check b16: %0d cycles", N);
        if (errors != 0) $fatal(1, "ss_b16_tb: %0d failures", errors);
        $display("ss_b16_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
