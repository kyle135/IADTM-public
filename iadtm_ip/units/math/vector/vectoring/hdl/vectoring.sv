//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     math
// Unit Name:   vectoring
// Modeling:    RTL (wrapper)
// Description: Magnitude and phase of a vector by CORDIC vectoring (circular
//              coordinates): cordic with MODE = "VECTORING", COORD = "CIRCULAR".
//
//                o_magnitude = K * sqrt(i_x^2 + i_y^2), K = 1.646760258
//                o_angle     = atan2(i_y, i_x), 32-bit signed BAM
//                              (2^32 = one turn, 32'h4000_0000 = +90 deg)
//
//              All four quadrants. The gain K is not removed, so keep
//              |vector| * K below 2^(D-1). Timing and handshake as cordic: one
//              result ITERATIONS+1 clocks after i_start.
//
// Parameters:
//   D          — Signed x/y width (default 18)
//   ITERATIONS — CORDIC iterations, 1..32 (default 16)
//-----------------------------------------------------------------------------
`default_nettype none

module vectoring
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
    output wire [D-1:0]     o_magnitude,        // K * sqrt(x^2 + y^2)
    output wire [31:0]      o_angle             // atan2(y, x), BAM
);

    wire [D-1:0] w_unused_y;                    // Residual y, driven toward 0

    cordic #(
        .D(D), .ITERATIONS(ITERATIONS), .MODE("VECTORING"), .COORD("CIRCULAR")
    ) u_cordic (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(i_start),
        .o_busy(o_busy), .o_valid(o_valid),
        .i_x(i_x), .i_y(i_y), .i_z(32'h0000_0000),
        .o_x(o_magnitude), .o_y(w_unused_y), .o_z(o_angle)
    );

endmodule : vectoring

`default_nettype wire
