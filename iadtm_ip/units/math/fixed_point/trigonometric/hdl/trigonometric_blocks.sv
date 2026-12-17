// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module angle_reduction #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter ADD_TOP = "block_carry_look_ahead_add"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] reduced_angle,
    output wire         reflect_cosine
);
    localparam signed [D-1:0] PI = 64'sd3373259426 >>> (30-F);
    localparam signed [D-1:0] HALF_PI = 64'sd1686629713 >>> (30-F);
    localparam signed [D-1:0] NEG_PI = -PI;
    localparam signed [D-1:0] NEG_HALF_PI = -HALF_PI;

    wire signed [D-1:0] signed_angle;
    wire [D-1:0] pi_minus_angle;
    wire [D-1:0] neg_pi_minus_angle;

    assign signed_angle = angle;

    trigonometric_q_add #(.D(D), .SUBTRACT(1), .ADD_TOP(ADD_TOP)) u_pi_subtract (
        .a(PI),
        .b(angle),
        .result(pi_minus_angle)
    );

    trigonometric_q_add #(.D(D), .SUBTRACT(1), .ADD_TOP(ADD_TOP)) u_neg_pi_subtract (
        .a(NEG_PI),
        .b(angle),
        .result(neg_pi_minus_angle)
    );

    assign reduced_angle = signed_angle > HALF_PI ? pi_minus_angle :
                           signed_angle < NEG_HALF_PI ? neg_pi_minus_angle : angle;
    assign reflect_cosine = (signed_angle > HALF_PI) || (signed_angle < NEG_HALF_PI);
endmodule

module undefined_detector #(
    parameter integer D = 32,
    parameter integer EPSILON = 32
) (
    input  wire [D-1:0] value,
    output wire         undefined
);
    wire signed [D-1:0] signed_value;
    assign signed_value = value;
    assign undefined = (signed_value >= -EPSILON) && (signed_value <= EPSILON);
endmodule

module sine #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value
);
    wire [D-1:0] w_cosine;
    wire [D-1:0] w_tangent;
    wire [D-1:0] w_cosecant;
    wire [D-1:0] w_secant;
    wire [D-1:0] w_cotangent;
    wire w_tangent_undefined;
    wire w_cosecant_undefined;
    wire w_secant_undefined;
    wire w_cotangent_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(value),
        .cosine(w_cosine),
        .tangent(w_tangent),
        .tangent_undefined(w_tangent_undefined),
        .cosecant(w_cosecant),
        .cosecant_undefined(w_cosecant_undefined),
        .secant(w_secant),
        .secant_undefined(w_secant_undefined),
        .cotangent(w_cotangent),
        .cotangent_undefined(w_cotangent_undefined)
    );
endmodule

module cosine #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value
);
    wire [D-1:0] w_sine;
    wire [D-1:0] w_tangent;
    wire [D-1:0] w_cosecant;
    wire [D-1:0] w_secant;
    wire [D-1:0] w_cotangent;
    wire w_tangent_undefined;
    wire w_cosecant_undefined;
    wire w_secant_undefined;
    wire w_cotangent_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(w_sine),
        .cosine(value),
        .tangent(w_tangent),
        .tangent_undefined(w_tangent_undefined),
        .cosecant(w_cosecant),
        .cosecant_undefined(w_cosecant_undefined),
        .secant(w_secant),
        .secant_undefined(w_secant_undefined),
        .cotangent(w_cotangent),
        .cotangent_undefined(w_cotangent_undefined)
    );
endmodule

module tangent #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value,
    output wire         undefined
);
    wire [D-1:0] w_sine;
    wire [D-1:0] w_cosine;
    wire [D-1:0] w_cosecant;
    wire [D-1:0] w_secant;
    wire [D-1:0] w_cotangent;
    wire w_cosecant_undefined;
    wire w_secant_undefined;
    wire w_cotangent_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(w_sine),
        .cosine(w_cosine),
        .tangent(value),
        .tangent_undefined(undefined),
        .cosecant(w_cosecant),
        .cosecant_undefined(w_cosecant_undefined),
        .secant(w_secant),
        .secant_undefined(w_secant_undefined),
        .cotangent(w_cotangent),
        .cotangent_undefined(w_cotangent_undefined)
    );
endmodule

module cosecant #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value,
    output wire         undefined
);
    wire [D-1:0] w_sine;
    wire [D-1:0] w_cosine;
    wire [D-1:0] w_tangent;
    wire [D-1:0] w_secant;
    wire [D-1:0] w_cotangent;
    wire w_tangent_undefined;
    wire w_secant_undefined;
    wire w_cotangent_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(w_sine),
        .cosine(w_cosine),
        .tangent(w_tangent),
        .tangent_undefined(w_tangent_undefined),
        .cosecant(value),
        .cosecant_undefined(undefined),
        .secant(w_secant),
        .secant_undefined(w_secant_undefined),
        .cotangent(w_cotangent),
        .cotangent_undefined(w_cotangent_undefined)
    );
endmodule

module secant #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value,
    output wire         undefined
);
    wire [D-1:0] w_sine;
    wire [D-1:0] w_cosine;
    wire [D-1:0] w_tangent;
    wire [D-1:0] w_cosecant;
    wire [D-1:0] w_cotangent;
    wire w_tangent_undefined;
    wire w_cosecant_undefined;
    wire w_cotangent_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(w_sine),
        .cosine(w_cosine),
        .tangent(w_tangent),
        .tangent_undefined(w_tangent_undefined),
        .cosecant(w_cosecant),
        .cosecant_undefined(w_cosecant_undefined),
        .secant(value),
        .secant_undefined(undefined),
        .cotangent(w_cotangent),
        .cotangent_undefined(w_cotangent_undefined)
    );
endmodule

module cotangent #(
    parameter integer D = 32,
    parameter integer F = 14,
    parameter MULTIPLY_TOP = "behavioral",
    parameter ADD_TOP = "block_carry_look_ahead_add",
    parameter [8*20-1:0] DIVIDE_TOP = "behavioral"
) (
    input  wire [D-1:0] angle,
    output wire [D-1:0] value,
    output wire         undefined
);
    wire [D-1:0] w_sine;
    wire [D-1:0] w_cosine;
    wire [D-1:0] w_tangent;
    wire [D-1:0] w_cosecant;
    wire [D-1:0] w_secant;
    wire w_tangent_undefined;
    wire w_cosecant_undefined;
    wire w_secant_undefined;

    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
        .angle(angle),
        .sine(w_sine),
        .cosine(w_cosine),
        .tangent(w_tangent),
        .tangent_undefined(w_tangent_undefined),
        .cosecant(w_cosecant),
        .cosecant_undefined(w_cosecant_undefined),
        .secant(w_secant),
        .secant_undefined(w_secant_undefined),
        .cotangent(value),
        .cotangent_undefined(undefined)
    );
endmodule

`default_nettype wire