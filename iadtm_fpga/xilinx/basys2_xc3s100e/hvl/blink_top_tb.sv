//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        blink_top_tb.sv
// Module:      blink_top_tb
// Description: Smoke bench for the Basys 2 blink target (blink_top). LD7..LD0 are the top
//              eight bits of a 26-bit counter, so they count up once every 2^18 clocks.
//               B1 LEDs count up by one every 262,144 clocks;
//               B2 BTN3 clears the counter at once (asynchronous) and holds it;
//               B3 counting resumes from zero after BTN3 is released.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module blink_top_tb;
    localparam int STEP = 1 << 18;

    logic       clk = 0;
    logic [3:0] btn = 4'b0000;
    wire  [7:0] led;
    always #10 clk = ~clk;

    blink_top dut (.i_clk(clk), .btn(btn), .led(led));

    int errors = 0;
    task automatic check(input string name, input bit cond);
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    initial begin
        logic [7:0] q [$];
        // Start from a cleared counter
        btn[3] = 1; #5;
        check($sformatf("B2 BTN3 clears the LEDs at once (%h)", led), led === 8'h00);
        repeat (10) @(negedge clk);
        check("B2 BTN3 holds the counter", led === 8'h00 && dut.r_count == 0);
        btn[3] = 0;

        // B1: sample mid-step
        repeat (STEP / 2) @(negedge clk);
        repeat (6) begin q.push_back(led); repeat (STEP) @(negedge clk); end
        begin
            int bad = 0;
            foreach (q[i]) if (q[i] !== 8'(i)) bad++;
            check($sformatf("B1 LEDs count 0,1,2,... once per 2^18 clocks (%p)", q), bad == 0);
        end

        // B2/B3 again mid-count
        @(negedge clk); #3 btn[3] = 1; #2;
        check($sformatf("B2 BTN3 mid-count clears the LEDs before the next clock (%h)", led), led === 8'h00);
        repeat (100) @(negedge clk);
        btn[3] = 0;
        repeat (STEP + STEP / 2) @(negedge clk);
        check($sformatf("B3 counting resumes from zero (%h)", led), led === 8'h01);

        if (errors == 0) $display("[blink_top_tb] SIMULATION PASS");
        else begin
            $display("[blink_top_tb] SIMULATION FAIL");
            $fatal(1, "blink_top_tb: %0d checks failed", errors);
        end
        $finish;
    end
endmodule : blink_top_tb

`default_nettype wire
