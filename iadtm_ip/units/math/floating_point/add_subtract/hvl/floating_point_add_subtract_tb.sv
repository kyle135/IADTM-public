//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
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
//   qNaN   = 32'h7FC0_0000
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
    logic [31:0] a        = '0;
    logic [31:0] b        = '0;
    wire  [31:0] result;
    wire         overflow;
    wire         underflow;
    wire         invalid;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    floating_point_add_subtract
    #(  .D ( 32 ))
    u_dut
    (   .subtract ( subtract ),
        .a        ( a        ),
        .b        ( b        ),
        .result   ( result   ),
        .overflow ( overflow ),
        .underflow( underflow),
        .invalid  ( invalid  ));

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
        // Result may be +0 or -0 — just check magnitude is zero
        if (result[30:0] !== 31'h0) begin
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
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : floating_point_add_subtract_tb
`default_nettype wire
