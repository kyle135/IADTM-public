// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        edge_detect_tb.sv
// Description: Directed testbench for:
//                - behavioural_positive_edge_detect  (positive/rising edge → 1-cycle pulse)
//                - behavioural_negative_edge_detect  (negative/falling edge → 1-cycle pulse)
//
// DUT notes:
//   Both modules share the same port signature:
//     input  wire clock          — system clock
//     input  wire reset          — active-HIGH asynchronous reset
//     input  wire signal         — data input to be edge-detected
//     output wire pulse          — single-cycle pulse output
//
//   Positive detect:  q <= signal on posedge; pulse = signal & ~q  (rises when signal goes 0→1)
//   Negative detect:  q <= signal on posedge; pulse = ~signal & q  (rises when signal goes 1→0)
//   The pulse is combinational: high from the input change until the next rising
//   edge, so one whole cycle for an input that changes just after a rising edge.

`default_nettype none

module edge_detect_tb;

    //=========================================================================
    // Shared signals
    //=========================================================================
    reg clock  = 1'b0;
    reg reset  = 1'b1;

    reg pos_signal = 1'b0;
    reg neg_signal = 1'b0;

    wire pos_pulse;
    wire neg_pulse;

    //=========================================================================
    // DUTs
    //=========================================================================
    behavioural_positive_edge_detect u_pos (
        .clock  (clock),
        .reset  (reset),
        .signal (pos_signal),
        .pulse  (pos_pulse)
    );

    behavioural_negative_edge_detect u_neg (
        .clock  (clock),
        .reset  (reset),
        .signal (neg_signal),
        .pulse  (neg_pulse)
    );

    //=========================================================================
    // Clock: 10 ns period = 100 MHz
    //=========================================================================
    always #5ns clock = ~clock;

    //=========================================================================
    // Helper
    //=========================================================================
    int fail_count = 0;

    task automatic expect_pulses(input string what, input logic e_pos, input logic e_neg);
        if (pos_pulse !== e_pos || neg_pulse !== e_neg) begin
            $display("FAIL %s: pos_pulse=%b neg_pulse=%b, expected %b %b",
                     what, pos_pulse, neg_pulse, e_pos, e_neg);
            fail_count++;
        end else
            $display("PASS %s: pos_pulse=%b neg_pulse=%b", what, pos_pulse, neg_pulse);
    endtask

    // Inputs change 1 ns after a rising edge, as a signal from a register on this
    // clock would; the pulse is high from then until the next rising edge.
    task automatic after_posedge();
        @(posedge clock);
        #1ns;
    endtask

    //=========================================================================
    // Test sequence
    //=========================================================================
    initial begin : TEST_SEQUENCE
        // Reset with both inputs low
        reset = 1'b1;
        repeat (3) after_posedge();
        expect_pulses("in reset, inputs low", 1'b0, 1'b0);
        reset = 1'b0;

        // Inputs held low: no pulses
        repeat (3) after_posedge();
        expect_pulses("inputs held low", 1'b0, 1'b0);

        // pos_signal 0->1: pos_pulse for exactly the one cycle
        pos_signal = 1'b1;
        #1ns expect_pulses("pos_signal rises, same cycle", 1'b1, 1'b0);
        @(negedge clock);
        expect_pulses("pos_signal rises, mid-cycle", 1'b1, 1'b0);
        after_posedge();
        expect_pulses("pos_signal held high, next cycle", 1'b0, 1'b0);
        after_posedge();
        expect_pulses("pos_signal held high, two cycles on", 1'b0, 1'b0);

        // neg_signal 0->1: neg_pulse stays low
        neg_signal = 1'b1;
        #1ns expect_pulses("neg_signal rises", 1'b0, 1'b0);
        after_posedge();
        expect_pulses("neg_signal held high", 1'b0, 1'b0);

        // neg_signal 1->0: neg_pulse for exactly the one cycle
        neg_signal = 1'b0;
        #1ns expect_pulses("neg_signal falls, same cycle", 1'b0, 1'b1);
        @(negedge clock);
        expect_pulses("neg_signal falls, mid-cycle", 1'b0, 1'b1);
        after_posedge();
        expect_pulses("neg_signal held low, next cycle", 1'b0, 1'b0);

        // pos_signal 1->0: pos_pulse stays low
        pos_signal = 1'b0;
        #1ns expect_pulses("pos_signal falls", 1'b0, 1'b0);
        after_posedge();
        expect_pulses("pos_signal held low", 1'b0, 1'b0);

        // Both inputs change together: each detector sees only its own edge
        pos_signal = 1'b1; neg_signal = 1'b1;
        after_posedge();
        pos_signal = 1'b0; neg_signal = 1'b0;
        #1ns expect_pulses("both fall together", 1'b0, 1'b1);
        after_posedge();
        pos_signal = 1'b1; neg_signal = 1'b1;
        #1ns expect_pulses("both rise together", 1'b1, 1'b0);
        after_posedge();
        expect_pulses("both held high", 1'b0, 1'b0);

        // Asynchronous reset between edges clears the stored samples at once. With
        // both inputs high the positive detector then reads the input as a new
        // rising edge, during reset and for one cycle after it; the negative
        // detector stays low.
        #2ns reset = 1'b1;
        #1ns expect_pulses("asynchronous reset, inputs high", 1'b1, 1'b0);
        after_posedge();
        expect_pulses("held in reset, inputs high", 1'b1, 1'b0);
        reset = 1'b0;
        #1ns expect_pulses("reset released, inputs high", 1'b1, 1'b0);
        after_posedge();
        expect_pulses("one cycle after reset, inputs high", 1'b0, 1'b0);

        // Summary
        repeat (2) after_posedge();
        if (fail_count == 0)
            $display("[EDGE_DETECT_TB] ALL TESTS PASSED");
        else
            $fatal(1, "[EDGE_DETECT_TB] %0d TEST(S) FAILED", fail_count);
        $finish;
    end : TEST_SEQUENCE

    // Timeout watchdog
    initial begin
        #10us;
        $fatal(1, "[EDGE_DETECT_TB] TIMEOUT");
    end

endmodule : edge_detect_tb

`default_nettype wire
