// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Master-clock cycle generator: bus cycle length per address region, ROM speed select,
// internal cycles, and the 1364-master-clock line (two 6-clock dots).
module snes_clkdiv_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [23:0] adr = 24'h000000;
    logic internal = 1'b0;
    logic fastrom = 1'b0;
    wire rdy, dot_tick;
    wire [8:0] dot;

    always #5 clk = ~clk;

    snes_clkdiv dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(adr), .i_internal(internal),
        .i_fastrom(fastrom), .i_hold(1'b0), .i_wait(1'b0), .o_rdy(rdy), .o_dot_tick(dot_tick), .o_dot(dot)
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d expected %0d", name, got, expected);
        end
    endtask

    task automatic measure(input string name, input logic [23:0] a, input bit fast,
                           input bit internal_cycle, input int expected);
        int n;
        adr = a; fastrom = fast; internal = internal_cycle;
        @(negedge clk);
        while (!rdy) @(negedge clk);
        @(negedge clk);
        n = 1;
        while (!rdy) begin n++; @(negedge clk); end
        check(name, n, expected);
    endtask

    int line_clocks;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        measure("wram 0000",       24'h000000, 0, 0, 8);
        measure("wram 1FFF",       24'h001FFF, 0, 0, 8);
        measure("ppu 2100",        24'h002100, 0, 0, 6);
        measure("ppu 3FFF",        24'h003FFF, 0, 0, 6);
        measure("joy 4016",        24'h004016, 0, 0, 12);
        measure("joy 41FF",        24'h0041FF, 0, 0, 12);
        measure("cpu io 4200",     24'h004200, 0, 0, 6);
        measure("dma 43xx",        24'h004300, 0, 0, 6);
        measure("exp 6000",        24'h006000, 0, 0, 8);
        measure("rom 8000",        24'h008000, 0, 0, 8);
        measure("rom 808000 slow", 24'h808000, 0, 0, 8);
        measure("rom 808000 fast", 24'h808000, 1, 0, 6);
        measure("rom 008000 fast", 24'h008000, 1, 0, 8);
        measure("wram 7E0000",     24'h7E0000, 0, 0, 8);
        measure("wram 7E fast",    24'h7E0000, 1, 0, 8);
        measure("rom C00000 slow", 24'hC00000, 0, 0, 8);
        measure("rom C00000 fast", 24'hC00000, 1, 0, 6);
        measure("rom 408000 fast", 24'h408000, 1, 0, 8);
        measure("io 80:4016 fast", 24'h804016, 1, 0, 12);
        measure("internal",        24'h000000, 0, 1, 6);

        // Line length: master clocks between two dot-339 boundaries.
        begin
            int seen = 0;
            line_clocks = 0;
            while (seen < 2) begin
                @(negedge clk);
                if (seen == 1) line_clocks++;
                if (dot_tick && dot == 9'd339) seen++;
            end
            check("line clocks", line_clocks, 1364);
        end

        $display("snes_clkdiv_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "clkdiv_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
