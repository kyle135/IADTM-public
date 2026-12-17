// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_controller_port: every button pattern under SEL high, SEL low and CLR high, as a
// two-button pad and as a six-button pad (each scan, started by a CLR pulse, alternating
// the two banks); then a six-button pad switched back to two-button mode.
module tg16_controller_port_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [7:0]  buttons = '0;
    logic [3:0]  buttons6 = '0;
    logic        six = 1'b0, sel = 1'b1, clr = 1'b0;
    wire  [3:0]  data_n;
    int pass_count = 0, fail_count = 0;

    always #5 clk = ~clk;

    tg16_controller_port dut (.i_clk(clk), .i_rst_n(rst_n), .i_buttons(buttons),
        .i_buttons6(buttons6), .i_six(six), .i_sel(sel), .i_clr(clr), .o_data_n(data_n));

    task automatic expect4(input string what, input logic [3:0] want);
        #1;
        if (data_n === want) pass_count++;
        else begin
            fail_count++;
            $display("FAIL: %s, buttons %02h/%01h: %b, expected %b", what, buttons, buttons6, data_n, want);
        end
    endtask

    // A game's scan: SEL and CLR high (the pulse), CLR low, read SEL high, read SEL low
    task automatic scan(output logic [3:0] hi, output logic [3:0] lo);
        @(negedge clk) begin sel = 1'b1; clr = 1'b1; end
        expect4("CLR and SEL high", 4'b0000);
        @(negedge clk) clr = 1'b0;
        #1 hi = data_n;
        @(negedge clk) sel = 1'b0;
        #1 lo = data_n;
        @(negedge clk) sel = 1'b1;
    endtask

    logic [3:0] hi, lo;
    logic [3:0] hi2, lo2;

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // Two-button pad: no bank, whatever CLR does
        for (int i = 0; i < 256; i++) begin
            buttons = 8'(i); buttons6 = 4'(i * 7);
            scan(hi, lo);
            if (hi === ~buttons[3:0]) pass_count++; else begin
                fail_count++; $display("FAIL: two-button SEL high, buttons %02h: %b", buttons, hi); end
            if (lo === ~buttons[7:4]) pass_count++; else begin
                fail_count++; $display("FAIL: two-button SEL low, buttons %02h: %b", buttons, lo); end
            @(negedge clk) begin sel = 1'b0; clr = 1'b1; end      // CLR with SEL low
            expect4("CLR high, SEL low", 4'b0000);
            @(negedge clk) begin clr = 1'b0; sel = 1'b1; end
        end

        // Six-button pad: scans alternate; one of each pair reads 0000 with SEL high
        six = 1'b1;
        for (int i = 0; i < 256; i++) begin
            if ((i & 15) == 15) continue;           // All four directions: a real pad cannot
            buttons = 8'(i); buttons6 = 4'(i ^ (i >> 4));
            scan(hi, lo);
            scan(hi2, lo2);
            if (hi2 === 4'b0000) begin              // This pair started in the first bank
                {hi2, lo2, hi, lo} = {hi, lo, hi2, lo2};
            end
            if (hi === 4'b0000 && lo === ~buttons6 && hi2 === ~buttons[3:0] && lo2 === ~buttons[7:4])
                pass_count++;
            else begin
                fail_count++;
                $display("FAIL: six-button, buttons %02h/%01h: scans %b %b / %b %b", buttons, buttons6,
                         hi2, lo2, hi, lo);
            end
        end

        // Strict alternation over a few scans
        buttons = 8'h00; buttons6 = 4'h0;
        begin
            logic first_zero;
            scan(hi, lo);
            first_zero = (hi == 4'b0000);
            for (int i = 1; i < 8; i++) begin
                scan(hi, lo);
                if ((hi == 4'b0000) == (((i % 2) == 1) ^ first_zero)) pass_count++; else begin
                    fail_count++; $display("FAIL: six-button scan %0d did not alternate (SEL high %b)", i, hi); end
            end
        end

        // Back to two-button mode: always the first bank
        six = 1'b0; buttons = 8'h5A; buttons6 = 4'hF;
        for (int i = 0; i < 4; i++) begin
            scan(hi, lo);
            if (hi === ~buttons[3:0] && lo === ~buttons[7:4]) pass_count++; else begin
                fail_count++; $display("FAIL: back to two-button, scan %0d: %b %b", i, hi, lo); end
        end

        $display("tg16_controller_port_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_controller_port_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
