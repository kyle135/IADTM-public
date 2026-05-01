//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        left_shift_register_tb.sv
// Module:      left_shift_register_tb
// Description: Directed testbench for left_shift_register.
//
// Test plan:
//   1. Reset            : after sync reset, parallel_out = 0, serial_out = 0
//   2. Parallel load    : load_en loads parallel_in verbatim
//   3. Shift enable     : each cycle shifts left, serial_in enters at bit 0
//   4. Serial out       : serial_out equals MSB of shift register
//   5. Hold             : when neither shift_en nor load_en, output is stable
//   6. Load priority    : when both load_en and shift_en, load takes precedence
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module left_shift_register_tb;

    localparam int RW         = 8;
    localparam real CLK_PERIOD = 10.0;

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    reg              clk         = 1'b0;
    reg              rst         = 1'b0;
    reg              shift_en    = 1'b0;
    reg              load_en     = 1'b0;
    reg              serial_in   = 1'b0;
    reg  [RW-1:0]    parallel_in = '0;
    wire [RW-1:0]    parallel_out;
    wire             serial_out;

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    always #(CLK_PERIOD/2) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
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

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check_vec(input string lbl, input logic [RW-1:0] exp, input logic [RW-1:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=0x%0h got=0x%0h", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%0h", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check_bit(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%b got=%b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s : %b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic clk_edge(input int n = 1);
        repeat (n) @(posedge clk);
        #1ps;
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("left_shift_register.vcd");
        $dumpvars(0, left_shift_register_tb);

        // 1. Reset
        rst = 1'b1;
        clk_edge(2);
        check_vec("reset_clears_output", {RW{1'b0}}, parallel_out);
        check_bit("reset_serial_out_0",  1'b0, serial_out);
        rst = 1'b0;

        // 2. Parallel load
        parallel_in = 8'hA5;
        load_en = 1'b1;
        clk_edge(1);
        load_en = 1'b0;
        check_vec("parallel_load_A5", 8'hA5, parallel_out);
        check_bit("serial_out_after_load", 8'hA5[RW-1], serial_out);

        // 3. Shift enable — shift in 0s, expect left-shift each cycle
        shift_en  = 1'b1;
        serial_in = 1'b0;
        begin : SHIFT_ZERO_LOOP
            logic [RW-1:0] expected;
            expected = parallel_out;
            repeat (RW) begin
                expected = {expected[RW-2:0], 1'b0};
                clk_edge(1);
                check_vec("shift_zero", expected, parallel_out);
            end
        end : SHIFT_ZERO_LOOP

        // 4. Shift in 1s to fill the register
        serial_in = 1'b1;
        begin : SHIFT_ONE_LOOP
            logic [RW-1:0] expected;
            expected = parallel_out;
            repeat (RW) begin
                expected = {expected[RW-2:0], 1'b1};
                clk_edge(1);
                check_vec("shift_one", expected, parallel_out);
                check_bit("serial_out_msb", expected[RW-1], serial_out);
            end
        end : SHIFT_ONE_LOOP
        shift_en = 1'b0;

        // 5. Hold: no shift_en / load_en — output stable
        begin : HOLD_CHECK
            logic [RW-1:0] held_val;
            held_val = parallel_out;
            clk_edge(4);
            check_vec("hold_stable", held_val, parallel_out);
        end : HOLD_CHECK

        // 6. Load takes priority over shift
        parallel_in = 8'h3C;
        load_en     = 1'b1;
        shift_en    = 1'b1;
        serial_in   = 1'b0;
        clk_edge(1);
        load_en = 1'b0; shift_en = 1'b0;
        check_vec("load_over_shift", 8'h3C, parallel_out);

        // 7. Reset during operation
        shift_en = 1'b1; serial_in = 1'b1;
        clk_edge(2);
        rst = 1'b1;
        clk_edge(1);
        check_vec("mid_run_reset", {RW{1'b0}}, parallel_out);
        rst = 1'b0;

        $display("[TEST] left_shift_register_tb: %0d passed, %0d failed.",
                 pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

endmodule : left_shift_register_tb
`default_nettype wire
