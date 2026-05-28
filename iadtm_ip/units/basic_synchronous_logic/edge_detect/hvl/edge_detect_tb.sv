// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        edge_detect_tb.sv
// Description: Directed testbench for:
//                - behavioural_positive_edge_detect  (positive/rising edge → 1-cycle pulse)
//                - behavioural_negative_edge_detect  (negative/falling edge → 1-cycle pulse)
//
// DUT notes:
//   Both modules share the same port signature:
//     input  wire clock          — system clock
//     input  wire reset          — active-HIGH synchronous reset
//     input  wire signal         — data input to be edge-detected
//     output wire pulse          — single-cycle pulse output
//
//   Positive detect:  q <= signal on posedge; pulse = signal & ~q  (rises when signal goes 0→1)
//   Negative detect:  q <= signal on posedge; pulse = ~signal & q  (rises when signal goes 1→0)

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

    // Sample pulse one propagation-delay after the rising edge
    task automatic sample_pulse_after_posedge(output logic p_pos, p_neg);
        @(posedge clock);
        #1ns;
        p_pos = pos_pulse;
        p_neg = neg_pulse;
    endtask

    //=========================================================================
    // Test sequence
    //=========================================================================
    initial begin : TEST_SEQUENCE
        logic p_pos, p_neg;

        //----------------------------------------------------------------------
        // Release reset
        //----------------------------------------------------------------------
        reset = 1'b1;
        repeat (3) @(posedge clock);
        reset = 1'b0;
        @(posedge clock);
        #1ns;
        if (pos_pulse !== 1'b0 || neg_pulse !== 1'b0) begin
            $display("FAIL: pulse(s) asserted during reset (pos=%0b neg=%0b)", pos_pulse, neg_pulse);
            fail_count++;
        end else
            $display("PASS: both pulses de-asserted after reset");

        //----------------------------------------------------------------------
        // Hold signals low — no pulses expected
        //----------------------------------------------------------------------
        repeat (3) @(posedge clock);
        #1ns;
        if (pos_pulse !== 1'b0 || neg_pulse !== 1'b0) begin
            $display("FAIL: spurious pulse with signals stable low");
            fail_count++;
        end else
            $display("PASS: no pulse when signals held low");

        //----------------------------------------------------------------------
        // Rising edge on pos_signal → pos_pulse should fire for exactly 1 cycle
        //----------------------------------------------------------------------
        @(negedge clock); pos_signal = 1'b1;     // set between clocks
        sample_pulse_after_posedge(p_pos, p_neg); // clock captures rise
        if (p_pos !== 1'b1) begin
            $display("FAIL pos_edge: pos_pulse not asserted on rising edge (got %0b)", p_pos);
            fail_count++;
        end else
            $display("PASS pos_edge: pos_pulse asserted on cycle after rising edge");

        // Pulse must clear next cycle (signal still high, no new edge)
        sample_pulse_after_posedge(p_pos, p_neg);
        if (p_pos !== 1'b0) begin
            $display("FAIL pos_edge: pos_pulse not de-asserted after 1 cycle (got %0b)", p_pos);
            fail_count++;
        end else
            $display("PASS pos_edge: pos_pulse de-asserted after 1 cycle");

        // No neg_pulse should have fired during this
        if (p_neg !== 1'b0) begin
            $display("FAIL neg_edge: neg_pulse spuriously asserted during rising edge test");
            fail_count++;
        end

        //----------------------------------------------------------------------
        // Rising edge on neg_signal → neg_pulse should NOT fire (that's a rising edge)
        //----------------------------------------------------------------------
        @(negedge clock); neg_signal = 1'b1;
        sample_pulse_after_posedge(p_pos, p_neg);
        if (p_neg !== 1'b0) begin
            $display("FAIL neg_edge: neg_pulse asserted on RISING edge (should not, got %0b)", p_neg);
            fail_count++;
        end else
            $display("PASS neg_edge: neg_pulse correctly silent on rising edge");

        //----------------------------------------------------------------------
        // Falling edge on neg_signal → neg_pulse should fire for exactly 1 cycle
        //----------------------------------------------------------------------
        @(negedge clock); neg_signal = 1'b0;
        sample_pulse_after_posedge(p_pos, p_neg);
        if (p_neg !== 1'b1) begin
            $display("FAIL neg_edge: neg_pulse not asserted on falling edge (got %0b)", p_neg);
            fail_count++;
        end else
            $display("PASS neg_edge: neg_pulse asserted on cycle after falling edge");

        sample_pulse_after_posedge(p_pos, p_neg);
        if (p_neg !== 1'b0) begin
            $display("FAIL neg_edge: neg_pulse not de-asserted after 1 cycle (got %0b)", p_neg);
            fail_count++;
        end else
            $display("PASS neg_edge: neg_pulse de-asserted after 1 cycle");

        //----------------------------------------------------------------------
        // Falling edge on pos_signal → pos_pulse should NOT fire
        //----------------------------------------------------------------------
        @(negedge clock); pos_signal = 1'b0;
        sample_pulse_after_posedge(p_pos, p_neg);
        if (p_pos !== 1'b0) begin
            $display("FAIL pos_edge: pos_pulse asserted on FALLING edge (should not, got %0b)", p_pos);
            fail_count++;
        end else
            $display("PASS pos_edge: pos_pulse correctly silent on falling edge");

        //----------------------------------------------------------------------
        // Re-assert reset mid-run: pulses must clear immediately
        //----------------------------------------------------------------------
        @(negedge clock); pos_signal = 1'b1;
        @(posedge clock); #1ns;                   // rising edge captured
        reset = 1'b1;
        @(posedge clock); #1ns;                   // reset active
        if (pos_pulse !== 1'b0) begin
            $display("FAIL reset_mid: pos_pulse not cleared by synchronous reset");
            fail_count++;
        end else
            $display("PASS reset_mid: synchronous reset clears pos_pulse");
        reset = 1'b0; pos_signal = 1'b0;

        //----------------------------------------------------------------------
        // Summary
        //----------------------------------------------------------------------
        repeat (4) @(posedge clock);
        if (fail_count == 0)
            $display("[EDGE_DETECT_TB] ALL TESTS PASSED");
        else
            $display("[EDGE_DETECT_TB] %0d TEST(S) FAILED", fail_count);
        $finish;
    end : TEST_SEQUENCE

    // Timeout watchdog
    initial begin
        #10us;
        $display("[EDGE_DETECT_TB] TIMEOUT");
        $finish;
    end

endmodule : edge_detect_tb

`default_nettype wire
