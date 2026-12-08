// ============================================================================
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        left_shift_register_tb.sv
// Module:      left_shift_register_tb
// Description: iverilog-compatible directed TB for left_shift_register.
//
// Tests:
//   T1 - Reset: sync reset clears parallel_out, serial_out=0
//   T2 - Parallel load: load_en loads parallel_in verbatim
//   T3 - Shift zeros: shift_en shifts left inserting 0
//   T4 - Shift ones: shift_en shifts left inserting 1
//   T5 - Hold: no shift_en / load_en, output stable
//   T6 - Load priority over shift
//   T7 - Reset mid-run clears to zero
// ============================================================================
`timescale 1ns/1ps

module left_shift_register_tb;

    localparam integer RW = 8;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg              clk;
    reg              rst;
    reg              shift_en;
    reg              load_en;
    reg              serial_in;
    reg  [RW-1:0]    parallel_in;
    wire [RW-1:0]    parallel_out;
    wire             serial_out;

    // -------------------------------------------------------------------------
    // Scoreboard
    // -------------------------------------------------------------------------
    integer       pass_count;
    integer       fail_count;
    reg [RW-1:0]  expected_vec;
    reg [RW-1:0]  held_val;
    integer       i;

    // -------------------------------------------------------------------------
    // Clock: 10 ns period
    // -------------------------------------------------------------------------
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // DUT
    // -------------------------------------------------------------------------
    left_shift_register #(.RW(RW)) u_dut (
        .clk         (clk        ),
        .rst         (rst        ),
        .shift_en    (shift_en   ),
        .load_en     (load_en    ),
        .serial_in   (serial_in  ),
        .parallel_in (parallel_in),
        .parallel_out(parallel_out),
        .serial_out  (serial_out )
    );

    // -------------------------------------------------------------------------
    // Check tasks
    // -------------------------------------------------------------------------
    task check_vec;
        input [127:0] lbl;
        input [RW-1:0] expected;
        input [RW-1:0] got;
        begin
            if (expected !== got) begin
                $display("[FAIL] %0s : exp=0x%0h got=0x%0h", lbl, expected, got);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%0h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_bit;
        input [127:0] lbl;
        input         expected;
        input         got;
        begin
            if (expected !== got) begin
                $display("[FAIL] %0s : exp=%b got=%b", lbl, expected, got);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %b", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    initial begin
        pass_count   = 0;
        fail_count   = 0;
        rst          = 1'b0;
        shift_en     = 1'b0;
        load_en      = 1'b0;
        serial_in    = 1'b0;
        parallel_in  = {RW{1'b0}};

        // =====================================================================
        // T1 - Sync reset
        // =====================================================================
        @(negedge clk); rst = 1'b1;
        @(posedge clk); #1;
        check_vec("T1_reset_out",  {RW{1'b0}}, parallel_out);
        check_bit("T1_serial_out", 1'b0, serial_out);
        @(negedge clk); rst = 1'b0;

        // =====================================================================
        // T2 - Parallel load
        // =====================================================================
        @(negedge clk); parallel_in = 8'hA5; load_en = 1'b1;
        @(posedge clk); #1; @(negedge clk); load_en = 1'b0;
        check_vec("T2_load_A5",       8'hA5, parallel_out);
        check_bit("T2_serial_out_msb", 1'b1, serial_out);  // 8'hA5 = 1010_0101, MSB=1

        // =====================================================================
        // T3 - Shift in zeros (8 shifts)
        // =====================================================================
        @(negedge clk); shift_en = 1'b1; serial_in = 1'b0;
        expected_vec = parallel_out;
        for (i = 0; i < RW; i = i + 1) begin
            expected_vec = {expected_vec[RW-2:0], 1'b0};
            @(posedge clk); #1;
            check_vec("T3_shift_zero", expected_vec, parallel_out);
        end
        @(negedge clk); shift_en = 1'b0;

        // =====================================================================
        // T4 - Load then shift in ones (8 shifts)
        // =====================================================================
        @(negedge clk); parallel_in = 8'h00; load_en = 1'b1;
        @(posedge clk); #1; @(negedge clk); load_en = 1'b0;
        @(negedge clk); shift_en = 1'b1; serial_in = 1'b1;
        expected_vec = 8'h00;
        for (i = 0; i < RW; i = i + 1) begin
            expected_vec = {expected_vec[RW-2:0], 1'b1};
            @(posedge clk); #1;
            check_vec("T4_shift_one", expected_vec, parallel_out);
            check_bit("T4_serial_msb", expected_vec[RW-1], serial_out);
        end
        @(negedge clk); shift_en = 1'b0;

        // =====================================================================
        // T5 - Hold: neither shift_en nor load_en, output stable for 4 cycles
        // =====================================================================
        held_val = parallel_out;
        repeat (4) @(posedge clk); #1;
        check_vec("T5_hold", held_val, parallel_out);

        // =====================================================================
        // T6 - Load priority: load_en and shift_en both high → load wins
        // =====================================================================
        @(negedge clk); parallel_in = 8'h3C; load_en = 1'b1; shift_en = 1'b1; serial_in = 1'b0;
        @(posedge clk); #1; @(negedge clk); load_en = 1'b0; shift_en = 1'b0;
        check_vec("T6_load_priority", 8'h3C, parallel_out);

        // =====================================================================
        // T7 - Reset mid-run
        // =====================================================================
        @(negedge clk); shift_en = 1'b1; serial_in = 1'b1;
        @(posedge clk); @(posedge clk);
        @(negedge clk); rst = 1'b1; shift_en = 1'b0;
        @(posedge clk); #1;
        check_vec("T7_rst_mid_run", {RW{1'b0}}, parallel_out);
        @(negedge clk); rst = 1'b0;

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

endmodule : left_shift_register_tb
