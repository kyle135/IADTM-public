//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_zedboard_tb.sv
//  Module:      greek_zedboard_tb
//  Description:
//      The board's top for two pictures: the VGA pins against the console's own output (greek_tb
//      checks that), a line's length at the pins, colour on them, and the LEDs.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module greek_zedboard_tb;
    logic       clk = 1'b0, btn = 1'b0;
    wire  [7:0] led;
    wire  [3:0] r, g, b;
    wire        hs, vs;
    int         checks, failed, clocks, lit, falls, lines;
    logic       hs_q = 1'b1, vs_q = 1'b1;
    logic [13:0] want;
    always #5 clk = !clk;
    greek_zedboard_top u_dut ( .i_clk_100 ( clk ), .i_btn_c ( btn ), .o_led ( led ), .o_vga_r ( r ),
                               .o_vga_g ( g ), .o_vga_b ( b ), .o_vga_hs ( hs ), .o_vga_vs ( vs ));
    function automatic void check(input bit ok, input string what);
        checks++;
        if (!ok) begin failed++; if (failed < 20) $display("[FAIL] %s at %0t", what, $time); end
    endfunction
    always @(posedge clk) if (led[7]) begin
        want <= {u_dut.w_hs_n, u_dut.w_vs_n, u_dut.w_rgb[23:20], u_dut.w_rgb[15:12], u_dut.w_rgb[7:4]};
        if (clocks > 2) check({hs, vs, r, g, b} === want, "VGA pins");
        clocks++; lines++;
        if (|{r, g, b}) lit++;
        if (hs_q && !hs) begin if (clocks > 5000) check(lines == 3200, "clocks a line"); lines = 0; end
        if (vs_q && !vs) falls++;
        hs_q <= hs; vs_q <= vs;
    end
    initial begin
        wait (falls == 3);
        check(led === 8'b1000_1000, "LEDs");
        check(lit > 2 * 4 * 640 * 470, "a picture on the pins");
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end
    initial begin #80ms; $display("SIMULATION FAIL: no third picture"); $finish; end
endmodule : greek_zedboard_tb
