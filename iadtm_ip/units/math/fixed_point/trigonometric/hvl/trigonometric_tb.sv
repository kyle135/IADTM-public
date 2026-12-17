// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module trigonometric_tb;
    localparam integer D = 32;
    localparam integer F = 14;
    localparam integer SCALE = (1 << F);
    localparam integer HALF_PI_Q = 32'sd25736;
    localparam integer PI_Q = 32'sd51472;
    localparam integer DIVIDE_EPSILON = 32;
    localparam integer TANGENT_RELIABLE_COS_MIN = 512;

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
    wire [D-1:0] reduced_angle;
    wire         reflect_cosine;
    wire [D-1:0] sine_only;
    wire [D-1:0] cosine_only;
    wire [D-1:0] tangent_only;
    wire [D-1:0] cosecant_only;
    wire [D-1:0] secant_only;
    wire [D-1:0] cotangent_only;
    wire tangent_only_undefined;
    wire cosecant_only_undefined;
    wire secant_only_undefined;
    wire cotangent_only_undefined;
    wire tangent_undefined_by_block;
    integer failures;
    integer sweep_cases;
    integer max_sine_error;
    integer max_cosine_error;
    integer max_tangent_error;
    integer worst_sine_angle;
    integer worst_cosine_angle;
    integer worst_tangent_angle;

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

    angle_reduction #(.D(D), .F(F)) u_angle_reduction (
        .angle(angle),
        .reduced_angle(reduced_angle),
        .reflect_cosine(reflect_cosine)
    );

    sine #(.D(D), .F(F)) u_sine (
        .angle(angle),
        .value(sine_only)
    );

    cosine #(.D(D), .F(F)) u_cosine (
        .angle(angle),
        .value(cosine_only)
    );

    tangent #(.D(D), .F(F)) u_tangent (
        .angle(angle),
        .value(tangent_only),
        .undefined(tangent_only_undefined)
    );

    cosecant #(.D(D), .F(F)) u_cosecant (
        .angle(angle),
        .value(cosecant_only),
        .undefined(cosecant_only_undefined)
    );

    secant #(.D(D), .F(F)) u_secant (
        .angle(angle),
        .value(secant_only),
        .undefined(secant_only_undefined)
    );

    cotangent #(.D(D), .F(F)) u_cotangent (
        .angle(angle),
        .value(cotangent_only),
        .undefined(cotangent_only_undefined)
    );

    undefined_detector #(.D(D), .EPSILON(DIVIDE_EPSILON)) u_undefined_detector (
        .value(cosine),
        .undefined(tangent_undefined_by_block)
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

    function integer absolute_integer;
        input integer value;
        begin
            absolute_integer = value < 0 ? -value : value;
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

    task check_against_reference;
        input signed [D-1:0] test_angle;
        input integer tolerance_sine;
        input integer tolerance_cosine;
        input integer tolerance_tangent;
        real angle_radians;
        real expected_sine_real;
        real expected_cosine_real;
        real expected_tangent_real;
        integer expected_sine;
        integer expected_cosine;
        integer expected_tangent;
        integer actual_sine;
        integer actual_cosine;
        integer actual_tangent;
        integer sine_error;
        integer cosine_error;
        integer tangent_error;
        reg expected_tangent_undefined;
        reg expected_tangent_reliable;
        begin
            angle = test_angle;
            #1;

            angle_radians = $itor(test_angle) / $itor(SCALE);
            expected_sine_real = $sin(angle_radians);
            expected_cosine_real = $cos(angle_radians);
            expected_tangent_real = $tan(angle_radians);

            expected_sine = $rtoi(expected_sine_real * $itor(SCALE));
            expected_cosine = $rtoi(expected_cosine_real * $itor(SCALE));
            expected_tangent = $rtoi(expected_tangent_real * $itor(SCALE));
            expected_tangent_undefined = absolute_integer(expected_cosine)
                                       <= DIVIDE_EPSILON;
            expected_tangent_reliable = absolute_integer(expected_cosine)
                                     > TANGENT_RELIABLE_COS_MIN;

            actual_sine = $signed(sine);
            actual_cosine = $signed(cosine);
            actual_tangent = $signed(tangent);

            sine_error = absolute_integer(actual_sine - expected_sine);
            cosine_error = absolute_integer(actual_cosine - expected_cosine);
            tangent_error = absolute_integer(actual_tangent - expected_tangent);

            if (sine_error > max_sine_error) begin
                max_sine_error = sine_error;
                worst_sine_angle = test_angle;
            end
            if (cosine_error > max_cosine_error) begin
                max_cosine_error = cosine_error;
                worst_cosine_angle = test_angle;
            end
            if (!expected_tangent_undefined && expected_tangent_reliable &&
                (tangent_error > max_tangent_error)) begin
                max_tangent_error = tangent_error;
                worst_tangent_angle = test_angle;
            end

            if ((sine_error > tolerance_sine) ||
                (cosine_error > tolerance_cosine) ||
                ((tangent_undefined !== expected_tangent_undefined)) ||
                (!expected_tangent_undefined && expected_tangent_reliable &&
                 (tangent_error > tolerance_tangent))) begin
                $display("FAIL sweep angle=%0d sin=%0d/%0d cos=%0d/%0d tan=%0d/%0d undef=%0b/%0b",
                         test_angle,
                         actual_sine, expected_sine,
                         actual_cosine, expected_cosine,
                         actual_tangent, expected_tangent,
                         tangent_undefined, expected_tangent_undefined);
                failures = failures + 1;
            end

            sweep_cases = sweep_cases + 1;
        end
    endtask

    task check_blocks_match_top;
        input signed [D-1:0] test_angle;
        begin
            angle = test_angle;
            #1;
            if ((sine_only !== sine) ||
                (cosine_only !== cosine) ||
                (tangent_only !== tangent) ||
                (tangent_only_undefined !== tangent_undefined) ||
                (cosecant_only !== cosecant) ||
                (cosecant_only_undefined !== cosecant_undefined) ||
                (secant_only !== secant) ||
                (secant_only_undefined !== secant_undefined) ||
                (cotangent_only !== cotangent) ||
                (cotangent_only_undefined !== cotangent_undefined) ||
                (tangent_undefined_by_block !== tangent_undefined)) begin
                $display("FAIL wrappers angle=%0d", test_angle);
                failures = failures + 1;
            end
        end
    endtask

    task check_angle_reduction;
        input signed [D-1:0] test_angle;
        input signed [D-1:0] expected_reduced;
        input expected_reflect;
        begin
            angle = test_angle;
            #1;
            if (($signed(reduced_angle) !== expected_reduced) ||
                (reflect_cosine !== expected_reflect)) begin
                $display("FAIL reduction angle=%0d reduced=%0d/%0d reflect=%0b/%0b",
                         test_angle, $signed(reduced_angle), expected_reduced,
                         reflect_cosine, expected_reflect);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        integer q_angle;
        integer offset;

        failures = 0;
        sweep_cases = 0;
        max_sine_error = 0;
        max_cosine_error = 0;
        max_tangent_error = 0;
        worst_sine_angle = 0;
        worst_cosine_angle = 0;
        worst_tangent_angle = 0;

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

        check_angle_reduction(32'sd0, 32'sd0, 1'b0);
        check_angle_reduction(32'sd25736, 32'sd25735, 1'b1);
        check_angle_reduction(32'sd30000, 32'sd21471, 1'b1);
        check_angle_reduction(-32'sd30000, -32'sd21471, 1'b1);

        check_blocks_match_top(32'sd0);
        check_blocks_match_top(32'sd8579);
        check_blocks_match_top(32'sd12868);
        check_blocks_match_top(32'sd25736);
        check_blocks_match_top(-32'sd25736);

        // Broad sweep over [-pi, pi] in Q14 steps of 1/32 rad.
        for (q_angle = -PI_Q; q_angle <= PI_Q; q_angle = q_angle + 512)
            check_against_reference(q_angle, 160, 160, 7000);

        // Dense checks around the tangent poles at +/-pi/2.
        for (offset = -256; offset <= 256; offset = offset + 16) begin
            check_against_reference(HALF_PI_Q + offset, 192, 192, 10000);
            check_against_reference(-HALF_PI_Q + offset, 192, 192, 10000);
        end

        $display("SWEEP SUMMARY: cases=%0d max|sin_err|=%0d @angle=%0d max|cos_err|=%0d @angle=%0d max|tan_err|=%0d @angle=%0d",
                 sweep_cases,
                 max_sine_error, worst_sine_angle,
                 max_cosine_error, worst_cosine_angle,
                 max_tangent_error, worst_tangent_angle);

        if (failures == 0)
            $display("SIMULATION PASS");
        else
            $fatal(1, "SIMULATION FAIL: %0d error(s)", failures);
        $finish;
    end
endmodule

`default_nettype wire