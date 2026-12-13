//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        floating_point_divide_tb.sv
// Module:      floating_point_divide_tb
// Description: Directed testbench for `floating_point_divide` (combinational).
//
// IEEE 754 SP bit-patterns used:
//   +0.0   = 32'h0000_0000
//   +1.0   = 32'h3F80_0000
//   -1.0   = 32'hBF80_0000
//   +2.0   = 32'h4000_0000
//   +3.0   = 32'h4040_0000
//   +6.0   = 32'h40C0_0000
//   -6.0   = 32'hC0C0_0000
//   +0.5   = 32'h3F00_0000
//   +Inf   = 32'h7F80_0000
//   NaN    = 32'h7FC0_0000 (signalling in legacy MIPS: fraction bit 22 set)
//
// Test Plan:
//   T1: 6.0  / 2.0 = 3.0            (normal divide)
//   T2: -6.0 / 2.0 = -3.0           (negative dividend)
//   T3: 1.0  / 2.0 = 0.5            (fraction result)
//   T4: 1.0  / 0.0 → div_by_zero=1  (IEEE 754 divide-by-zero)
//   T5: +Inf / 1.0 = +Inf            (Inf propagation)
//   T6: NaN  / 1.0 → invalid=1       (NaN propagation)
//   T7: 0.0  / 1.0 = 0.0            (zero numerator)
//   T8: Inf  / Inf → invalid=1       (IEEE 754 indeterminate)
//   TREF: reference vectors from tools/gen_fp_vectors.py (all rounding modes,
//         denormals, overflow, zeros, specials), result and flags (inexact included) exact
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module floating_point_divide_tb;

    //-----------------------------------------------------------------------------------
    // IEEE 754 SP constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] FP_POS_ZERO  = 32'h0000_0000;
    localparam logic [31:0] FP_POS_ONE   = 32'h3F80_0000;
    localparam logic [31:0] FP_NEG_ONE   = 32'hBF80_0000;
    localparam logic [31:0] FP_POS_TWO   = 32'h4000_0000;
    localparam logic [31:0] FP_POS_THREE = 32'h4040_0000;
    localparam logic [31:0] FP_NEG_THREE = 32'hC040_0000;
    localparam logic [31:0] FP_POS_SIX   = 32'h40C0_0000;
    localparam logic [31:0] FP_NEG_SIX   = 32'hC0C0_0000;
    localparam logic [31:0] FP_POS_HALF  = 32'h3F00_0000;
    localparam logic [31:0] FP_POS_INF   = 32'h7F80_0000;
    localparam logic [31:0] FP_QNAN      = 32'h7FC0_0000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    logic [1:0]  rm = 2'd0;               // FCSR.RM: 0 nearest-even (the directed tests)
    logic [31:0] a = '0;
    logic [31:0] b = '0;
    wire  [31:0] result;
    wire         overflow;
    wire         underflow;
    wire         invalid;
    wire         div_by_zero;
    wire         inexact;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Reference vectors (BUG-066): NVEC, vec[] and load_vectors()
    //-----------------------------------------------------------------------------------
    `include "floating_point_divide_vectors.svh"

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    floating_point_divide
    #(  .D ( 32 ))
    u_dut
    (   .rm          ( rm          ),
        .a           ( a           ),
        .b           ( b           ),
        .result      ( result      ),
        .overflow    ( overflow    ),
        .underflow   ( underflow   ),
        .invalid     ( invalid     ),
        .div_by_zero ( div_by_zero ),
        .inexact     ( inexact     ));

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_result(
        input string lbl,
        input [31:0] got,
        input [31:0] exp,
        input logic  exp_invalid,
        input logic  exp_dbz
    );
        if (exp_dbz) begin
            if (!div_by_zero) begin
                $display("[FAIL] %s : div_by_zero not set @%t", lbl, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] %s : div_by_zero=1 @%t", lbl, $realtime);
                pass_count++;
            end
        end else if (exp_invalid) begin
            if (!invalid) begin
                $display("[FAIL] %s : invalid not set @%t", lbl, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] %s : invalid=1 @%t", lbl, $realtime);
                pass_count++;
            end
        end else if (got !== exp) begin
            $display("[FAIL] %s : got=0x%08h  exp=0x%08h @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("floating_point_divide.vcd");
        $dumpvars(0, floating_point_divide_tb);
        #1ns;

        // ------------------------------------------------------------------
        // T1: 6.0 / 2.0 = 3.0
        // ------------------------------------------------------------------
        $display("--- T1: 6.0 / 2.0 = 3.0 ---");
        a = FP_POS_SIX; b = FP_POS_TWO; #10ns;
        check_result("T1_div_6_2", result, FP_POS_THREE, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T2: -6.0 / 2.0 = -3.0
        // ------------------------------------------------------------------
        $display("--- T2: -6.0 / 2.0 = -3.0 ---");
        a = FP_NEG_SIX; b = FP_POS_TWO; #10ns;
        check_result("T2_neg_div", result, FP_NEG_THREE, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T3: 1.0 / 2.0 = 0.5
        // ------------------------------------------------------------------
        $display("--- T3: 1.0 / 2.0 = 0.5 ---");
        a = FP_POS_ONE; b = FP_POS_TWO; #10ns;
        check_result("T3_div_1_2", result, FP_POS_HALF, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T4: 1.0 / 0.0 → div_by_zero
        // ------------------------------------------------------------------
        $display("--- T4: 1.0 / 0.0 -> div_by_zero ---");
        a = FP_POS_ONE; b = FP_POS_ZERO; #10ns;
        check_result("T4_div_by_zero", result, 32'hX, 1'b0, 1'b1);

        // ------------------------------------------------------------------
        // T5: +Inf / 1.0 = +Inf
        // ------------------------------------------------------------------
        $display("--- T5: +Inf / 1.0 = +Inf ---");
        a = FP_POS_INF; b = FP_POS_ONE; #10ns;
        check_result("T5_inf_div_one", result, FP_POS_INF, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T6: NaN / 1.0 → invalid
        // ------------------------------------------------------------------
        $display("--- T6: NaN / 1.0 -> invalid ---");
        a = FP_QNAN; b = FP_POS_ONE; #10ns;
        check_result("T6_nan_div", result, 32'hX, 1'b1, 1'b0);

        // ------------------------------------------------------------------
        // T7: 0.0 / 1.0 = 0.0
        // ------------------------------------------------------------------
        $display("--- T7: 0.0 / 1.0 = 0.0 ---");
        a = FP_POS_ZERO; b = FP_POS_ONE; #10ns;
        check_result("T7_zero_div", result, FP_POS_ZERO, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T8: Inf / Inf → invalid
        // ------------------------------------------------------------------
        $display("--- T8: +Inf / +Inf -> invalid ---");
        a = FP_POS_INF; b = FP_POS_INF; #10ns;
        check_result("T8_inf_div_inf", result, 32'hX, 1'b1, 1'b0);

        // ------------------------------------------------------------------
        // TREF: reference vectors from tools/gen_fp_vectors.py (exact rational
        // reference): all four rounding modes, ties, denormal operands and
        // results, overflow, zeros and specials. Result and flags must match
        // exactly (BUG-066).
        // ------------------------------------------------------------------
        $display("--- TREF: %0d reference vectors ---", NVEC);
        begin : REFERENCE
            automatic int ref_fail = 0;
            load_vectors();
            for (int i = 0; i < NVEC; i++) begin
                rm = vec[i][105:104];
                a  = vec[i][103:72];
                b  = vec[i][71:40];
                #10ns;
                if (result !== vec[i][39:8] || {inexact, invalid, overflow, underflow, div_by_zero} !== vec[i][4:0]) begin
                    if (ref_fail < 10)
                        $display("[FAIL] TREF #%0d: rm=%0d %08h / %08h = %08h flags %b, expected %08h flags %b",
                                 i, rm, a, b, result, {inexact, invalid, overflow, underflow, div_by_zero}, vec[i][39:8], vec[i][4:0]);
                    ref_fail++;
                end
            end
            if (ref_fail == 0) begin
                $display("[PASS] TREF_reference : %0d vectors exact", NVEC);
                pass_count++;
            end else begin
                $display("[FAIL] TREF_reference : %0d of %0d vectors wrong", ref_fail, NVEC);
                fail_count++;
            end
        end : REFERENCE

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : floating_point_divide_tb
`default_nettype wire
