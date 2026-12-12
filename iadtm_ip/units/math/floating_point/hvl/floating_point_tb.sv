//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_tb
// Description:  Simple directed testbench for the floating_point top-level module.
//               Exercises all five operations (ADD, SUB, MUL, DIV, CMP) using
//               bit-exact IEEE 754 SP constants and verifies outputs via $error.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module floating_point_tb;

    //-----------------------------------------------------------------------------------
    // DUT Parameters
    //-----------------------------------------------------------------------------------
    localparam int D = 32;

    //-----------------------------------------------------------------------------------
    // Operation Codes
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] FP_ADD = 3'b000;
    localparam logic [2:0] FP_SUB = 3'b001;
    localparam logic [2:0] FP_MUL = 3'b010;
    localparam logic [2:0] FP_DIV = 3'b011;
    localparam logic [2:0] FP_CMP = 3'b100;

    //-----------------------------------------------------------------------------------
    // IEEE 754 SP Bit-Exact Constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] FP_ZERO  = 32'h00000000;  //  +0.0
    localparam logic [31:0] FP_NZERO = 32'h80000000;  //  -0.0
    localparam logic [31:0] FP_ONE   = 32'h3F800000;  //   1.0
    localparam logic [31:0] FP_NEG1  = 32'hBF800000;  //  -1.0
    localparam logic [31:0] FP_TWO   = 32'h40000000;  //   2.0
    localparam logic [31:0] FP_THREE = 32'h40400000;  //   3.0
    localparam logic [31:0] FP_SIX   = 32'h40C00000;  //   6.0
    localparam logic [31:0] FP_PINF  = 32'h7F800000;  //  +Inf
    localparam logic [31:0] FP_QNAN  = 32'h7FC00000;  // a signalling NaN in legacy MIPS (bit 22 set)
    localparam logic [31:0] FP_LQNAN = 32'h7FBFFFFF;  // a quiet NaN (bit 22 clear): the default NaN

    //-----------------------------------------------------------------------------------
    // DUT Signals
    //-----------------------------------------------------------------------------------
    logic [2:0]  op;
    logic [31:0] a, b;
    logic [31:0] result;
    logic        overflow, underflow, invalid, div_by_zero, inexact;
    logic        gt, eq, lt, unordered;

    //-----------------------------------------------------------------------------------
    // Test Counters
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // DUT Instantiation
    //-----------------------------------------------------------------------------------
    floating_point
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // Operand width in bits (IEEE 754 SP)
    u_dut
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .op             ( op                ), // [I][3]   Operation selector
        .rm             ( 2'd0              ), // [I][2]   Rounding mode: nearest-even
        .a              ( a                 ), // [I][D]   Operand A (IEEE 754 SP)
        .b              ( b                 ), // [I][D]   Operand B (IEEE 754 SP)
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .result         ( result            ), // [O][D]   Arithmetic result
        .overflow       ( overflow          ), // [O][1]   Overflow flag
        .underflow      ( underflow         ), // [O][1]   Underflow flag
        .invalid        ( invalid           ), // [O][1]   Invalid / NaN flag
        .div_by_zero    ( div_by_zero       ), // [O][1]   Divide-by-zero flag
        .inexact        ( inexact           ), // [O][1]   Inexact flag
        .gt             ( gt                ), // [O][1]   a > b
        .eq             ( eq                ), // [O][1]   a == b
        .lt             ( lt                ), // [O][1]   a < b
        .unordered      ( unordered         )); // [O][1]   NaN operand present

    //-----------------------------------------------------------------------------------
    // Task: check_arith — verify arithmetic result and exception flags
    //-----------------------------------------------------------------------------------
    task automatic check_arith;
        input string     tname;
        input logic [31:0] exp_result;
        input logic        exp_of, exp_uf, exp_inv, exp_dbz, exp_nx;
    begin
        #1;
        if (result    !== exp_result ||
            overflow  !== exp_of     ||
            underflow !== exp_uf     ||
            invalid   !== exp_inv    ||
            div_by_zero !== exp_dbz  ||
            inexact   !== exp_nx) begin
            $error("[FAIL] %-20s  got result=%08h of=%b uf=%b inv=%b dbz=%b nx=%b  exp result=%08h of=%b uf=%b inv=%b dbz=%b nx=%b",
                   tname, result, overflow, underflow, invalid, div_by_zero, inexact,
                   exp_result, exp_of, exp_uf, exp_inv, exp_dbz, exp_nx);
            fail_count++;
        end else begin
            $display("[PASS] %-20s  result=%08h of=%b uf=%b inv=%b dbz=%b nx=%b",
                     tname, result, overflow, underflow, invalid, div_by_zero, inexact);
            pass_count++;
        end
    end
    endtask : check_arith

    //-----------------------------------------------------------------------------------
    // Task: check_cmp — verify comparison outputs
    //-----------------------------------------------------------------------------------
    task automatic check_cmp;
        input string     tname;
        input logic      exp_gt, exp_eq, exp_lt, exp_unord;
    begin
        #1;
        if (gt        !== exp_gt   ||
            eq        !== exp_eq   ||
            lt        !== exp_lt   ||
            unordered !== exp_unord) begin
            $error("[FAIL] %-20s  got gt=%b eq=%b lt=%b unord=%b  exp gt=%b eq=%b lt=%b unord=%b",
                   tname, gt, eq, lt, unordered, exp_gt, exp_eq, exp_lt, exp_unord);
            fail_count++;
        end else begin
            $display("[PASS] %-20s  gt=%b eq=%b lt=%b unord=%b",
                     tname, gt, eq, lt, unordered);
            pass_count++;
        end
    end
    endtask : check_cmp

    //-----------------------------------------------------------------------------------
    // Directed Test Vectors
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("floating_point.vcd");
        $dumpvars(0, floating_point_tb);

        op = '0; a = '0; b = '0;
        #10;

        // ── ADD ──────────────────────────────────────────────────────────────────
        $display("--- ADD ---");
        op = FP_ADD; a = FP_ONE;   b = FP_TWO;
        check_arith("1.0 + 2.0 = 3.0",   FP_THREE, 0, 0, 0, 0, 0);

        op = FP_ADD; a = FP_TWO;   b = FP_ONE;
        check_arith("2.0 + 1.0 = 3.0",   FP_THREE, 0, 0, 0, 0, 0);

        op = FP_ADD; a = FP_ONE;   b = FP_ZERO;
        check_arith("1.0 + 0.0 = 1.0",   FP_ONE,   0, 0, 0, 0, 0);

        // ── SUB ──────────────────────────────────────────────────────────────────
        $display("--- SUB ---");
        op = FP_SUB; a = FP_THREE; b = FP_ONE;
        check_arith("3.0 - 1.0 = 2.0",   FP_TWO,   0, 0, 0, 0, 0);

        op = FP_SUB; a = FP_THREE; b = FP_TWO;
        check_arith("3.0 - 2.0 = 1.0",   FP_ONE,   0, 0, 0, 0, 0);

        // ── MUL ──────────────────────────────────────────────────────────────────
        $display("--- MUL ---");
        op = FP_MUL; a = FP_TWO;   b = FP_THREE;
        check_arith("2.0 * 3.0 = 6.0",   FP_SIX,   0, 0, 0, 0, 0);

        op = FP_MUL; a = FP_ONE;   b = FP_NEG1;
        check_arith("1.0 * -1.0 = -1.0", FP_NEG1,  0, 0, 0, 0, 0);

        op = FP_MUL; a = FP_ONE;   b = FP_ONE;
        check_arith("1.0 * 1.0 = 1.0",   FP_ONE,   0, 0, 0, 0, 0);

        // ── DIV ──────────────────────────────────────────────────────────────────
        $display("--- DIV ---");
        op = FP_DIV; a = FP_SIX;   b = FP_TWO;
        check_arith("6.0 / 2.0 = 3.0",   FP_THREE, 0, 0, 0, 0, 0);

        op = FP_DIV; a = FP_TWO;   b = FP_ONE;
        check_arith("2.0 / 1.0 = 2.0",   FP_TWO,   0, 0, 0, 0, 0);

        op = FP_DIV; a = FP_ONE;   b = FP_ZERO;
        check_arith("1.0 / 0 = +Inf",    FP_PINF,  0, 0, 0, 1, 0);

        op = FP_DIV; a = FP_QNAN;  b = FP_QNAN;
        check_arith("sNaN / sNaN = inv",  32'h7FBFFFFF, 0, 0, 1, 0, 0);

        op = FP_DIV; a = 32'hFF800001; b = FP_ONE;
        check_arith("qNaN / 1.0 passes",  32'hFF800001, 0, 0, 0, 0, 0);

        op = FP_ADD; a = FP_ONE;   b = FP_LQNAN;
        check_arith("1.0 + qNaN passes",  FP_LQNAN, 0, 0, 0, 0, 0);

        op = FP_MUL; a = FP_LQNAN; b = FP_QNAN;
        check_arith("qNaN * sNaN = inv",  32'h7FBFFFFF, 0, 0, 1, 0, 0);

        // ── Inexact (BUG-066) ────────────────────────────────────────────────────
        $display("--- Inexact ---");
        op = FP_DIV; a = FP_ONE;   b = FP_THREE;
        check_arith("1.0 / 3.0 inexact",  32'h3EAAAAAB, 0, 0, 0, 0, 1);

        op = FP_ADD; a = FP_ONE;   b = 32'h33800000;   // 2^-24: a tie, to even
        check_arith("1 + 2^-24 inexact",  FP_ONE,   0, 0, 0, 0, 1);

        op = FP_MUL; a = 32'h7F7FFFFF; b = FP_TWO;
        check_arith("max * 2 overflow",   FP_PINF,  1, 0, 0, 0, 1);

        op = FP_SUB; a = FP_TWO;   b = FP_TWO;
        check_arith("2.0 - 2.0 exact",    FP_ZERO,  0, 0, 0, 0, 0);

        // ── CMP ──────────────────────────────────────────────────────────────────
        $display("--- CMP ---");
        op = FP_CMP; a = FP_ONE;   b = FP_TWO;
        check_cmp("1.0 < 2.0",           0, 0, 1, 0);

        op = FP_CMP; a = FP_TWO;   b = FP_TWO;
        check_cmp("2.0 == 2.0",          0, 1, 0, 0);

        op = FP_CMP; a = FP_TWO;   b = FP_ONE;
        check_cmp("2.0 > 1.0",           1, 0, 0, 0);

        op = FP_CMP; a = FP_NEG1;  b = FP_ONE;
        check_cmp("-1.0 < 1.0",          0, 0, 1, 0);

        op = FP_CMP; a = FP_ZERO;  b = FP_NZERO;
        check_cmp("+0.0 == -0.0",        0, 1, 0, 0);

        op = FP_CMP; a = FP_QNAN;  b = FP_ONE;
        check_cmp("NaN unordered",        0, 0, 0, 1);

        // ── Summary ──────────────────────────────────────────────────────────────
        #10;
        $display("--------------------------------------------------");
        $display("Results: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED");
        $display("--------------------------------------------------");
        $finish;
    end

endmodule : floating_point_tb
`default_nettype wire
