//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        floating_point_multiply_tb.sv
// Module:      floating_point_multiply_tb
// Description: Directed testbench for `floating_point_multiply` (combinational).
//
// IEEE 754 SP bit-patterns used:
//   +0.0   = 32'h0000_0000
//   +1.0   = 32'h3F80_0000
//   -1.0   = 32'hBF80_0000
//   +2.0   = 32'h4000_0000
//   +3.0   = 32'h4040_0000
//   +6.0   = 32'h40C0_0000  (2.0 × 3.0)
//   +0.5   = 32'h3F00_0000
//   -2.0   = 32'hC000_0000
//   +Inf   = 32'h7F80_0000
//   -Inf   = 32'hFF80_0000
//   NaN    = 32'h7FC0_0000 (signalling in legacy MIPS: fraction bit 22 set)
//
// Test Plan:
//   T1: 2.0  × 3.0 = 6.0           (normal multiply)
//   T2: -1.0 × 1.0 = -1.0          (sign propagation)
//   T3: 1.0  × 0.5 = 0.5           (fraction result)
//   T4: 1.0  × 0.0 = 0.0           (multiply by zero)
//   T5: +Inf × 1.0 = +Inf           (Inf propagation)
//   T6: +Inf × 0.0 → invalid=1      (Inf × 0 is NaN)
//   T7: NaN  × 1.0 → invalid=1      (NaN propagation)
//   T8: -1.0 × 2.0 = -2.0          (negative product)
//   TREF: reference vectors from tools/gen_fp_vectors.py (all rounding modes,
//         denormals, overflow, ties, zeros, specials), result and flags (inexact included) exact
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module floating_point_multiply_tb;

    //-----------------------------------------------------------------------------------
    // IEEE 754 SP constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] FP_POS_ZERO  = 32'h0000_0000;
    localparam logic [31:0] FP_POS_ONE   = 32'h3F80_0000;
    localparam logic [31:0] FP_NEG_ONE   = 32'hBF80_0000;
    localparam logic [31:0] FP_POS_TWO   = 32'h4000_0000;
    localparam logic [31:0] FP_NEG_TWO   = 32'hC000_0000;
    localparam logic [31:0] FP_POS_THREE = 32'h4040_0000;
    localparam logic [31:0] FP_POS_SIX   = 32'h40C0_0000;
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
    wire         inexact;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Reference vectors (BUG-066): NVEC, vec[] and load_vectors()
    //-----------------------------------------------------------------------------------
    `include "floating_point_multiply_vectors.svh"

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    floating_point_multiply
    #(  .D ( 32 ))
    u_dut
    (   .rm        ( rm        ),
        .a         ( a         ),
        .b         ( b         ),
        .result    ( result    ),
        .overflow  ( overflow  ),
        .underflow ( underflow ),
        .invalid   ( invalid   ),
        .inexact   ( inexact   ));

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_result(
        input string lbl,
        input [31:0] got,
        input [31:0] exp,
        input logic  exp_invalid
    );
        if (exp_invalid) begin
            if (!invalid) begin
                $display("[FAIL] %s : invalid flag not set @%t", lbl, $realtime);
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
        $dumpfile("floating_point_multiply.vcd");
        $dumpvars(0, floating_point_multiply_tb);
        #1ns;

        // ------------------------------------------------------------------
        // T1: 2.0 × 3.0 = 6.0
        // ------------------------------------------------------------------
        $display("--- T1: 2.0 × 3.0 = 6.0 ---");
        a = FP_POS_TWO; b = FP_POS_THREE; #10ns;
        check_result("T1_mul_2_3", result, FP_POS_SIX, 1'b0);

        // ------------------------------------------------------------------
        // T2: -1.0 × 1.0 = -1.0
        // ------------------------------------------------------------------
        $display("--- T2: -1.0 × 1.0 = -1.0 ---");
        a = FP_NEG_ONE; b = FP_POS_ONE; #10ns;
        check_result("T2_neg_sign", result, FP_NEG_ONE, 1'b0);

        // ------------------------------------------------------------------
        // T3: 1.0 × 0.5 = 0.5
        // ------------------------------------------------------------------
        $display("--- T3: 1.0 × 0.5 = 0.5 ---");
        a = FP_POS_ONE; b = FP_POS_HALF; #10ns;
        check_result("T3_mul_1_0p5", result, FP_POS_HALF, 1'b0);

        // ------------------------------------------------------------------
        // T4: 1.0 × 0.0 = 0.0
        // ------------------------------------------------------------------
        $display("--- T4: 1.0 × 0.0 = 0.0 ---");
        a = FP_POS_ONE; b = FP_POS_ZERO; #10ns;
        check_result("T4_mul_zero", result, FP_POS_ZERO, 1'b0);

        // ------------------------------------------------------------------
        // T5: +Inf × 1.0 = +Inf
        // ------------------------------------------------------------------
        $display("--- T5: +Inf × 1.0 = +Inf ---");
        a = FP_POS_INF; b = FP_POS_ONE; #10ns;
        check_result("T5_inf_x_one", result, FP_POS_INF, 1'b0);

        // ------------------------------------------------------------------
        // T6: +Inf × 0.0 → invalid (NaN)
        // ------------------------------------------------------------------
        $display("--- T6: +Inf × 0.0 -> invalid ---");
        a = FP_POS_INF; b = FP_POS_ZERO; #10ns;
        check_result("T6_inf_x_zero", result, 32'hX, 1'b1);

        // ------------------------------------------------------------------
        // T7: NaN × 1.0 → invalid
        // ------------------------------------------------------------------
        $display("--- T7: NaN × 1.0 -> invalid ---");
        a = FP_QNAN; b = FP_POS_ONE; #10ns;
        check_result("T7_nan_mul", result, 32'hX, 1'b1);

        // ------------------------------------------------------------------
        // T8: -1.0 × 2.0 = -2.0
        // ------------------------------------------------------------------
        $display("--- T8: -1.0 × 2.0 = -2.0 ---");
        a = FP_NEG_ONE; b = FP_POS_TWO; #10ns;
        check_result("T8_neg_product", result, FP_NEG_TWO, 1'b0);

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
                if (result !== vec[i][39:8] || {inexact, invalid, overflow, underflow} !== vec[i][4:1]) begin
                    if (ref_fail < 10)
                        $display("[FAIL] TREF #%0d: rm=%0d %08h * %08h = %08h flags %b, expected %08h flags %b",
                                 i, rm, a, b, result, {inexact, invalid, overflow, underflow}, vec[i][39:8], vec[i][4:1]);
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

endmodule : floating_point_multiply_tb
`default_nettype wire
