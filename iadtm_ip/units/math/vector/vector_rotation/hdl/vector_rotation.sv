//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     math
// Unit Name:   vector_rotation
// Modeling:    RTL (wrapper)
// Description: Rotates a vector by an angle by CORDIC rotation (circular
//              coordinates): cordic with MODE = "ROTATION", COORD = "CIRCULAR".
//
//                o_x = K * (i_x cos(i_angle) - i_y sin(i_angle))
//                o_y = K * (i_y cos(i_angle) + i_x sin(i_angle))
//
//              K = 1.646760258 is not removed: pre-scale the input by 1/K (or
//              the output) and keep |vector| * K below 2^(D-1). i_angle is a
//              32-bit signed BAM (2^32 = one turn); any angle is accepted.
//              Timing and handshake as cordic: one result ITERATIONS+1 clocks
//              after i_start.
//
// Parameters:
//   D          — Signed x/y width (default 18)
//   ITERATIONS — CORDIC iterations, 1..32 (default 16)
//-----------------------------------------------------------------------------
`default_nettype none

module vector_rotation
#(  parameter integer D          = 18,          // Signed x/y width
    parameter integer ITERATIONS = 16           // CORDIC iterations (1-32)
)
(   input  wire             i_clk,              // System clock
    input  wire             i_rst_n,            // Active-low synchronous reset
    input  wire             i_start,            // Start pulse, accepted while idle
    output wire             o_busy,             // Iteration in progress
    output wire             o_valid,            // Result valid pulse
    input  wire [D-1:0]     i_x,                // Signed x
    input  wire [D-1:0]     i_y,                // Signed y
    input  wire [31:0]      i_angle,            // Rotation angle, BAM
    output wire [D-1:0]     o_x,                // Rotated x, scaled by K
    output wire [D-1:0]     o_y                 // Rotated y, scaled by K
);

    wire [31:0] w_unused_z;                     // Residual angle, driven toward 0

    cordic #(
        .D(D), .ITERATIONS(ITERATIONS), .MODE("ROTATION"), .COORD("CIRCULAR")
    ) u_cordic (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(i_start),
        .o_busy(o_busy), .o_valid(o_valid),
        .i_x(i_x), .i_y(i_y), .i_z(i_angle),
        .o_x(o_x), .o_y(o_y), .o_z(w_unused_z)
    );

endmodule : vector_rotation

`default_nettype wire
