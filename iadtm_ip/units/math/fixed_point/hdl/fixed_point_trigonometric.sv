// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module fixed_point_trigonometric #(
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
    trigonometric #(
        .D(D),
        .F(F),
        .MULTIPLY_TOP(MULTIPLY_TOP),
        .ADD_TOP(ADD_TOP),
        .DIVIDE_TOP(DIVIDE_TOP)
    ) u_trigonometric (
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
endmodule

`default_nettype wire