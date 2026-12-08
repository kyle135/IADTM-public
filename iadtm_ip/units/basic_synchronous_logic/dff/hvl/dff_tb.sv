//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        dff_tb.sv
// Module:      dff_tb
// Description: Directed testbench for behavioral_dff across all four reset
//              configurations, plus the no-reset configuration.
//
// Test plan:
//   Config A : active-low  synchronous  reset  — verify reset clamps to 0, data passes
//   Config B : active-high synchronous  reset  — verify reset clamps to 0, data passes
//   Config C : active-low  asynchronous reset  — verify async clear, data passes
//   Config D : active-high asynchronous reset  — verify async clear, data passes
//   Config E : no reset                        — verify data propagation only
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module dff_tb;

    localparam real CLK_PERIOD = 10.0;

    //-----------------------------------------------------------------------------------
    // Shared clock
    //-----------------------------------------------------------------------------------
    reg clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Per-config DUT signals
    //-----------------------------------------------------------------------------------
    reg  rst_a = 1'b1, d_a; wire q_a, q_b_a;
    reg  rst_b = 1'b0, d_b; wire q_b, q_b_b;
    reg  rst_c = 1'b1, d_c; wire q_c, q_b_c;
    reg  rst_d = 1'b0, d_d; wire q_d, q_b_d;
    reg            d_e;     wire q_e, q_b_e;

    //-----------------------------------------------------------------------------------
    // DUT instances
    //-----------------------------------------------------------------------------------
    // A: active-low synchronous reset
    behavioral_dff #(.ENABLE_RESET(1'b1), .SYNCHRONOUS_RESET(1'b1),
                     .ACTIVE_LOW_RESET(1'b1), .RESET_VALUE(1'b0))
    u_dff_a (.clk(clk), .rst(rst_a), .d(d_a), .q(q_a), .q_b(q_b_a));

    // B: active-high synchronous reset
    behavioral_dff #(.ENABLE_RESET(1'b1), .SYNCHRONOUS_RESET(1'b1),
                     .ACTIVE_LOW_RESET(1'b0), .RESET_VALUE(1'b0))
    u_dff_b (.clk(clk), .rst(rst_b), .d(d_b), .q(q_b), .q_b(q_b_b));

    // C: active-low asynchronous reset
    behavioral_dff #(.ENABLE_RESET(1'b1), .SYNCHRONOUS_RESET(1'b0),
                     .ACTIVE_LOW_RESET(1'b1), .RESET_VALUE(1'b0))
    u_dff_c (.clk(clk), .rst(rst_c), .d(d_c), .q(q_c), .q_b(q_b_c));

    // D: active-high asynchronous reset
    behavioral_dff #(.ENABLE_RESET(1'b1), .SYNCHRONOUS_RESET(1'b0),
                     .ACTIVE_LOW_RESET(1'b0), .RESET_VALUE(1'b0))
    u_dff_d (.clk(clk), .rst(rst_d), .d(d_d), .q(q_d), .q_b(q_b_d));

    // E: no reset
    behavioral_dff #(.ENABLE_RESET(1'b0))
    u_dff_e (.clk(clk), .rst(1'b0), .d(d_e), .q(q_e), .q_b(q_b_e));

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%b got=%b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s", lbl);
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
        $dumpfile("dff.vcd");
        $dumpvars(0, dff_tb);

        d_a = 1'b0; d_b = 1'b0; d_c = 1'b0; d_d = 1'b0; d_e = 1'b0;

        // ---- Config A: active-low synchronous reset ----
        // Reset active (rst=0): output must stay 0 even when d=1
        rst_a = 1'b0; d_a = 1'b1;
        clk_edge(2);
        check("A_sync_reset_holds_0", 1'b0, q_a);
        check("A_sync_reset_q_b_is_1", 1'b1, q_b_a);
        // Release reset, d=1 → q should capture 1
        rst_a = 1'b1;
        clk_edge(1);
        check("A_data_capture_1", 1'b1, q_a);
        check("A_data_q_b_0",     1'b0, q_b_a);
        // d=0 → q should capture 0
        d_a = 1'b0;
        clk_edge(1);
        check("A_data_capture_0", 1'b0, q_a);

        // ---- Config B: active-high synchronous reset ----
        // rst=1: reset active
        rst_b = 1'b1; d_b = 1'b1;
        clk_edge(2);
        check("B_sync_reset_holds_0", 1'b0, q_b);
        // Release reset
        rst_b = 1'b0;
        clk_edge(1);
        check("B_data_capture_1", 1'b1, q_b);

        // ---- Config C: active-low asynchronous reset ----
        rst_c = 1'b1; d_c = 1'b1;
        clk_edge(2);
        check("C_normal_capture_1", 1'b1, q_c);
        // Assert reset between clock edges (async)
        #(CLK_PERIOD/4);
        rst_c = 1'b0;
        #1ps;  // let async reset propagate
        check("C_async_reset_immediate", 1'b0, q_c);
        // Restore
        rst_c = 1'b1;
        clk_edge(1);
        check("C_after_release", 1'b1, q_c);

        // ---- Config D: active-high asynchronous reset ----
        rst_d = 1'b0; d_d = 1'b1;
        clk_edge(2);
        check("D_normal_capture_1", 1'b1, q_d);
        #(CLK_PERIOD/4);
        rst_d = 1'b1;
        #1ps;
        check("D_async_reset_immediate", 1'b0, q_d);
        rst_d = 1'b0;

        // ---- Config E: no reset — data only ----
        d_e = 1'b1;
        clk_edge(1);
        check("E_capture_1", 1'b1, q_e);
        check("E_q_b_0",     1'b0, q_b_e);
        d_e = 1'b0;
        clk_edge(1);
        check("E_capture_0", 1'b0, q_e);
        check("E_q_b_1",     1'b1, q_b_e);

        // Summary
        $display("[TEST] dff_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

endmodule : dff_tb
`default_nettype wire
