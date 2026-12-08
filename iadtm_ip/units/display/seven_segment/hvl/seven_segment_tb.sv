//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        seven_segment_tb.sv
//  Module:      seven_segment_tb
//  Description:
//      Directed bench for seven_segment. CLK_HZ = 800 and REFRESH_HZ = 50 give a
//      four-cycle digit slot, so a whole refresh is 16 clocks.
//
//      T1  Reset: digit 0 selected, all inputs low shows "0" with dp off.
//      T2  Slot timing: each digit is held for exactly DIV clocks, in order 0,1,2,3.
//      T3  Hex decode: every nibble 0-F on every digit, against a lit-segment table
//          written independently of the RTL's.
//      T4  Decimal points: each dp[i] lights only on digit i.
//      T5  Asynchronous reset mid-refresh returns to digit 0 at once.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module seven_segment_tb;

    localparam int CLK_HZ     = 800;
    localparam int REFRESH_HZ = 50;
    localparam int DIV        = CLK_HZ / (REFRESH_HZ * 4);   // 4 clocks per digit

    // Lit segments (1 = on), bit order gfedcba
    function automatic [6:0] lit (input [3:0] n);
        case (n)
            4'h0: lit = 7'b0111111;  4'h1: lit = 7'b0000110;
            4'h2: lit = 7'b1011011;  4'h3: lit = 7'b1001111;
            4'h4: lit = 7'b1100110;  4'h5: lit = 7'b1101101;
            4'h6: lit = 7'b1111101;  4'h7: lit = 7'b0000111;
            4'h8: lit = 7'b1111111;  4'h9: lit = 7'b1101111;
            4'hA: lit = 7'b1110111;  4'hB: lit = 7'b1111100;
            4'hC: lit = 7'b0111001;  4'hD: lit = 7'b1011110;
            4'hE: lit = 7'b1111001;  4'hF: lit = 7'b1110001;
        endcase
    endfunction

    logic        clk = 1'b0;
    logic        rst_n;
    logic [15:0] value;
    logic [ 3:0] dp;
    wire  [ 3:0] dig;
    wire  [ 7:0] seg;

    int pass_count = 0;
    int fail_count = 0;

    always #5 clk = ~clk;

    seven_segment #(.CLK_HZ(CLK_HZ), .REFRESH_HZ(REFRESH_HZ)) u_dut (
        .clk   (clk  ),
        .rst_n (rst_n),
        .value (value),
        .dp    (dp   ),
        .dig   (dig  ),
        .seg   (seg  )
    );

    task automatic check (input string what, input logic [11:0] got, input logic [11:0] exp);
        if (got === exp) pass_count++;
        else begin
            fail_count++;
            $display("[FAIL] %0t %s: got dig=%b seg=%b, expected dig=%b seg=%b",
                     $time, what, got[11:8], got[7:0], exp[11:8], exp[7:0]);
        end
    endtask

    // Expected pads while digit d is active
    function automatic [11:0] pads (input int d, input logic [15:0] v, input logic [3:0] p);
        logic [3:0] n;
        n    = v[4*d +: 4];
        pads = { ~(4'b0001 << d), ~p[d], ~lit(n) };
    endfunction

    // Sample on the falling edge, between register updates
    task automatic sample_slot (input string what, input int d);
        for (int c = 0; c < DIV; c++) begin
            @(negedge clk);
            check($sformatf("%s digit %0d cycle %0d", what, d, c),
                  {dig, seg}, pads(d, value, dp));
        end
    endtask

    task automatic do_reset ();
        rst_n = 1'b0;
        @(negedge clk);
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    initial begin
        rst_n = 1'b0;
        value = 16'h0000;
        dp    = 4'b0000;

        // T1: outputs during reset
        #1;
        check("T1 in reset", {dig, seg}, {4'b1110, 1'b1, ~lit(4'h0)});
        @(negedge clk);
        check("T1 in reset", {dig, seg}, {4'b1110, 1'b1, ~lit(4'h0)});

        // T2: release reset on a falling edge; four whole refreshes
        value = 16'h4321;
        rst_n = 1'b1;
        // The first rising edge after release is cycle 1 of digit 0; cycle 0
        // was sampled in reset above.
        for (int c = 1; c < DIV; c++) begin
            @(negedge clk);
            check($sformatf("T2 digit 0 cycle %0d", c), {dig, seg}, pads(0, value, dp));
        end
        for (int d = 1; d < 4; d++) sample_slot("T2", d);
        for (int r = 0; r < 3; r++)
            for (int d = 0; d < 4; d++) sample_slot("T2", d);

        // T3: every nibble on every digit
        for (int n = 0; n < 16; n++) begin
            value = {4{n[3:0]}};
            do_reset();
            for (int c = 1; c < DIV; c++) @(negedge clk);
            for (int d = 1; d < 4; d++) sample_slot($sformatf("T3 nibble %h", n[3:0]), d);
            sample_slot($sformatf("T3 nibble %h", n[3:0]), 0);
        end

        // T4: decimal points, one at a time and all together
        value = 16'hA5C3;
        for (int i = 0; i < 5; i++) begin
            dp = (i < 4) ? (4'b0001 << i) : 4'b1111;
            do_reset();
            for (int c = 1; c < DIV; c++) @(negedge clk);
            for (int d = 1; d < 4; d++) sample_slot($sformatf("T4 dp=%b", dp), d);
            sample_slot($sformatf("T4 dp=%b", dp), 0);
        end
        dp = 4'b0000;

        // T5: asynchronous reset while digit 2 is active
        do_reset();
        for (int c = 1; c < DIV; c++) @(negedge clk);
        sample_slot("T5 pre", 1);
        @(negedge clk);
        @(negedge clk);
        #2 rst_n = 1'b0;
        #1;
        check("T5 async reset", {dig, seg}, pads(0, value, dp));
        @(negedge clk);
        check("T5 held in reset", {dig, seg}, pads(0, value, dp));
        rst_n = 1'b1;

        $display("seven_segment_tb: %0d checks, %0d failures", pass_count + fail_count, fail_count);
        if (fail_count == 0) $display("PASS");
        else                 $fatal(1, "SIMULATION FAIL");
        $finish;
    end

endmodule
`default_nettype wire
