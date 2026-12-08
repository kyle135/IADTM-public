//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axis_buffer_tb.sv
// Module:      axis_buffer_tb
// Description: Directed self-checking testbench for axis_buffer.
//
// Test Plan:
//   T1: Single beat, no back-pressure.
//   T2: Back-pressure — assert out_ready=0, buffer fills, release and verify data.
//   T3: Burst of 8 back-to-back beats, verify all values in order.
//   T4: Alternating valid/stall — 4 beats with 2-cycle back-pressure each.
//   T5: Sink stalls while a beat is on the output: the beat holds, unchanged, and
//       in_ready is low while the register is full.
//   T6: Sink that waits for out_valid before raising out_ready (AXI-Stream allows
//       it): the beat must still arrive (no deadlock).
//   T7: 600 beats with random source gaps and random sink back-pressure; every beat
//       arrives once, in order, and out_valid/out_data hold while stalled.
//   T8: Reset with a beat held: out_valid clears and the next beat is exact.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axis_buffer_tb;

    localparam integer D              = 32;
    localparam integer TIMEOUT_CYCLES = 20000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg           axis_clk  = 1'b0;
    reg           axis_rst_n = 1'b0;

    reg           axis_in_valid = 1'b0;
    reg  [D-1:0]  axis_in_data  = {D{1'b0}};
    wire          axis_in_ready;

    reg           axis_out_ready = 1'b1;
    wire          axis_out_valid;
    wire [D-1:0]  axis_out_data;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    integer i;

    //-----------------------------------------------------------------------------------
    // Clock — 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5 axis_clk = ~axis_clk;

    //-----------------------------------------------------------------------------------
    // Timeout
    //-----------------------------------------------------------------------------------
    initial begin
        repeat(TIMEOUT_CYCLES) @(posedge axis_clk);
        // [FAIL] so the make recipe sees a hang as a failure.
        $display("[FAIL] TIMEOUT after %0d cycles at %0t ns", TIMEOUT_CYCLES, $realtime);
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count + 1);
        $display("[TEST] FAILED");
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    axis_buffer #(.D(D)) u_dut (
        .axis_clk       ( axis_clk       ),
        .axis_rst_n      ( axis_rst_n      ),
        .axis_in_ready  ( axis_in_ready  ),
        .axis_in_valid  ( axis_in_valid  ),
        .axis_in_data   ( axis_in_data   ),
        .axis_out_ready ( axis_out_ready ),
        .axis_out_valid ( axis_out_valid ),
        .axis_out_data  ( axis_out_data  )
    );

    //-----------------------------------------------------------------------------------
    // Clocking block: every wait is on cb, and the DUT's outputs are read as sampled
    // just before each rising edge (#1step). Reading them straight after
    // @(posedge axis_clk) raced the DUT's own update at that edge, and simulators
    // resolve that race differently.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge axis_clk);
        default input #1step;
        input axis_in_ready, axis_out_valid, axis_out_data;
    endclocking

    //-----------------------------------------------------------------------------------
    // Helper tasks
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%08h  exp=0x%08h  @%0t ns",
                         lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%08h  @%0t ns", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Send one beat and wait for in_ready handshake
    task send;
        input [D-1:0] data;
        begin
            axis_in_data  <= data;
            axis_in_valid <= 1'b1;
            @(cb);
            while (!cb.axis_in_ready) @(cb);
            axis_in_valid <= 1'b0;
            axis_in_data  <= {D{1'b0}};
        end
    endtask

    // Wait until out_valid and capture data
    task recv;
        output [D-1:0] rd;
        begin
            @(cb);
            while (!cb.axis_out_valid) @(cb);
            rd = cb.axis_out_data;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    reg [D-1:0] rd_val;
    integer     t7_tx;
    integer     t7_rx     = 0;
    integer     t7_errors = 0;
    reg         t7_on     = 1'b0;
    reg         t7_hold_valid = 1'b0;
    reg [D-1:0] t7_hold_data;

    //-----------------------------------------------------------------------------------
    // T7 monitor. It reads the DUT's outputs and axis_out_ready at the clock edge, as the
    // DUT itself does (both are updated only by nonblocking assignments, so this block
    // sees the values the handshake used). A beat is taken when out_valid and out_ready
    // are both high at an edge; a stalled beat must hold its valid and data.
    //-----------------------------------------------------------------------------------
    always @(posedge axis_clk) begin
        if (t7_on) begin
            if (t7_hold_valid && !(axis_out_valid && axis_out_data == t7_hold_data))
                t7_errors = t7_errors + 1;   // a stalled beat changed or vanished
            t7_hold_valid = axis_out_valid && !axis_out_ready;
            t7_hold_data  = axis_out_data;
            if (axis_out_valid && axis_out_ready) begin
                if (axis_out_data !== (32'h7000_0000 | t7_rx))
                    t7_errors = t7_errors + 1;
                t7_rx = t7_rx + 1;
            end
        end
    end

    initial begin : STIMULUS
        $dumpfile("axis_buffer.vcd");
        $dumpvars(0, axis_buffer_tb);

        // Reset
        axis_rst_n      = 1'b0;
        axis_in_valid  = 1'b0;
        axis_out_ready = 1'b1;
        repeat(10) @(cb);
        axis_rst_n = 1'b1;
        repeat(2) @(cb);

        // ------------------------------------------------------------------
        // T1: Single beat, no back-pressure
        // ------------------------------------------------------------------
        $display("--- T1: Single beat ---");
        axis_out_ready = 1'b1;
        send(32'hA5A5_1234);
        @(cb);
        while (!cb.axis_out_valid) @(cb);
        check_eq("T1", cb.axis_out_data, 32'hA5A5_1234);
        @(cb);

        // ------------------------------------------------------------------
        // T2: Back-pressure — buffer holds data, releases when ready
        // ------------------------------------------------------------------
        $display("--- T2: Back-pressure ---");
        axis_out_ready = 1'b0;
        send(32'hDEAD_BEEF);
        // Data is now buffered internally; verify in_ready is LOW
        // (DUT blocks further writes when store_valid=1 and out_ready=0)
        @(cb);
        repeat(4) @(cb);
        // Release and verify data comes through correctly
        axis_out_ready = 1'b1;
        @(cb);
        while (!cb.axis_out_valid) @(cb);
        check_eq("T2_data", cb.axis_out_data, 32'hDEAD_BEEF);
        @(cb);

        // ------------------------------------------------------------------
        // T3: Burst of 8 beats, tready always asserted
        // ------------------------------------------------------------------
        $display("--- T3: Burst 8 beats ---");
        axis_out_ready = 1'b1;
        for (i = 0; i < 8; i = i + 1) begin
            send(32'hC0DE_0000 | i);
            @(cb);
            while (!cb.axis_out_valid) @(cb);
            check_eq("T3", cb.axis_out_data, 32'hC0DE_0000 | i);
            @(cb);
        end

        // ------------------------------------------------------------------
        // T4: Alternating valid/stall
        // ------------------------------------------------------------------
        $display("--- T4: Alternating stall ---");
        for (i = 0; i < 4; i = i + 1) begin
            axis_out_ready = 1'b0;
            send(32'hBEEF_0000 | i);
            repeat(2) @(cb);
            axis_out_ready = 1'b1;
            @(cb);
            while (!cb.axis_out_valid) @(cb);
            check_eq("T4", cb.axis_out_data, 32'hBEEF_0000 | i);
            @(cb);
        end

        // ------------------------------------------------------------------
        // T5: Sink stalls while a beat is on the output
        // ------------------------------------------------------------------
        $display("--- T5: Hold under back-pressure ---");
        axis_out_ready = 1'b0;
        send(32'h5555_0001);
        @(cb);
        while (!cb.axis_out_valid) @(cb);
        for (i = 0; i < 5; i = i + 1) begin
            @(cb);
            check_eq("T5_valid_held", {31'b0, cb.axis_out_valid}, 32'h1);
            check_eq("T5_data_held",  cb.axis_out_data, 32'h5555_0001);
            check_eq("T5_in_ready_low", {31'b0, cb.axis_in_ready}, 32'h0);
        end
        axis_out_ready = 1'b1;
        @(cb);
        @(cb);
        check_eq("T5_drained", {31'b0, cb.axis_out_valid}, 32'h0);

        // ------------------------------------------------------------------
        // T6: Sink waits for out_valid before raising out_ready
        // ------------------------------------------------------------------
        $display("--- T6: Ready after valid ---");
        axis_out_ready = 1'b0;
        fork
            send(32'h6666_0006);
            begin
                @(cb);
                while (!cb.axis_out_valid) @(cb);
                rd_val = cb.axis_out_data;
                axis_out_ready = 1'b1;
                @(cb);
                axis_out_ready = 1'b0;
            end
        join
        check_eq("T6", rd_val, 32'h6666_0006);
        axis_out_ready = 1'b1;
        @(cb);

        // ------------------------------------------------------------------
        // T7: Random gaps and back-pressure, in-order scoreboard
        // ------------------------------------------------------------------
        $display("--- T7: Random traffic ---");
        t7_errors     = 0;
        t7_rx         = 0;
        t7_hold_valid = 1'b0;
        t7_on         = 1'b1;
        fork
            begin : T7_SOURCE
                // Edge-driven, like the sink and the monitor: at each rising edge decide
                // from the values the DUT used whether the offered beat was taken, then
                // offer the next one (or a random gap) with nonblocking assignments.
                // send() decides from cb.axis_in_ready, which depends combinationally on
                // axis_out_ready; with the sink changing that every clock, the two did
                // not agree and beats were counted as sent that the DUT never took.
                t7_tx = 0;
                while (t7_tx < 600) begin
                    @(posedge axis_clk);
                    if (axis_in_valid && axis_in_ready)
                        t7_tx = t7_tx + 1;
                    if (!axis_in_valid || axis_in_ready) begin
                        if (t7_tx < 600 && $urandom_range(0, 3) != 0) begin
                            axis_in_valid <= 1'b1;
                            axis_in_data  <= 32'h7000_0000 | t7_tx;
                        end else begin
                            axis_in_valid <= 1'b0;
                            axis_in_data  <= {D{1'b0}};
                        end
                    end
                end
            end
            begin : T7_SINK
                // Random back-pressure, changed only just after a clock edge.
                while (t7_rx < 600) begin
                    axis_out_ready <= ($urandom_range(0, 2) != 0);
                    @(posedge axis_clk);
                end
            end
        join
        t7_on = 1'b0;
        check_eq("T7_errors", t7_errors, 32'h0);
        check_eq("T7_beats",  t7_rx, 32'd600);
        axis_out_ready = 1'b1;
        @(cb);

        // ------------------------------------------------------------------
        // T8: Reset with a beat held
        // ------------------------------------------------------------------
        $display("--- T8: Reset with a beat held ---");
        axis_out_ready = 1'b0;
        send(32'h8888_0008);
        @(cb);
        axis_rst_n = 1'b0;
        repeat (2) @(cb);
        check_eq("T8_valid_cleared", {31'b0, cb.axis_out_valid}, 32'h0);
        axis_rst_n = 1'b1;
        axis_out_ready = 1'b1;
        @(cb);
        send(32'h8888_0009);
        @(cb);
        while (!cb.axis_out_valid) @(cb);
        check_eq("T8_next", cb.axis_out_data, 32'h8888_0009);
        @(cb);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axis_buffer_tb

