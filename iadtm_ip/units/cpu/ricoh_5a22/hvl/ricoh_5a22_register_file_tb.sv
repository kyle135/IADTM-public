//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_register_file_tb.sv
//  Module:      ricoh_5a22_register_file_tb
//  Description:
//      Gate 1 directed testbench for ricoh_5a22_register_file. Exercises reset
//      values, X-flag/E-flag width forcing on X/Y/S, and an XBA-style byte swap of
//      the C accumulator via independent byte writes.
//
//  Date:        2026-07-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_register_file_tb;

    logic        clk;
    logic        rst_n;

    logic [1:0]  we_c;
    logic [15:0] c_in;
    logic [1:0]  we_x, we_y, we_s, we_d, we_pc;
    logic [15:0] x_in, y_in, s_in, d_in, pc_in;
    logic        we_dbr, we_pbr, we_p, we_e;
    logic [7:0]  dbr_in, pbr_in, p_in;
    logic        e_in;

    logic [15:0] o_c, o_x, o_y, o_s, o_d, o_pc;
    logic [7:0]  o_dbr, o_pbr, o_p;
    logic        o_e;

    int fails;

    ricoh_5a22_register_file dut (
        .i_clk    (clk),
        .i_rst_n  (rst_n),
        .i_we_c   (we_c),
        .i_c      (c_in),
        .i_we_x   (we_x),
        .i_x      (x_in),
        .i_we_y   (we_y),
        .i_y      (y_in),
        .i_we_s   (we_s),
        .i_s      (s_in),
        .i_we_d   (we_d),
        .i_d      (d_in),
        .i_we_dbr (we_dbr),
        .i_dbr    (dbr_in),
        .i_we_pbr (we_pbr),
        .i_pbr    (pbr_in),
        .i_we_pc  (we_pc),
        .i_pc     (pc_in),
        .i_we_p   (we_p),
        .i_p      (p_in),
        .i_we_e   (we_e),
        .i_e      (e_in),
        .o_c      (o_c),
        .o_x      (o_x),
        .o_y      (o_y),
        .o_s      (o_s),
        .o_d      (o_d),
        .o_dbr    (o_dbr),
        .o_pbr    (o_pbr),
        .o_pc     (o_pc),
        .o_p      (o_p),
        .o_e      (o_e)
    );

    always #5 clk = ~clk;

    task automatic check(input logic cond, input string msg);
        if (!cond) begin
            fails = fails + 1;
            $display("FAIL: %s", msg);
        end
    endtask

    initial begin
        clk    = 1'b0;
        rst_n  = 1'b0;
        we_c   = 2'b00; c_in   = 16'h0000;
        we_x   = 2'b00; x_in   = 16'h0000;
        we_y   = 2'b00; y_in   = 16'h0000;
        we_s   = 2'b00; s_in   = 16'h0000;
        we_d   = 2'b00; d_in   = 16'h0000;
        we_pc  = 2'b00; pc_in  = 16'h0000;
        we_dbr = 1'b0;  dbr_in = 8'h00;
        we_pbr = 1'b0;  pbr_in = 8'h00;
        we_p   = 1'b0;  p_in   = 8'h00;
        we_e   = 1'b0;  e_in   = 1'b0;
        fails  = 0;

        // --- Reset values ---
        @(negedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;
        check(o_c   === 16'h0000, "reset: C");
        check(o_x   === 16'h0000, "reset: X");
        check(o_y   === 16'h0000, "reset: Y");
        check(o_s   === 16'h01FF, "reset: S");
        check(o_d   === 16'h0000, "reset: D");
        check(o_dbr === 8'h00,    "reset: DBR");
        check(o_pbr === 8'h00,    "reset: PBR");
        check(o_pc  === 16'h0000, "reset: PC");
        check(o_p   === 8'b0011_0100, "reset: P (E=1 => M=X=1, I=1)");
        check(o_e   === 1'b1,     "reset: E");

        // --- X-flag width forcing: X=1 (o_p[4]=1) keeps X/Y high bytes at 0 ---
        @(negedge clk);
        we_x = 2'b11; x_in = 16'hBEEF;
        we_y = 2'b11; y_in = 16'hCAFE;
        @(posedge clk);
        #1;
        check(o_x === 16'h00EF, "X=1: X high byte forced to 0");
        check(o_y === 16'h00FE, "X=1: Y high byte forced to 0");
        we_x = 2'b00;
        we_y = 2'b00;

        // Clear X flag (native 16-bit index mode) and confirm full-width writes land.
        @(negedge clk);
        we_p = 1'b1; p_in = 8'b0010_0100; // M=1, X=0
        @(posedge clk);
        #1;
        check(o_p[4] === 1'b0, "X cleared in P");
        we_p = 1'b0;

        @(negedge clk);
        we_x = 2'b11; x_in = 16'hBEEF;
        @(posedge clk);
        #1;
        check(o_x === 16'hBEEF, "X=0: full 16-bit X write lands");
        we_x = 2'b00;

        // --- E-flag width forcing: E=1 keeps S high byte at $01 ---
        @(negedge clk);
        we_s = 2'b11; s_in = 16'h0512;
        @(posedge clk);
        #1;
        check(o_s === 16'h0112, "E=1: S high byte forced to $01");
        we_s = 2'b00;

        // --- XBA-style byte swap of C via independent byte writes ---
        @(negedge clk);
        we_c = 2'b11; c_in = 16'h12AB; // A = $AB (low), B = $12 (high)
        @(posedge clk);
        #1;
        check(o_c === 16'h12AB, "C preload for XBA swap");

        @(negedge clk);
        // Swap: new A (low byte) <= old B, new B (high byte) <= old A
        we_c = 2'b11;
        c_in = {o_c[7:0], o_c[15:8]};
        @(posedge clk);
        #1;
        check(o_c === 16'hAB12, "XBA-style byte swap result");

        if (fails == 0)
            $display("[PASS] ricoh_5a22_register_file_tb");
        else
            $display("[FAIL] ricoh_5a22_register_file_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end

endmodule

`default_nettype wire
