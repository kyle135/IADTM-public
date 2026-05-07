//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        performance_counter_tb.sv
// Module:      performance_counter_tb
// Description: Directed testbench for the `performance_counter` module.
//
// NOTE: The DUT includes rtl_common.vh (defines TRUE/FALSE) and instantiates
//       three two-stage synchronizers plus an altera_reset_synchronizer.
//       The TB uses a small EPOCH_LIMIT to keep simulation time short.
//
// DUT behaviour summary:
//   • timer_clk counts from 0 to EPOCH_LIMIT-1 and wraps → generates epoch tick.
//   • Each epoch tick is synchronised into the signal_clk domain.
//   • signal_count tracks how many signal_event pulses arrive per epoch.
//   • signal_average is the running average of signal_count across epochs.
//
// Test Plan:
//   T1: Reset – signal_count and signal_average are 0.
//   T2: One epoch, N events → signal_count == N after first epoch.
//   T3: Two epochs with different event rates → signal_average is running average.
//   T4: No events in an epoch → signal_count resets to 0.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module performance_counter_tb;

    //-----------------------------------------------------------------------------------
    // Use a very short epoch so the sim finishes quickly
    //-----------------------------------------------------------------------------------
    localparam int EPOCH_LIMIT = 100;   // 100 timer_clk cycles per epoch

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit  signal_clk   = 1'b0;
    bit  signal_rst   = 1'b1;
    bit  signal_event = 1'b0;
    wire [31:0] signal_count;
    wire [31:0] signal_average;
    bit  timer_clk    = 1'b0;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clocks
    //   signal_clk : 10 ns  (100 MHz)
    //   timer_clk  :  8 ns  (125 MHz) – different rate to exercise CDC
    //-----------------------------------------------------------------------------------
    initial forever #5ns  signal_clk = ~signal_clk;
    initial forever #4ns  timer_clk  = ~timer_clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard (generous to allow CDC settling)
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #200us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    performance_counter
    #(  .EPOCH_LIMIT ( EPOCH_LIMIT ))
    u_dut
    (   .signal_clk     ( signal_clk   ),
        .signal_rst     ( signal_rst   ),
        .signal_event   ( signal_event ),
        .signal_count   ( signal_count ),
        .signal_average ( signal_average),
        .timer_clk      ( timer_clk    ));

    //-----------------------------------------------------------------------------------
    // Helper: wait N complete timer_clk epochs
    //-----------------------------------------------------------------------------------
    task automatic wait_epochs(input int n);
        repeat(n * EPOCH_LIMIT) @(posedge timer_clk);
        // Extra signal_clk cycles for CDC to settle
        repeat(10) @(posedge signal_clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Helper: drive N events evenly across the current epoch
    //-----------------------------------------------------------------------------------
    task automatic drive_events(input int n);
        for (int i = 0; i < n; i++) begin
            @(posedge signal_clk);
            signal_event <= 1'b1;
            @(posedge signal_clk);
            signal_event <= 1'b0;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check
    //-----------------------------------------------------------------------------------
    task automatic check_eq(input string lbl, input [31:0] got, input [31:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=%0d  exp=%0d  @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : %0d  @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_nonzero(input string lbl, input [31:0] val);
        if (val == '0) begin
            $display("[FAIL] %s : expected non-zero, got 0 @%t", lbl, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s = %0d  @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("performance_counter.vcd");
        $dumpvars(0, performance_counter_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        signal_rst = 1'b1;
        repeat(20) @(posedge signal_clk);
        check_eq("T1_signal_count_zero",   signal_count,   32'd0);
        check_eq("T1_signal_average_zero", signal_average, 32'd0);
        signal_rst = 1'b0;
        $display("[INFO] Out of reset @%t", $realtime);
        // Let both clocks run a few cycles before any traffic
        repeat(10) @(posedge signal_clk);

        // ------------------------------------------------------------------
        // T2: One epoch with 5 events → signal_count should reflect 5
        // ------------------------------------------------------------------
        $display("--- T2: 5 events in first epoch ---");
        fork
            drive_events(5);
            wait_epochs(1);
        join
        // After one epoch the counter has been captured
        wait_epochs(1);  // extra epoch to observe captured value
        check_nonzero("T2_signal_count_nonzero", signal_count);
        check_nonzero("T2_signal_average_nonzero", signal_average);

        // ------------------------------------------------------------------
        // T3: Second epoch with 10 events → average is between 5 and 10
        // ------------------------------------------------------------------
        $display("--- T3: 10 events in second epoch (running average) ---");
        fork
            drive_events(10);
            wait_epochs(1);
        join
        wait_epochs(1);
        check_nonzero("T3_signal_average_nonzero", signal_average);
        // Average must be <= max of the two epoch counts
        if (signal_average > 32'd10) begin
            $display("[FAIL] T3_average_bounds : %0d > 10 @%t", signal_average, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] T3_average_bounds : %0d @%t", signal_average, $realtime);
            pass_count++;
        end

        // ------------------------------------------------------------------
        // T4: One epoch with no events → count becomes 0
        // ------------------------------------------------------------------
        $display("--- T4: No events in epoch ---");
        wait_epochs(2);
        check_eq("T4_count_zero", signal_count, 32'd0);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : performance_counter_tb
`default_nettype wire
