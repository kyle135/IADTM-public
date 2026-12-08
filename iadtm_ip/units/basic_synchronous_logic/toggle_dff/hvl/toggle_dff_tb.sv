// ============================================================================
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        toggle_dff_tb.sv
// Module:      toggle_dff_tb
// Description: iverilog-compatible directed TB for toggle_flip_flop.
//
// DUT: toggle_flip_flop -> behavioural_toggle_flip_flop
//   Active-high asynchronous reset.
//   When toggle=1: dataOut flips on posedge clock.
//   When toggle=0: dataOut holds.
//
// Tests:
//   T1 - Reset assertion: dataOut=0 while reset=1
//   T2 - Hold:  toggle=0, dataOut stays 0 for 4 cycles
//   T3 - Flip:  toggle=1, dataOut flips each cycle (8 checks)
//   T4 - Mixed: toggle=0 hold then toggle=1 resume
//   T5 - Reset mid-run: async reset forces dataOut=0
// ============================================================================
`timescale 1ns/1ps

module toggle_dff_tb;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg  clock  ;
    reg  reset  ;
    reg  toggle ;
    wire dataOut;

    // -------------------------------------------------------------------------
    // Scoreboard
    // -------------------------------------------------------------------------
    integer pass_count;
    integer fail_count;
    reg     expected_val;

    // -------------------------------------------------------------------------
    // Clock: 10 ns period
    // -------------------------------------------------------------------------
    initial clock = 1'b0;
    always #5 clock = ~clock;

    // -------------------------------------------------------------------------
    // DUT instance
    // -------------------------------------------------------------------------
    toggle_flip_flop u_dut (
        .clock  (clock  ),
        .reset  (reset  ),
        .toggle (toggle ),
        .dataOut(dataOut)
    );

    // -------------------------------------------------------------------------
    // Check task
    // -------------------------------------------------------------------------
    task check_out;
        input [127:0] lbl;
        input         expected;
        input         actual;
        begin
            if (expected !== actual) begin
                $display("[FAIL] %0s : expected=%b got=%b", lbl, expected, actual);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : dataOut=%b", lbl, actual);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    initial begin
        pass_count = 0;
        fail_count = 0;

        // Assert reset immediately (async reset fires on rising edge of reset)
        reset  = 1'b1;
        toggle = 1'b0;

        // =====================================================================
        // T1 - Reset assertion: dataOut must be 0 while reset=1
        // =====================================================================
        @(posedge clock); #1;
        check_out("T1_reset_0", 1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T1_reset_1", 1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T1_reset_2", 1'b0, dataOut);

        // =====================================================================
        // T2 - Hold: release reset, toggle=0, dataOut stays 0
        // =====================================================================
        @(negedge clock); reset = 1'b0; toggle = 1'b0;
        @(posedge clock); #1;
        check_out("T2_hold_0", 1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T2_hold_1", 1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T2_hold_2", 1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T2_hold_3", 1'b0, dataOut);

        // =====================================================================
        // T3 - Flip: toggle=1, dataOut flips every clock (8 cycles)
        // =====================================================================
        @(negedge clock); toggle = 1'b1;
        expected_val = 1'b0;  // dataOut is currently 0 before the flips

        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_0", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_1", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_2", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_3", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_4", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_5", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_6", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T3_flip_7", expected_val, dataOut);
        // After 8 flips from 0: expected_val = 0 again

        // =====================================================================
        // T4 - Mixed: hold 2 cycles then flip 2 cycles
        // =====================================================================
        @(negedge clock); toggle = 1'b0;
        @(posedge clock); #1;
        check_out("T4_hold_0", expected_val, dataOut);
        @(posedge clock); #1;
        check_out("T4_hold_1", expected_val, dataOut);
        @(negedge clock); toggle = 1'b1;
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T4_flip_0", expected_val, dataOut);
        @(posedge clock); #1; expected_val = ~expected_val;
        check_out("T4_flip_1", expected_val, dataOut);

        // =====================================================================
        // T5 - Reset mid-run: async reset forces dataOut=0 immediately
        // =====================================================================
        @(negedge clock); reset = 1'b1;
        // Async reset fires on posedge reset; check after 1ns settle
        #1;
        check_out("T5_async_rst",  1'b0, dataOut);
        @(posedge clock); #1;
        check_out("T5_reset_held", 1'b0, dataOut);

        // =====================================================================
        // Summary
        // =====================================================================
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $display("[TEST] FAILED");
        $finish;
    end

endmodule : toggle_dff_tb
