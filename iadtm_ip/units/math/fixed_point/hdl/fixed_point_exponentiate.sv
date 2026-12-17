// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module fixed_point_exponentiate #(
    parameter integer D = 32,
    parameter integer E = 8,
    parameter integer R = 2*D,
    parameter MULTIPLY_TOP = "behavioral"
) (
    input  wire [D-1:0] base,
    input  wire [E-1:0] exponent,
    input  wire         signed_unsigned,
    output wire [R-1:0] result
);
    exponentiate #(
        .D(D),
        .E(E),
        .R(R),
        .MULTIPLY_TOP(MULTIPLY_TOP)
    ) u_exponentiate (
        .base(base),
        .exponent(exponent),
        .signed_unsigned(signed_unsigned),
        .result(result)
    );
endmodule

`default_nettype wire