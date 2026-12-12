//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        floating_point_compare_tb.sv
// Module:      floating_point_compare_tb
// Description: Directed testbench for `floating_point_compare` (combinational).
//
// IEEE 754 SP bit-patterns used:
//   +0.0  = 32'h0000_0000
//   -0.0  = 32'h8000_0000
//   +0.5  = 32'h3F00_0000
//   +1.0  = 32'h3F80_0000
//   -1.0  = 32'hBF80_0000
//   +2.0  = 32'h4000_0000
//   +Inf  = 32'h7F80_0000
//   -Inf  = 32'hFF80_0000
//   NaN   = 32'h7FC0_0000 (signalling in legacy MIPS: fraction bit 22 set)
//
// Test Plan:
//   T1: 1.0  >  0.5  → gt=1, eq=0, lt=0, unordered=0
//   T2: 1.0 ==  1.0  → gt=0, eq=1, lt=0, unordered=0
//   T3: 0.5  <  1.0  → gt=0, eq=0, lt=1, unordered=0
//   T4: +0.0 == -0.0  → eq=1  (IEEE 754: both zeros equal regardless of sign)
//   T5: -1.0  < +1.0  → lt=1  (different signs)
//   T6: +Inf  > +2.0  → gt=1
//   T7: -Inf  < -1.0  → lt=1  (more negative)
//   T8: NaN vs 1.0   → unordered=1
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module floating_point_compare_tb;

    //-----------------------------------------------------------------------------------
    // IEEE 754 SP constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] FP_POS_ZERO = 32'h0000_0000;
    localparam logic [31:0] FP_NEG_ZERO = 32'h8000_0000;
    localparam logic [31:0] FP_POS_HALF = 32'h3F00_0000;
    localparam logic [31:0] FP_POS_ONE  = 32'h3F80_0000;
    localparam logic [31:0] FP_NEG_ONE  = 32'hBF80_0000;
    localparam logic [31:0] FP_POS_TWO  = 32'h4000_0000;
    localparam logic [31:0] FP_POS_INF  = 32'h7F80_0000;
    localparam logic [31:0] FP_NEG_INF  = 32'hFF80_0000;
    localparam logic [31:0] FP_QNAN     = 32'h7FC0_0000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    logic [31:0] a = '0;
    logic [31:0] b = '0;
    wire         gt;
    wire         eq;
    wire         lt;
    wire         unordered;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    floating_point_compare
    #(  .D ( 32 ))
    u_dut
    (   .a         ( a         ),
        .b         ( b         ),
        .gt        ( gt        ),
        .eq        ( eq        ),
        .lt        ( lt        ),
        .unordered ( unordered ));

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task automatic check_cmp(
        input string lbl,
        input logic  exp_gt, exp_eq, exp_lt, exp_unord
    );
        logic ok;
        ok = (gt === exp_gt) && (eq === exp_eq) &&
             (lt === exp_lt) && (unordered === exp_unord);
        if (!ok) begin
            $display("[FAIL] %s : got gt=%0b eq=%0b lt=%0b unord=%0b | exp gt=%0b eq=%0b lt=%0b unord=%0b @%t",
                     lbl, gt, eq, lt, unordered,
                     exp_gt, exp_eq, exp_lt, exp_unord, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : gt=%0b eq=%0b lt=%0b unord=%0b @%t",
                     lbl, gt, eq, lt, unordered, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("floating_point_compare.vcd");
        $dumpvars(0, floating_point_compare_tb);
        #1ns;

        // ------------------------------------------------------------------
        // T1: 1.0 > 0.5
        // ------------------------------------------------------------------
        $display("--- T1: 1.0 > 0.5 ---");
        a = FP_POS_ONE; b = FP_POS_HALF; #10ns;
        check_cmp("T1_gt", 1'b1, 1'b0, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T2: 1.0 == 1.0
        // ------------------------------------------------------------------
        $display("--- T2: 1.0 == 1.0 ---");
        a = FP_POS_ONE; b = FP_POS_ONE; #10ns;
        check_cmp("T2_eq", 1'b0, 1'b1, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T3: 0.5 < 1.0
        // ------------------------------------------------------------------
        $display("--- T3: 0.5 < 1.0 ---");
        a = FP_POS_HALF; b = FP_POS_ONE; #10ns;
        check_cmp("T3_lt", 1'b0, 1'b0, 1'b1, 1'b0);

        // ------------------------------------------------------------------
        // T4: +0.0 == -0.0  (IEEE 754 rule)
        // ------------------------------------------------------------------
        $display("--- T4: +0.0 == -0.0 ---");
        a = FP_POS_ZERO; b = FP_NEG_ZERO; #10ns;
        check_cmp("T4_zero_eq", 1'b0, 1'b1, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T5: -1.0 < +1.0
        // ------------------------------------------------------------------
        $display("--- T5: -1.0 < +1.0 ---");
        a = FP_NEG_ONE; b = FP_POS_ONE; #10ns;
        check_cmp("T5_neg_lt_pos", 1'b0, 1'b0, 1'b1, 1'b0);

        // ------------------------------------------------------------------
        // T6: +Inf > +2.0
        // ------------------------------------------------------------------
        $display("--- T6: +Inf > +2.0 ---");
        a = FP_POS_INF; b = FP_POS_TWO; #10ns;
        check_cmp("T6_inf_gt", 1'b1, 1'b0, 1'b0, 1'b0);

        // ------------------------------------------------------------------
        // T7: -Inf < -1.0
        // ------------------------------------------------------------------
        $display("--- T7: -Inf < -1.0 ---");
        a = FP_NEG_INF; b = FP_NEG_ONE; #10ns;
        check_cmp("T7_neginf_lt", 1'b0, 1'b0, 1'b1, 1'b0);

        // ------------------------------------------------------------------
        // T8: NaN vs 1.0 → unordered
        // ------------------------------------------------------------------
        $display("--- T8: NaN vs 1.0 -> unordered ---");
        a = FP_QNAN; b = FP_POS_ONE; #10ns;
        check_cmp("T8_nan_unordered", 1'b0, 1'b0, 1'b0, 1'b1);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : floating_point_compare_tb
`default_nettype wire
