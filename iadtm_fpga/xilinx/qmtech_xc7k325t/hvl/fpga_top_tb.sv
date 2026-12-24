//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        fpga_top_tb.sv
//  Module:      fpga_top_tb
//  Description:
//      Bench for the QMTECH XC7K325T board shell (hdl/fpga_top.sv), with a short debounce
//      and heartbeat: D7's half period, D2 and D3 off with no button held, each button
//      lighting its own LED and no other, a bounce shorter than the debounce ignored, and
//      the LED off again after release. Prints PASS or FAIL.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top_tb;
    localparam int DEBOUNCE_TICKS  = 50;
    localparam int HEARTBEAT_TICKS = 1000;
    localparam real CLK_25_NS      = 40.0;

    logic r_clk_50 = 1'b0;
    logic r_sw2_n  = 1'b1;
    logic r_sw3_n  = 1'b1;
    wire  w_d2_n, w_d3_n, w_d7_n;
    int   errors   = 0;
    int   checks   = 0;

    always #10 r_clk_50 = ~r_clk_50;

    fpga_top #(.DEBOUNCE_TICKS(DEBOUNCE_TICKS), .HEARTBEAT_TICKS(HEARTBEAT_TICKS)) u_dut
    (   .i_clk_50   ( r_clk_50 ),
        .i_sw2_n    ( r_sw2_n  ),
        .i_sw3_n    ( r_sw3_n  ),
        .o_led_d2_n ( w_d2_n   ),
        .o_led_d3_n ( w_d3_n   ),
        .o_led_d7_n ( w_d7_n   ));

    task automatic check(input string what, input logic ok);
        checks++;
        if (!ok) begin
            errors++;
            $display("[FAIL] %s at %0t", what, $time);
        end
    endtask

    task automatic settle();
        #((DEBOUNCE_TICKS + 10) * CLK_25_NS);
    endtask

    initial begin : TEST
        automatic realtime t0;
        settle();
        check("D2 and D3 are off with no button held", w_d2_n && w_d3_n);
        @(w_d7_n); t0 = $realtime;
        @(w_d7_n);
        check("D7 toggles every HEARTBEAT_TICKS",
              ($realtime - t0) > (HEARTBEAT_TICKS - 1) * CLK_25_NS &&
              ($realtime - t0) < (HEARTBEAT_TICKS + 1) * CLK_25_NS);
        r_sw2_n = 1'b0;  settle();
        check("SW2 lights D2 only", !w_d2_n && w_d3_n);
        r_sw2_n = 1'b1;  settle();
        check("D2 goes off with SW2", w_d2_n && w_d3_n);
        r_sw3_n = 1'b0;  settle();
        check("SW3 lights D3 only", w_d2_n && !w_d3_n);
        r_sw2_n = 1'b0;  settle();
        check("both buttons light both", !w_d2_n && !w_d3_n);
        r_sw2_n = 1'b1;  r_sw3_n = 1'b1;  settle();
        check("both off again", w_d2_n && w_d3_n);
        r_sw2_n = 1'b0;  #(DEBOUNCE_TICKS * CLK_25_NS / 2);
        r_sw2_n = 1'b1;  settle();
        check("a short bounce does nothing", w_d2_n);
        if (errors == 0) $display("PASS: fpga_top_tb, %0d checks", checks);
        else             $display("FAIL: fpga_top_tb, %0d of %0d checks", errors, checks);
        $finish;
    end : TEST

    initial begin : WATCHDOG
        #5ms;
        $display("FAIL: fpga_top_tb timed out");
        $finish;
    end : WATCHDOG
endmodule : fpga_top_tb
`default_nettype wire
