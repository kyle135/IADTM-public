// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module trigonometric_q_multiply #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral"
) (
    input  wire [D-1:0] a,
    input  wire [D-1:0] b,
    output wire [D-1:0] result
);
    wire [2*D-1:0] product;

    multiply #(
        .D(D),
        .R(2*D),
        .TOP(MULTIPLY_TOP)
    ) u_multiply (
        .a(a),
        .b(b),
        .signed_unsigned(1'b1),
        .c(product)
    );

    assign result = product[F +: D];
endmodule

module trigonometric_q_add #(
    parameter integer D = 32,
    parameter integer SUBTRACT = 0,
    parameter ADD_TOP = "block_carry_look_ahead_add"
) (
    input  wire [D-1:0] a,
    input  wire [D-1:0] b,
    output wire [D-1:0] result
);
    wire [D-1:0] adjusted_b;
    wire carry_out;

    assign adjusted_b = b ^ {D{SUBTRACT[0]}};

    add #(
        .D(D),
        .TOP(ADD_TOP)
    ) u_add (
        .a(a),
        .b(adjusted_b),
        .ci(SUBTRACT[0]),
        .signed_unsigned(1'b1),
        .c(result),
        .co(carry_out)
    );
endmodule

module trigonometric_q_divide #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter integer EPSILON = 32,
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] numerator,
    input  wire [D-1:0] denominator,
    output wire [D-1:0] result,
    output wire         undefined
);
    wire signed [D-1:0] signed_denominator;
    wire signed [2*D-1:0] scaled_numerator;
    wire signed [2*D-1:0] extended_denominator;
    wire [2*D-1:0] quotient;
    wire [2*D-1:0] remainder;

    assign signed_denominator = denominator;
    assign undefined = (signed_denominator >= -EPSILON) &&
                       (signed_denominator <= EPSILON);
    assign scaled_numerator = $signed({{D{numerator[D-1]}}, numerator}) <<< F;
    assign extended_denominator = $signed({{D{denominator[D-1]}}, denominator});

    divide #(
        .D(2*D),
        .TOP(DIVIDE_TOP)
    ) u_divide (
        .i_dividend(scaled_numerator),
        .i_divisor(extended_denominator),
        .i_signed_unsigned(1'b1),
        .o_quotient(quotient),
        .o_remainder(remainder)
    );

    assign result = undefined ? {D{1'b0}} : quotient[D-1:0];
endmodule

module trigonometric #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] sine,
    output wire [D-1:0] cosine,
    output wire [D-1:0] tangent,
    output wire         tangent_undefined,
    output wire [D-1:0] cosecant,
    output wire         cosecant_undefined,
    output wire [D-1:0] secant,
    output wire         secant_undefined,
    output wire [D-1:0] cotangent,
    output wire         cotangent_undefined
);
    localparam signed [D-1:0] ONE = {{(D-1){1'b0}}, 1'b1} << F;
    localparam signed [D-1:0] PI = 64'sd3373259426 >>> (30-F);
    localparam signed [D-1:0] HALF_PI = 64'sd1686629713 >>> (30-F);
    localparam signed [D-1:0] NEG_PI = -PI;
    localparam signed [D-1:0] NEG_HALF_PI = -HALF_PI;
    localparam signed [D-1:0] SIN_C3 = -(ONE / 6);
    localparam signed [D-1:0] SIN_C5 = ONE / 120;
    localparam signed [D-1:0] SIN_C7 = -(ONE / 5040);
    localparam signed [D-1:0] COS_C2 = -(ONE / 2);
    localparam signed [D-1:0] COS_C4 = ONE / 24;
    localparam signed [D-1:0] COS_C6 = -(ONE / 720);
    localparam signed [D-1:0] TAN_EPSILON = 32;

    wire signed [D-1:0] signed_angle;
    wire [D-1:0] pi_minus_angle;
    wire [D-1:0] neg_pi_minus_angle;
    wire [D-1:0] reduced_angle;
    wire reflect_cosine;
    wire [D-1:0] angle_squared;
    wire [D-1:0] sin_mul_1;
    wire [D-1:0] sin_add_1;
    wire [D-1:0] sin_mul_2;
    wire [D-1:0] sin_add_2;
    wire [D-1:0] sin_mul_3;
    wire [D-1:0] sin_add_3;
    wire [D-1:0] sine_value;
    wire [D-1:0] cos_mul_1;
    wire [D-1:0] cos_add_1;
    wire [D-1:0] cos_mul_2;
    wire [D-1:0] cos_add_2;
    wire [D-1:0] cos_mul_3;
    wire [D-1:0] cosine_magnitude;
    wire [D-1:0] negated_cosine;

    assign signed_angle = angle;

    trigonometric_q_add #(.D(D), .SUBTRACT(1), .ADD_TOP(ADD_TOP)) u_pi_subtract (
        .a(PI), .b(angle), .result(pi_minus_angle)
    );
    trigonometric_q_add #(.D(D), .SUBTRACT(1), .ADD_TOP(ADD_TOP)) u_neg_pi_subtract (
        .a(NEG_PI), .b(angle), .result(neg_pi_minus_angle)
    );

    assign reduced_angle = signed_angle > HALF_PI ? pi_minus_angle :
                           signed_angle < NEG_HALF_PI ? neg_pi_minus_angle : angle;
    assign reflect_cosine = (signed_angle > HALF_PI) || (signed_angle < NEG_HALF_PI);

    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_angle_squared (
        .a(reduced_angle), .b(reduced_angle), .result(angle_squared)
    );

    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_sin_mul_1 (
        .a(angle_squared), .b(SIN_C7), .result(sin_mul_1)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_sin_add_1 (
        .a(SIN_C5), .b(sin_mul_1), .result(sin_add_1)
    );
    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_sin_mul_2 (
        .a(angle_squared), .b(sin_add_1), .result(sin_mul_2)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_sin_add_2 (
        .a(SIN_C3), .b(sin_mul_2), .result(sin_add_2)
    );
    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_sin_mul_3 (
        .a(angle_squared), .b(sin_add_2), .result(sin_mul_3)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_sin_add_3 (
        .a(ONE), .b(sin_mul_3), .result(sin_add_3)
    );
    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_sine (
        .a(reduced_angle), .b(sin_add_3), .result(sine_value)
    );

    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_cos_mul_1 (
        .a(angle_squared), .b(COS_C6), .result(cos_mul_1)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_cos_add_1 (
        .a(COS_C4), .b(cos_mul_1), .result(cos_add_1)
    );
    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_cos_mul_2 (
        .a(angle_squared), .b(cos_add_1), .result(cos_mul_2)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_cos_add_2 (
        .a(COS_C2), .b(cos_mul_2), .result(cos_add_2)
    );
    trigonometric_q_multiply #(.D(D), .F(F), .MULTIPLY_TOP(MULTIPLY_TOP)) u_cos_mul_3 (
        .a(angle_squared), .b(cos_add_2), .result(cos_mul_3)
    );
    trigonometric_q_add #(.D(D), .ADD_TOP(ADD_TOP)) u_cos_add_3 (
        .a(ONE), .b(cos_mul_3), .result(cosine_magnitude)
    );
    trigonometric_q_add #(.D(D), .SUBTRACT(1), .ADD_TOP(ADD_TOP)) u_cosine_negate (
        .a({D{1'b0}}), .b(cosine_magnitude), .result(negated_cosine)
    );

    assign sine = sine_value;
    assign cosine = reflect_cosine ? negated_cosine : cosine_magnitude;

    trigonometric_q_divide #(
        .D(D), .F(F), .EPSILON(TAN_EPSILON), .DIVIDE_TOP(DIVIDE_TOP)
    ) u_tangent (
        .numerator(sine), .denominator(cosine),
        .result(tangent), .undefined(tangent_undefined)
    );
    trigonometric_q_divide #(
        .D(D), .F(F), .EPSILON(TAN_EPSILON), .DIVIDE_TOP(DIVIDE_TOP)
    ) u_cosecant (
        .numerator(ONE), .denominator(sine),
        .result(cosecant), .undefined(cosecant_undefined)
    );
    trigonometric_q_divide #(
        .D(D), .F(F), .EPSILON(TAN_EPSILON), .DIVIDE_TOP(DIVIDE_TOP)
    ) u_secant (
        .numerator(ONE), .denominator(cosine),
        .result(secant), .undefined(secant_undefined)
    );
    trigonometric_q_divide #(
        .D(D), .F(F), .EPSILON(TAN_EPSILON), .DIVIDE_TOP(DIVIDE_TOP)
    ) u_cotangent (
        .numerator(cosine), .denominator(sine),
        .result(cotangent), .undefined(cotangent_undefined)
    );
endmodule

`default_nettype wire