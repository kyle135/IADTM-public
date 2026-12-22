//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_sdram_tb.sv
//  Module:      sgi_sdram_tb
//  Description:
//      sgi_sdram against the checking SDRAM model: words filled first, then random reads and
//      writes with every set of lanes and random flags, back to back or with gaps, at both
//      ends of RAM and in a few rows, each read compared with a copy. Reports the clocks a
//      read and a write take. +verilator+seed+<n> +COUNT=<accesses>
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_sdram_tb;
    localparam int RAM = 8 << 20;
    localparam int MA  = $clog2(RAM);
    localparam int N   = 256;                   // Words used

    logic          clk = 1'b0, rst_n = 1'b0;
    always #20 clk = ~clk;

    logic          req = 1'b0, we = 1'b0, ack;
    logic [MA-1:2] adr = '0;
    logic [3:0]    be = '0, wbad = '0, rbad;
    logic [31:0]   wdat = '0, rdat;
    wire           sd_clk, cke, cs_n, ras_n, cas_n, we_n, ldqm, udqm, m_oe;
    wire  [1:0]    bs;
    wire  [12:0]   a;
    wire  [15:0]   dq, m_dq;
    int            n_viol, n_ref;

    sgi_sdram #(.RAM_BYTES(RAM)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_mem_req(req), .i_mem_we(we), .i_mem_adr(adr), .i_mem_be(be),
        .i_mem_wdat(wdat), .i_mem_wbad(wbad), .o_mem_ack(ack), .o_mem_rdat(rdat), .o_mem_rbad(rbad),
        .o_sd_clk(sd_clk), .o_sd_cke(cke), .o_sd_cs_n(cs_n), .o_sd_ras_n(ras_n), .o_sd_cas_n(cas_n),
        .o_sd_we_n(we_n), .o_sd_ldqm(ldqm), .o_sd_udqm(udqm), .o_sd_bs(bs), .o_sd_a(a), .t_sd_dq(dq));

    assign dq = m_oe ? m_dq : 16'hzzzz;
    sdram_model #(.COL_BITS(9)) u_sdram (
        .clk(sd_clk), .cke(cke), .cs_n(cs_n), .ras_n(ras_n), .cas_n(cas_n), .we_n(we_n), .ldqm(ldqm), .udqm(udqm),
        .ba(bs), .a(a), .dq_in(dq), .ctl_oe(dut.u_ctl.r_dq_oe), .dq_out(m_dq), .dq_oe(m_oe),
        .n_viol(n_viol), .n_act(), .n_read(), .n_write(), .n_ref(n_ref), .n_wbeat());

    logic [35:0] copy [0:N-1];
    int          errors = 0, checks = 0, count = 20000;
    longint      rd_clk = 0, wr_clk = 0, rds = 0, wrs = 0;

    // The words used: both ends of RAM and rows between, so that rows and banks change
    function automatic logic [MA-1:2] at(input int k);
        case (k[7:6])
            2'd0:    return (MA-2)'(k[5:0]);
            2'd1:    return (MA-2)'((RAM >> 2) - 64 + k[5:0]);
            2'd2:    return (MA-2)'(k[5:0] * 128 + 32'h2_0000);
            default: return (MA-2)'(k[5:0] * 32'h7C1 + 32'h5_0003);
        endcase
    endfunction

    task automatic access(input int k, input logic w, input logic [3:0] b, input logic [31:0] d, input logic [3:0] f);
        int n;
        n = 0;
        req <= 1'b1; we <= w; adr <= at(k); be <= b; wdat <= d; wbad <= f;
        do begin @(posedge clk); n++; end while (!ack);
        req <= 1'b0;
        if (w) begin
            wrs++; wr_clk += n;
            for (int i = 0; i < 4; i++) if (b[i]) begin copy[k][8*i +: 8] = d[8*i +: 8]; copy[k][32+i] = f[i]; end
        end else begin
            rds++; rd_clk += n; checks++;
            if ({rbad, rdat} !== copy[k]) begin
                errors++;
                if (errors < 10) $display("FAIL word %0d: %h, expected %h", k, {rbad, rdat}, copy[k]);
            end
        end
        we <= $urandom_range(1); be <= $urandom; wdat <= $urandom; adr <= (MA-2)'($urandom);
        @(posedge clk);
    endtask

    initial begin
        void'($value$plusargs("COUNT=%d", count));
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        for (int k = 0; k < N; k++) access(k, 1'b1, 4'hF, $urandom, 4'($urandom));
        for (int k = 0; k < N; k++) access(k, 1'b0, 4'h0, 0, 0);
        for (int i = 0; i < count; i++) begin
            automatic logic w = $urandom_range(1);
            access($urandom_range(N - 1), w, w ? 4'($urandom) : 4'hF, $urandom, 4'($urandom));
            if ($urandom_range(3) == 0) repeat ($urandom_range(20)) @(posedge clk);
        end
        for (int k = 0; k < N; k++) access(k, 1'b0, 4'hF, 0, 0);
        $display("[sgi_sdram_tb] %0d reads (%0.1f clocks), %0d writes (%0.1f), %0d refreshes", rds,
                 real'(rd_clk) / rds, wrs, real'(wr_clk) / wrs, n_ref);
        $display("RESULT: %s, %0d checks, %0d errors, %0d SDRAM violations",
                 (errors == 0 && n_viol == 0 && n_ref > 100) ? "PASS" : "FAIL", checks, errors, n_viol);
        $finish;
    end
endmodule
`default_nettype wire
