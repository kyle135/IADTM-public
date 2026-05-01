//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        toggle_dff_tb.sv
// Module:      toggle_dff_tb
// Description: Directed testbench for behavioural_toggle_flip_flop.
//
// Test plan:
//   1. Reset assertion  : output must be 0 while reset=1
//   2. Toggle disabled  : output must hold for 4 cycles when toggle=0
//   3. Toggle enabled   : output must flip every clock when toggle=1 (×8)
//   4. Mixed            : interleave toggle=1 and toggle=0; verify hold/flip
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module toggle_dff_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam real CLK_PERIOD = 10.0;  // 100 MHz

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    reg  clock  = 1'b0;
    reg  reset  = 1'b1;
    reg  toggle = 1'b0;
    wire dataOut;

    //-----------------------------------------------------------------------------------
    // Clock generation
    //-----------------------------------------------------------------------------------
    always #(CLK_PERIOD/2) clock = ~clock;

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    behavioural_toggle_flip_flop u_dut (
        .clock  (clock  ),
        .reset  (reset  ),
        .toggle (toggle ),
        .dataOut(dataOut)
    );

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task automatic clk_edge(input int n = 1);
        repeat (n) @(posedge clock);
        #1ps;  // small settle delay
    endtask

    task automatic check(input string label, input logic expected, input logic actual);
        if (expected !== actual) begin
            $display("[FAIL] %s : expected=%b got=%b at time=%0t", label, expected, actual, $time);
            $finish(1);
        end else begin
            $display("[PASS] %s : dataOut=%b", label, actual);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("toggle_dff.vcd");
        $dumpvars(0, toggle_dff_tb);

        //--- 1. Reset assertion ---
        reset  = 1'b1;
        toggle = 1'b0;
        clk_edge(3);
        check("reset_asserted", 1'b0, dataOut);

        //--- 2. Release reset, toggle=0: output must hold ---
        reset = 1'b0;
        clk_edge(1);
        check("hold_after_reset_rel", 1'b0, dataOut);
        clk_edge(3);
        check("hold_4cyc",           1'b0, dataOut);

        //--- 3. Toggle for 8 cycles; must flip every edge ---
        toggle = 1'b1;
        begin : TOGGLE_LOOP
            logic expected_val;
            expected_val = dataOut;
            repeat (8) begin
                expected_val = ~expected_val;
                clk_edge(1);
                check("toggle_flip", expected_val, dataOut);
            end
        end : TOGGLE_LOOP

        //--- 4. Mixed: toggle=0 for 2, toggle=1 for 2, check ---
        toggle = 1'b0;
        begin : MIXED
            logic hold_val;
            hold_val = dataOut;
            clk_edge(2);
            check("mixed_hold_1", hold_val, dataOut);
            check("mixed_hold_2", hold_val, dataOut);
            toggle = 1'b1;
            clk_edge(1);
            check("mixed_flip_1", ~hold_val, dataOut);
            clk_edge(1);
            check("mixed_flip_2",  hold_val, dataOut);
        end : MIXED

        //--- 5. Re-assert reset mid-run ---
        toggle = 1'b1;
        clk_edge(2);
        reset  = 1'b1;
        clk_edge(2);
        check("reset_mid_run", 1'b0, dataOut);

        $display("[TEST] All toggle_dff tests passed.");
        $finish(0);
    end

endmodule : toggle_dff_tb
`default_nettype wire
