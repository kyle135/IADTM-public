// Author: Kyle D. Gilsdorf
`default_nettype none

module cordic_rotate #(
    parameter integer D = 18,
    parameter integer ITERATIONS = 16
) (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_start,
    output wire         o_busy,
    output wire         o_valid,
    input  wire [D-1:0] i_x,
    input  wire [D-1:0] i_y,
    input  wire [31:0]  i_angle,
    output wire [D-1:0] o_x,
    output wire [D-1:0] o_y
);
    // Compatibility wrapper around the existing rotation engine.
    cordic_rotation #(
        .D(D),
        .ITERATIONS(ITERATIONS)
    ) u_cordic_rotation (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_start(i_start),
        .o_busy(o_busy),
        .o_valid(o_valid),
        .i_x(i_x),
        .i_y(i_y),
        .i_angle(i_angle),
        .o_x(o_x),
        .o_y(o_y)
    );
endmodule

`default_nettype wire