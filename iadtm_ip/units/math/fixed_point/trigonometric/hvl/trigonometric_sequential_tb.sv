//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        trigonometric_sequential_tb.sv
// Module:      trigonometric_sequential_tb
// Description: Checks trigonometric_sequential against trigonometric, bit for bit, at two
//              formats: angles across [-pi, pi], every angle near the poles, and random
//              angles over the whole input range. trigonometric_tb checks trigonometric
//              against $sin, $cos and $tan. Also checked: the latency, a start while busy
//              is ignored, the outputs hold, and a reset in mid-calculation.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module trigonometric_sequential_check
#(  parameter integer D = 32,
    parameter integer F = 14
)(  input  wire i_clk,
    output reg  o_done,
    output int  o_checks,
    output int  o_errors
);
    localparam integer LATENCY = D + F + 35;    // i_start sampled to o_valid high
    localparam longint PI      = 64'sd3373259426 >>> (30-F);

    reg                 r_rst_n = 1'b0, r_start = 1'b0;
    reg  [D-1:0]        r_angle = '0;
    wire                w_busy, w_valid;
    reg  [D-1:0]        r_reference = '0;
    wire [5:0][D-1:0]   w_got, w_expected;      // sin, cos, tan, csc, sec, cot
    wire [3:0]          w_got_pole, w_expected_pole;

    trigonometric_sequential #( .D ( D ), .F ( F ) ) u_dut
    (   .i_clk ( i_clk ), .i_rst_n ( r_rst_n ), .i_start ( r_start ),
        .o_busy ( w_busy ), .o_valid ( w_valid ), .i_angle ( r_angle ),
        .o_sine ( w_got[0] ), .o_cosine ( w_got[1] ),
        .o_tangent   ( w_got[2] ), .o_tangent_undefined   ( w_got_pole[0] ),
        .o_cosecant  ( w_got[3] ), .o_cosecant_undefined  ( w_got_pole[1] ),
        .o_secant    ( w_got[4] ), .o_secant_undefined    ( w_got_pole[2] ),
        .o_cotangent ( w_got[5] ), .o_cotangent_undefined ( w_got_pole[3] ));

    trigonometric #( .D ( D ), .F ( F ) ) u_reference
    (   .angle ( r_reference ), .sine ( w_expected[0] ), .cosine ( w_expected[1] ),
        .tangent   ( w_expected[2] ), .tangent_undefined   ( w_expected_pole[0] ),
        .cosecant  ( w_expected[3] ), .cosecant_undefined  ( w_expected_pole[1] ),
        .secant    ( w_expected[4] ), .secant_undefined    ( w_expected_pole[2] ),
        .cotangent ( w_expected[5] ), .cotangent_undefined ( w_expected_pole[3] ));

    task automatic fail(input string what);
        o_errors++;
        if (o_errors < 6)
            $display("[D=%0d F=%0d] %s, angle %h: got %h/%b expected %h/%b", D, F, what, r_reference,
                     w_got, w_got_pole, w_expected, w_expected_pole);
    endtask

    // One calculation. The angle changes right after the start, and a second start comes at a
    // random clock while busy: neither may change the result.
    task automatic run(input logic [D-1:0] angle);
        int clocks, disturb;
        disturb = $urandom_range(LATENCY-4, 2);
        r_start <= 1'b1; r_angle <= angle; r_reference <= angle;
        @(posedge i_clk);
        r_start <= 1'b0; r_angle <= ~angle;
        clocks = 0;
        do begin
            @(posedge i_clk); #1;
            clocks++;
            if (clocks <= disturb + 1) r_start <= (clocks == disturb);
            if (w_busy == w_valid) fail("busy and valid do not take turns");
        end while (!w_valid && clocks < 2*LATENCY);
        o_checks++;
        if (clocks != LATENCY) fail($sformatf("%0d clocks", clocks));
        if (w_got !== w_expected || w_got_pole !== w_expected_pole) fail("wrong result");
    endtask

    initial begin
        o_done = 1'b0; o_checks = 0; o_errors = 0;
        repeat (3) @(posedge i_clk);
        r_rst_n <= 1'b1;
        @(posedge i_clk);
        for (longint k = -64; k <= 64; k++) run(D'(PI * k / 64));
        for (int p = -2; p <= 2; p++)
            for (int k = -40; k <= 40; k++) run(D'(PI * p / 2 + k));
        for (int k = 0; k < 1000; k++) run(D'(longint'({$urandom, $urandom} % (2*PI + 1)) - PI));
        for (int k = 0; k < 500; k++) run(D'({$urandom, $urandom}));

        // The outputs hold while idle
        repeat (5) begin
            @(posedge i_clk); #1;
            if (w_busy || w_valid || w_got !== w_expected || w_got_pole !== w_expected_pole)
                fail("idle outputs changed");
        end

        // A reset stops a calculation; the next one is right
        r_start <= 1'b1; r_angle <= '0;
        @(posedge i_clk);
        r_start <= 1'b0;
        repeat (LATENCY/2) @(posedge i_clk);
        r_rst_n <= 1'b0;
        @(posedge i_clk);
        r_rst_n <= 1'b1;
        repeat (LATENCY) begin
            @(posedge i_clk); #1;
            if (w_busy || w_valid) fail("not stopped by reset");
        end
        run(D'(PI / 5));
        o_done = 1'b1;
    end
endmodule : trigonometric_sequential_check

module trigonometric_sequential_tb;
    reg         r_clk = 1'b0;
    wire [1:0]  w_done;
    int         checks [2], errors [2];

    always #5 r_clk = ~r_clk;

    trigonometric_sequential_check #( .D ( 32 ), .F ( 14 ) ) u_q14
    (   .i_clk ( r_clk ), .o_done ( w_done[0] ), .o_checks ( checks[0] ), .o_errors ( errors[0] ));
    trigonometric_sequential_check #( .D ( 24 ), .F ( 12 ) ) u_q12
    (   .i_clk ( r_clk ), .o_done ( w_done[1] ), .o_checks ( checks[1] ), .o_errors ( errors[1] ));

    initial begin
        wait (&w_done);
        $display("[trigonometric_sequential_tb] D = 32, F = 14: %0d angles, %0d errors", checks[0], errors[0]);
        $display("[trigonometric_sequential_tb] D = 24, F = 12: %0d angles, %0d errors", checks[1], errors[1]);
        if (errors[0] + errors[1] == 0) $display("[trigonometric_sequential_tb] SIMULATION PASS");
        else                            $fatal(1, "[trigonometric_sequential_tb] SIMULATION FAIL");
        $finish;
    end
endmodule : trigonometric_sequential_tb

`default_nettype wire
