//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        debounce_tb.sv
// Module:      debounce_tb
// Description: Self-checking bench for debounce (VER-042). Two instances, DEBOUNCE_TICKS
//              = 8 with RST_VALUE 0 and 1. Checks:
//                T1 reset value on o_clean;
//                T2 glitches shorter than DEBOUNCE_TICKS never change the output;
//                T3 a level held long enough changes it, between DEBOUNCE_TICKS + 2 and
//                   DEBOUNCE_TICKS + 3 clocks after the input edge (two synchronizer
//                   flops, then DEBOUNCE_TICKS stable samples);
//                T4 the release back is filtered the same way;
//                T5 1000 random bounce bursts: the output only ever takes a value the
//                   input has held for at least DEBOUNCE_TICKS clocks.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module debounce_tb;

    localparam int TICKS = 8;

    logic clk = 1'b0;
    logic rst_n;
    logic raw0, raw1;
    wire  clean0, clean1;
    int   errors = 0;
    int   checks = 0;

    always #5 clk = ~clk;

    debounce #(.DEBOUNCE_TICKS(TICKS), .RST_VALUE(1'b0)) u_db0 (
        .i_clk(clk), .i_rst_n(rst_n), .i_raw(raw0), .o_clean(clean0));
    debounce #(.DEBOUNCE_TICKS(TICKS), .RST_VALUE(1'b1)) u_db1 (
        .i_clk(clk), .i_rst_n(rst_n), .i_raw(raw1), .o_clean(clean1));

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // Input history for the T5 property: how many clocks raw0 has held its value.
    int run_len = 0;
    logic raw0_q = 1'b0;
    logic clean0_q = 1'b0;
    int max_run_of_new = 0;
    always @(posedge clk) if (rst_n) begin
        if (raw0 == raw0_q) run_len <= run_len + 1; else run_len <= 1;
        raw0_q   <= raw0;
        clean0_q <= clean0;
    end

    // Clocks from an input change until the output follows it (or -1 if it never does
    // within max clocks).
    task automatic step_latency(input logic v, input int max, output int lat);
        lat = -1;
        @(negedge clk); raw0 = v;
        for (int i = 1; i <= max; i++) begin
            @(posedge clk); #1;
            if (clean0 == v) begin lat = i; break; end
        end
    endtask

    int lat;
    bit stim_done;
    initial begin
        rst_n = 1'b0; raw0 = 1'b0; raw1 = 1'b1;
        repeat (3) @(negedge clk);
        // T1
        check("T1 reset: RST_VALUE 0 instance reads 0", clean0 === 1'b0);
        check("T1 reset: RST_VALUE 1 instance reads 1", clean1 === 1'b1);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        // T2: glitches of 1 .. TICKS-1 clocks
        for (int w = 1; w < TICKS; w++) begin
            raw0 = 1'b1; raw1 = 1'b0;
            repeat (w) @(negedge clk);
            raw0 = 1'b0; raw1 = 1'b1;
            repeat (TICKS + 4) @(negedge clk);
            check($sformatf("T2 %0d-clock glitch filtered (RST 0)", w), clean0 === 1'b0);
            check($sformatf("T2 %0d-clock glitch filtered (RST 1)", w), clean1 === 1'b1);
        end

        // T3 / T4: step response latency
        step_latency(1'b1, 3 * TICKS, lat);
        check($sformatf("T3 rise follows in %0d clocks (expect %0d..%0d)", lat, TICKS + 2, TICKS + 3),
              lat >= TICKS + 2 && lat <= TICKS + 3);
        repeat (TICKS) @(negedge clk);
        step_latency(1'b0, 3 * TICKS, lat);
        check($sformatf("T4 fall follows in %0d clocks (expect %0d..%0d)", lat, TICKS + 2, TICKS + 3),
              lat >= TICKS + 2 && lat <= TICKS + 3);
        repeat (TICKS) @(negedge clk);

        // T5: random bounce bursts. Whenever the output changes, the synchronized input
        // (two clocks behind raw0) must have held the new value for TICKS clocks.
        begin
            int bad;
            logic [63:0] hist;      // raw0 sampled at each posedge, newest in bit 0
            bad = 0; hist = '0; stim_done = 1'b0;
            fork
                begin : HIST
                    while (!stim_done) begin
                        @(posedge clk);
                        hist = {hist[62:0], raw0};
                        #1;
                        if (clean0 !== clean0_q) begin
                            // samples that fed the decision: hist[2 .. TICKS+1]
                            for (int k = 2; k <= TICKS + 1; k++)
                                if (hist[k] !== clean0) bad++;
                        end
                    end
                end
                begin : STIM
                    for (int n = 0; n < 1000; n++) begin
                        @(negedge clk);
                        raw0 = $urandom_range(0, 1);
                        repeat ($urandom_range(0, (n % 5 == 0) ? 3 * TICKS : TICKS / 2)) @(negedge clk);
                    end
                    stim_done = 1'b1;
                end
            join
            check($sformatf("T5 output changes only after %0d stable samples (%0d violations)", TICKS, bad), bad == 0);
        end

        $display("debounce_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[debounce_tb] SIMULATION PASS");
        else begin
            $display("[debounce_tb] SIMULATION FAIL");
            $fatal(1, "debounce_tb: %0d checks failed", errors);
        end
        $finish;
    end

    initial begin #10ms; $fatal(1, "debounce_tb: timeout"); end

endmodule : debounce_tb
`default_nettype wire
