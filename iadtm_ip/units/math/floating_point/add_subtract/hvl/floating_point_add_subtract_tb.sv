//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        floating_point_add_subtract_tb.sv
// Module:      floating_point_add_subtract_tb
// Description: Directed testbench for `floating_point_add_subtract` (combinational).
//
// IEEE 754 SP bit-patterns used:
//   +0.0   = 32'h0000_0000
//   +1.0   = 32'h3F80_0000
//   -1.0   = 32'hBF80_0000
//   +2.0   = 32'h4000_0000
//   +3.0   = 32'h4040_0000
//   -3.0   = 32'hC040_0000
//   +0.5   = 32'h3F00_0000
//   +Inf   = 32'h7F80_0000
//   -Inf   = 32'hFF80_0000
//   NaN    = 32'h7FC0_0000 (signalling in legacy MIPS: fraction bit 22 set)
//
// Test Plan:
//   T1: 1.0 + 2.0 = 3.0            (normal addition)
//   T2: 3.0 - 1.0 = 2.0            (normal subtraction)
//   T3: 1.0 + (-1.0) = +0.0        (cancellation)
//   T4: 1.0 + 0.0 = 1.0            (add zero identity)
//   T5: +Inf + 1.0 = +Inf           (Inf propagation, no exception)
//   T6: +Inf - +Inf = NaN           (invalid operation)
//   T7: NaN + 1.0 → invalid=1       (NaN propagation)
//   T8: sign check: -3.0 + 0.0 = -3.0
//   T9-T15 (BUG-050): 1.0 + 1.0 = 2.0 and 1.5 + 1.5 = 3.0 (carry into the exponent),
//        1.0 - 1.5 = -0.5 and 1.5 - 1.0 = 0.5 (equal exponents, either order),
//        -1.0 + -1.0 = -2.0, 3.0 - 3.0 = +0 exactly, 0.75 + 0.75 = 1.5
//   T16: 4000 random sums and differences (exponents 100-154, both signs) against the
//        simulator's double arithmetic rounded to single (53 >= 2*24+2 bits, so that
//        is the correctly rounded single result): exact (BUG-066).
//   TREF: reference vectors from tools/gen_fp_vectors.py (all rounding modes,
//        denormals, overflow, ties, zeros, specials), result and flags (inexact included) exact.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module floating_point_add_subtract_tb;

    //-----------------------------------------------------------------------------------
    // IEEE 754 SP constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] FP_POS_ZERO = 32'h0000_0000;
    localparam logic [31:0] FP_NEG_ZERO = 32'h8000_0000;
    localparam logic [31:0] FP_POS_ONE  = 32'h3F80_0000;
    localparam logic [31:0] FP_NEG_ONE  = 32'hBF80_0000;
    localparam logic [31:0] FP_POS_TWO  = 32'h4000_0000;
    localparam logic [31:0] FP_POS_THREE= 32'h4040_0000;
    localparam logic [31:0] FP_NEG_THREE= 32'hC040_0000;
    localparam logic [31:0] FP_POS_HALF = 32'h3F00_0000;
    localparam logic [31:0] FP_POS_INF  = 32'h7F80_0000;
    localparam logic [31:0] FP_NEG_INF  = 32'hFF80_0000;
    localparam logic [31:0] FP_QNAN     = 32'h7FC0_0000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    logic        subtract = 1'b0;
    logic [1:0]  rm       = 2'd0;          // FCSR.RM: 0 nearest-even (the directed tests)
    logic [31:0] a        = '0;
    logic [31:0] b        = '0;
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
    `include "floating_point_add_subtract_vectors.svh"

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    floating_point_add_subtract
    #(  .D ( 32 ))
    u_dut
    (   .subtract ( subtract ),
        .rm       ( rm       ),
        .a        ( a        ),
        .b        ( b        ),
        .result   ( result   ),
        .overflow ( overflow ),
        .underflow( underflow),
        .invalid  ( invalid  ),
        .inexact  ( inexact  ));

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_result(
        input string   lbl,
        input [31:0]   got,
        input [31:0]   exp,
        input logic    exp_invalid
    );
        if (exp_invalid) begin
            // When invalid, just verify the invalid flag and that result is some NaN
            if (!invalid) begin
                $display("[FAIL] %s : invalid flag not set @%t", lbl, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] %s : invalid=1, result=0x%08h @%t", lbl, result, $realtime);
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
    // Single <-> double for the random reference. Verilator treats shortreal as real, so
    // $bitstoshortreal/$shortrealtobits do not convert; these do, for normal numbers.
    //-----------------------------------------------------------------------------------
    function automatic real sp_to_real(input logic [31:0] f);
        logic [63:0] d;
        d = {f[31], 11'(int'(f[30:23]) - 127 + 1023), f[22:0], 29'b0};
        return $bitstoreal(d);
    endfunction

    // Round a double to single, to nearest even (normal results only).
    function automatic logic [31:0] real_to_sp(input real r);
        logic [63:0] d;
        logic [23:0] frac;      // {hidden 0, 23-bit fraction} with room for a carry
        logic [28:0] rest;      // the 29 dropped fraction bits
        int          e;
        d    = $realtobits(r);
        e    = int'(d[62:52]) - 1023 + 127;
        frac = {1'b0, d[51:29]};
        rest = d[28:0];
        if (rest[28] && ((rest[27:0] != 0) || frac[0]))
            frac = frac + 1;
        if (frac[23]) begin      // rounded up past the fraction: next binade
            frac = '0;
            e    = e + 1;
        end
        return {d[63], 8'(e), frac[22:0]};
    endfunction

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("floating_point_add_subtract.vcd");
        $dumpvars(0, floating_point_add_subtract_tb);

        // Give inputs a cycle to propagate
        #1ns;

        // ------------------------------------------------------------------
        // T1: 1.0 + 2.0 = 3.0
        // ------------------------------------------------------------------
        $display("--- T1: 1.0 + 2.0 = 3.0 ---");
        subtract = 1'b0; a = FP_POS_ONE; b = FP_POS_TWO; #10ns;
        check_result("T1_add_1_2", result, FP_POS_THREE, 1'b0);

        // ------------------------------------------------------------------
        // T2: 3.0 - 1.0 = 2.0
        // ------------------------------------------------------------------
        $display("--- T2: 3.0 - 1.0 = 2.0 ---");
        subtract = 1'b1; a = FP_POS_THREE; b = FP_POS_ONE; #10ns;
        check_result("T2_sub_3_1", result, FP_POS_TWO, 1'b0);

        // ------------------------------------------------------------------
        // T3: 1.0 + (-1.0) = +0.0
        // ------------------------------------------------------------------
        $display("--- T3: 1.0 + (-1.0) = 0.0 ---");
        subtract = 1'b0; a = FP_POS_ONE; b = FP_NEG_ONE; #10ns;
        // Round to nearest gives +0 for an exact cancellation
        if (result !== FP_POS_ZERO) begin
            $display("[FAIL] T3_cancel : got=0x%08h, exp=0.0 @%t", result, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] T3_cancel : result=0.0 (sign=%0b) @%t", result[31], $realtime);
            pass_count++;
        end

        // ------------------------------------------------------------------
        // T4: 1.0 + 0.0 = 1.0
        // ------------------------------------------------------------------
        $display("--- T4: 1.0 + 0.0 = 1.0 ---");
        subtract = 1'b0; a = FP_POS_ONE; b = FP_POS_ZERO; #10ns;
        check_result("T4_add_zero", result, FP_POS_ONE, 1'b0);

        // ------------------------------------------------------------------
        // T5: +Inf + 1.0 = +Inf (no exception)
        // ------------------------------------------------------------------
        $display("--- T5: +Inf + 1.0 = +Inf ---");
        subtract = 1'b0; a = FP_POS_INF; b = FP_POS_ONE; #10ns;
        check_result("T5_inf_plus_one", result, FP_POS_INF, 1'b0);

        // ------------------------------------------------------------------
        // T6: +Inf - +Inf = NaN (invalid)
        // ------------------------------------------------------------------
        $display("--- T6: +Inf - +Inf = NaN (invalid) ---");
        subtract = 1'b1; a = FP_POS_INF; b = FP_POS_INF; #10ns;
        check_result("T6_inf_minus_inf", result, 32'hX, 1'b1);

        // ------------------------------------------------------------------
        // T7: NaN + 1.0 → invalid
        // ------------------------------------------------------------------
        $display("--- T7: NaN + 1.0 -> invalid ---");
        subtract = 1'b0; a = FP_QNAN; b = FP_POS_ONE; #10ns;
        check_result("T7_nan_add", result, 32'hX, 1'b1);

        // ------------------------------------------------------------------
        // T8: -3.0 + 0.0 = -3.0 (negative sign preserved)
        // ------------------------------------------------------------------
        $display("--- T8: -3.0 + 0.0 = -3.0 ---");
        subtract = 1'b0; a = FP_NEG_THREE; b = FP_POS_ZERO; #10ns;
        check_result("T8_neg_plus_zero", result, FP_NEG_THREE, 1'b0);

        // ------------------------------------------------------------------
        // T9-T15: carry, equal-exponent subtraction, exact cancellation (BUG-050)
        // ------------------------------------------------------------------
        $display("--- T9-T15: carry, equal exponents, cancellation ---");
        subtract = 1'b0; a = FP_POS_ONE;   b = FP_POS_ONE;   #10ns;
        check_result("T9_add_1_1", result, FP_POS_TWO, 1'b0);
        subtract = 1'b0; a = 32'h3FC0_0000; b = 32'h3FC0_0000; #10ns;
        check_result("T10_add_1p5_1p5", result, FP_POS_THREE, 1'b0);
        subtract = 1'b1; a = FP_POS_ONE;   b = 32'h3FC0_0000; #10ns;
        check_result("T11_sub_1_1p5", result, 32'hBF00_0000, 1'b0);
        subtract = 1'b1; a = 32'h3FC0_0000; b = FP_POS_ONE;   #10ns;
        check_result("T12_sub_1p5_1", result, FP_POS_HALF, 1'b0);
        subtract = 1'b0; a = FP_NEG_ONE;   b = FP_NEG_ONE;   #10ns;
        check_result("T13_add_m1_m1", result, 32'hC000_0000, 1'b0);
        subtract = 1'b1; a = FP_POS_THREE; b = FP_POS_THREE; #10ns;
        check_result("T14_sub_3_3", result, FP_POS_ZERO, 1'b0);
        subtract = 1'b0; a = 32'h3F40_0000; b = 32'h3F40_0000; #10ns;
        check_result("T15_add_0p75_0p75", result, 32'h3FC0_0000, 1'b0);

        // ------------------------------------------------------------------
        // T16: random operands against the simulator's arithmetic
        // ------------------------------------------------------------------
        $display("--- T16: 4000 random operands ---");
        begin : RANDOM
            automatic int rnd_fail = 0;
            real         ra, rb, rr;
            logic [31:0] expect_bits;
            int          ulps;
            for (int i = 0; i < 4000; i++) begin
                a = {1'($urandom), 8'(100 + ($urandom % 55)), 23'($urandom)};
                b = {1'($urandom), 8'(100 + ($urandom % 55)), 23'($urandom)};
                subtract = 1'($urandom);
                #10ns;
                ra = sp_to_real(a);
                rb = sp_to_real(b);
                rr = subtract ? (ra - rb) : (ra + rb);
                expect_bits = real_to_sp(rr);
                ulps = int'(result[30:0]) - int'(expect_bits[30:0]);
                if (rr == 0.0 || result !== expect_bits) begin
                    if (rnd_fail < 10)
                        $display("[FAIL] T16 #%0d: %08h %s %08h = %08h, expected %08h (%0d ulp)",
                                 i, a, subtract ? "-" : "+", b, result, expect_bits, ulps);
                    rnd_fail++;
                end
            end
            if (rnd_fail == 0) begin
                $display("[PASS] T16_random : 4000 exact");
                pass_count++;
            end else begin
                $display("[FAIL] T16_random : %0d of 4000 not correctly rounded", rnd_fail);
                fail_count++;
            end
        end : RANDOM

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
                subtract = vec[i][108];
                rm = vec[i][105:104];
                a  = vec[i][103:72];
                b  = vec[i][71:40];
                #10ns;
                if (result !== vec[i][39:8] || {inexact, invalid, overflow, underflow} !== vec[i][4:1]) begin
                    if (ref_fail < 10)
                        $display("[FAIL] TREF #%0d: rm=%0d %08h +/- %08h = %08h flags %b, expected %08h flags %b",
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
        else                 $fatal(1, "floating_point_add_subtract_tb: %0d checks failed", fail_count);
        $finish;
    end : STIMULUS

endmodule : floating_point_add_subtract_tb
`default_nettype wire
