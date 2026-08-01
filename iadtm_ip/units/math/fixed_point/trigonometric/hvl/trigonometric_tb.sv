`timescale 1ns/1ps
`default_nettype none

module trigonometric_tb;
    localparam integer D = 32;
    localparam integer F = 14;

    reg  [D-1:0] angle;
    wire [D-1:0] sine;
    wire [D-1:0] cosine;
    wire [D-1:0] tangent;
    wire         tangent_undefined;
    wire [D-1:0] cosecant;
    wire         cosecant_undefined;
    wire [D-1:0] secant;
    wire         secant_undefined;
    wire [D-1:0] cotangent;
    wire         cotangent_undefined;
    integer failures;

    trigonometric #(.D(D), .F(F)) dut (
        .angle(angle),
        .sine(sine),
        .cosine(cosine),
        .tangent(tangent),
        .tangent_undefined(tangent_undefined),
        .cosecant(cosecant),
        .cosecant_undefined(cosecant_undefined),
        .secant(secant),
        .secant_undefined(secant_undefined),
        .cotangent(cotangent),
        .cotangent_undefined(cotangent_undefined)
    );

    function integer absolute_difference;
        input signed [D-1:0] actual;
        input signed [D-1:0] expected;
        integer difference;
        begin
            difference = actual - expected;
            absolute_difference = difference < 0 ? -difference : difference;
        end
    endfunction

    task check;
        input signed [D-1:0] test_angle;
        input signed [D-1:0] expected_sine;
        input signed [D-1:0] expected_cosine;
        input signed [D-1:0] expected_tangent;
        input expected_undefined;
        input integer tolerance;
        begin
            angle = test_angle;
            #1;
            if ((absolute_difference(sine, expected_sine) > tolerance) ||
                (absolute_difference(cosine, expected_cosine) > tolerance) ||
                (!expected_undefined &&
                 (absolute_difference(tangent, expected_tangent) > tolerance)) ||
                (tangent_undefined !== expected_undefined)) begin
                $display("FAIL angle=%0d sin=%0d cos=%0d tan=%0d undef=%0b",
                         test_angle, $signed(sine), $signed(cosine),
                         $signed(tangent), tangent_undefined);
                failures = failures + 1;
            end
        end
    endtask

    task check_reciprocals;
        input signed [D-1:0] expected_cosecant;
        input expected_cosecant_undefined;
        input signed [D-1:0] expected_secant;
        input expected_secant_undefined;
        input signed [D-1:0] expected_cotangent;
        input expected_cotangent_undefined;
        input integer tolerance;
        begin
            if ((!expected_cosecant_undefined &&
                 (absolute_difference(cosecant, expected_cosecant) > tolerance)) ||
                (!expected_secant_undefined &&
                 (absolute_difference(secant, expected_secant) > tolerance)) ||
                (!expected_cotangent_undefined &&
                 (absolute_difference(cotangent, expected_cotangent) > tolerance)) ||
                (cosecant_undefined !== expected_cosecant_undefined) ||
                (secant_undefined !== expected_secant_undefined) ||
                (cotangent_undefined !== expected_cotangent_undefined)) begin
                $display("FAIL reciprocal csc=%0d/%0b sec=%0d/%0b cot=%0d/%0b",
                         $signed(cosecant), cosecant_undefined,
                         $signed(secant), secant_undefined,
                         $signed(cotangent), cotangent_undefined);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        failures = 0;
        check(32'sd0,      32'sd0,       32'sd16384,   32'sd0,       1'b0, 8);
        check_reciprocals(32'sd0, 1'b1, 32'sd16384, 1'b0, 32'sd0, 1'b1, 8);
        check(32'sd8579,   32'sd8192,    32'sd14189,   32'sd9459,    1'b0, 32);
        check_reciprocals(32'sd32768, 1'b0, 32'sd18919, 1'b0, 32'sd28378, 1'b0, 96);
        check(32'sd12868,  32'sd11585,   32'sd11585,   32'sd16384,   1'b0, 48);
        check_reciprocals(32'sd23170, 1'b0, 32'sd23170, 1'b0, 32'sd16384, 1'b0, 96);
        check(-32'sd12868, -32'sd11585,  32'sd11585,  -32'sd16384,   1'b0, 48);
        check_reciprocals(-32'sd23170, 1'b0, 32'sd23170, 1'b0, -32'sd16384, 1'b0, 96);
        check(32'sd25736,  32'sd16384,   32'sd0,       32'sd0,       1'b1, 32);
        check_reciprocals(32'sd16384, 1'b0, 32'sd0, 1'b1, 32'sd0, 1'b0, 48);
        check(32'sd51472,  32'sd0,      -32'sd16384,   32'sd0,       1'b0, 32);
        check_reciprocals(32'sd0, 1'b1, -32'sd16384, 1'b0, 32'sd0, 1'b1, 48);

        if (failures == 0)
            $display("SIMULATION PASS");
        else
            $fatal(1, "SIMULATION FAIL: %0d error(s)", failures);
        $finish;
    end
endmodule

`default_nettype wire