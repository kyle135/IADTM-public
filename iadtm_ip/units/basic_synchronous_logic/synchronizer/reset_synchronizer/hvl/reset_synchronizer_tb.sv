// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        reset_synchronizer_tb.sv
// Description: Directed, self-checking testbench for `reset_synchronizer`.
//              Checks asynchronous assertion (with the clock running and with it
//              stopped), release after exactly STAGES rising edges, and a reset
//              pulse shorter than one clock period.

`timescale 1ns/1ps
`default_nettype none

module reset_synchronizer_tb;

    localparam int STAGES = 3;

    logic clk;
    logic clk_en     = 1'b1;
    logic async_rst_n = 1'b0;
    wire  rst_n;
    int   fail_count = 0;

    reset_synchronizer #(.STAGES(STAGES)) u_dut (
        .i_clk         (clk),
        .i_async_rst_n (async_rst_n),
        .o_rst_n       (rst_n)
    );

    always #5ns if (clk_en) clk = ~clk;

    task automatic check(input logic cond, input string label);
        if (!cond) begin
            $display("FAIL %s (t=%0t rst_n=%b)", label, $time, rst_n);
            fail_count++;
        end else
            $display("PASS %s", label);
    endtask

    // Release async_rst_n just after a falling edge and count rising edges to release
    task automatic release_and_count(input string label);
        int edges;
        @(negedge clk);
        async_rst_n = 1'b1;
        edges = 0;
        while (rst_n !== 1'b1) begin
            @(posedge clk);
            #1ns;
            edges++;
            if (edges > STAGES + 2) break;
        end
        check(edges == STAGES, $sformatf("%s: release after %0d edges (exp %0d)",
                                         label, edges, STAGES));
    endtask

    initial clk = 1'b0;

    initial begin : TEST_SEQUENCE
        // Initial reset: output low while asserted
        repeat (3) @(posedge clk);
        #1ns;
        check(rst_n === 1'b0, "held low while asserted");
        release_and_count("power-up");

        // Asynchronous assertion mid-cycle, clock running
        repeat (4) @(posedge clk);
        #2ns;
        async_rst_n = 1'b0;
        #0.1ns;
        check(rst_n === 1'b0, "asserts without a clock edge");
        repeat (2) @(posedge clk);
        release_and_count("after mid-cycle assert");

        // Assertion with the clock stopped
        repeat (2) @(posedge clk);
        clk_en = 1'b0;
        #20ns;
        async_rst_n = 1'b0;
        #1ns;
        check(rst_n === 1'b0, "asserts with the clock stopped");
        #20ns;
        clk_en = 1'b1;
        release_and_count("after stopped-clock assert");

        // A 2 ns pulse between edges still resets the chain
        repeat (4) @(posedge clk);
        #2ns;
        async_rst_n = 1'b0;
        #2ns;
        async_rst_n = 1'b1;
        #0.1ns;
        check(rst_n === 1'b0, "short pulse asserts");
        begin
            automatic int edges = 0;
            while (rst_n !== 1'b1 && edges <= STAGES + 2) begin
                @(posedge clk);
                #1ns;
                edges++;
            end
            check(edges == STAGES, $sformatf("short pulse: release after %0d edges", edges));
        end

        // Stays released
        repeat (10) @(posedge clk);
        check(rst_n === 1'b1, "stays released");

        if (fail_count == 0) $display("[RESET_SYNC_TB] ALL TESTS PASSED");
        else                 $display("[RESET_SYNC_TB] %0d TEST(S) FAILED", fail_count);
        $finish;
    end : TEST_SEQUENCE

    initial begin
        #10us;
        $display("[RESET_SYNC_TB] TIMEOUT");
        $finish;
    end

endmodule : reset_synchronizer_tb

`default_nettype wire
