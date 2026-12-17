// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module bit_wise_shift_mux_tb;
    logic [7:0] a;
    logic [7:0] b;
    logic       sel;
    wire [7:0]  c;
    integer     checks = 0;

    bit_wise_shift_mux #(.n(8)) dut (
        .c(c),
        .sel(sel),
        .a(a),
        .b(b)
    );

    task automatic check(input logic condition, input string message);
        checks++;
        if (!condition)
            $fatal(1, "FAIL [%0s]: sel=%b a=%02h b=%02h c=%02h", message, sel, a, b, c);
        $display("[PASS] %s", message);
    endtask

    initial begin
        a = 8'h3C;
        b = 8'hA5;
        sel = 1'b0;
        #1;
        check(c == b, "sel=0 selects operand B");

        sel = 1'b1;
        #1;
        check(c == a, "sel=1 selects operand A");

        a = 8'h00;
        b = 8'hFF;
        #1;
        check(c == a, "selected operand updates combinationally");

        sel = 1'b0;
        #1;
        check(c == b, "selection changes without a clock");

        $display("=== SUMMARY: %0d PASS, 0 FAIL ===", checks);
        $finish;
    end
endmodule

`default_nettype wire