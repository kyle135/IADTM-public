// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module exponentiate_tb;
    localparam integer D = 8;
    localparam integer E = 4;
    localparam integer R = 16;

    reg  [D-1:0] base;
    reg  [E-1:0] exponent;
    reg          signed_unsigned;
    wire [R-1:0] result;
    wire [R-1:0] array_result;
    integer failures;

    exponentiate #(
        .D(D),
        .E(E),
        .R(R)
    ) dut (
        .base(base),
        .exponent(exponent),
        .signed_unsigned(signed_unsigned),
        .result(result)
    );

    exponentiate #(
        .D(D),
        .E(E),
        .R(R),
        .MULTIPLY_TOP("array")
    ) array_dut (
        .base(base),
        .exponent(exponent),
        .signed_unsigned(signed_unsigned),
        .result(array_result)
    );

    task check;
        input [D-1:0] test_base;
        input [E-1:0] test_exponent;
        input test_signed_unsigned;
        input [R-1:0] expected;
        begin
            base = test_base;
            exponent = test_exponent;
            signed_unsigned = test_signed_unsigned;
            #1;
            if (result !== expected) begin
                $display("FAIL base=%0d exponent=%0d signed=%0b result=0x%0h expected=0x%0h",
                         test_base, test_exponent, test_signed_unsigned, result, expected);
                failures = failures + 1;
            end
            if (array_result !== expected) begin
                $display("FAIL array base=%0d exponent=%0d signed=%0b result=0x%0h expected=0x%0h",
                         test_base, test_exponent, test_signed_unsigned, array_result, expected);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        failures = 0;
        check(8'd2,   4'd10, 1'b0, 16'd1024);
        check(8'd7,   4'd0,  1'b0, 16'd1);
        check(8'd0,   4'd0,  1'b0, 16'd1);
        check(8'd0,   4'd5,  1'b0, 16'd0);
        check(-8'sd3, 4'd3,  1'b1, -16'sd27);
        check(-8'sd3, 4'd4,  1'b1, 16'd81);
        check(8'd16,  4'd4,  1'b0, 16'd0);

        if (failures == 0)
            $display("SIMULATION PASS");
        else
            $display("SIMULATION FAIL: %0d error(s)", failures);

        $finish(failures != 0);
    end
endmodule