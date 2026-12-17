// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module exponentiate #(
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
    wire [R-1:0] power [0:E];
    wire [R-1:0] accumulator [0:E];
    wire [R-1:0] accumulated_product [0:E-1];

    assign power[0] = signed_unsigned && base[D-1]
                    ? {{(R-D){1'b1}}, base}
                    : {{(R-D){1'b0}}, base};
    assign accumulator[0] = {{(R-1){1'b0}}, 1'b1};

    genvar stage;
    generate
        for (stage = 0; stage < E; stage = stage + 1) begin : G_EXPONENT_STAGE
            multiply #(
                .D(R),
                .R(R),
                .TOP(MULTIPLY_TOP)
            ) u_accumulate_multiply (
                .a(accumulator[stage]),
                .b(power[stage]),
                .signed_unsigned(signed_unsigned),
                .c(accumulated_product[stage])
            );

            assign accumulator[stage+1] = exponent[stage]
                                          ? accumulated_product[stage]
                                          : accumulator[stage];

            multiply #(
                .D(R),
                .R(R),
                .TOP(MULTIPLY_TOP)
            ) u_square_multiply (
                .a(power[stage]),
                .b(power[stage]),
                .signed_unsigned(signed_unsigned),
                .c(power[stage+1])
            );
        end
    endgenerate

    assign result = accumulator[E];
endmodule

`default_nettype wire