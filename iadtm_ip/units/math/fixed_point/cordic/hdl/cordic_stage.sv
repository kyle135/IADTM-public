//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   cordic_stage
// Modeling:    Structural (combinational)
// Description: One iteration of the circular CORDIC algorithm in rotation
//              mode. Each stage rotates the vector (x, y) by +/- atan(2^-i)
//              using only shifts and adds, and removes that same elementary
//              angle from the residual angle z. Chaining N stages (STAGE =
//              0..N-1) drives z toward zero and rotates (x, y) by the
//              original input angle.
//
//              Iteration i (i = STAGE), with direction d = sign(z):
//
//                d   = (z >= 0) ? +1 : -1
//                x'  = x - d * (y >>> i)
//                y'  = y + d * (x >>> i)
//                z'  = z - d * atan(2^-i)
//
//              Subtraction is performed with the two's complement identity
//              a - b = a + ~b + 1: the operand is inverted and the adder
//              carry-in is set to 1. Addition passes the operand through
//              unchanged with carry-in 0. The sign bit i_angle[31] selects
//              between the two for every adder, so no separate
//              add/subtract units are needed.
//
//                i_angle[31] | d  | x'          | y'          | z'
//                ------------+----+-------------+-------------+-----------
//                0 (z >= 0)  | +1 | x - (y>>>i) | y + (x>>>i) | z - atan_i
//                1 (z <  0)  | -1 | x + (y>>>i) | y - (x>>>i) | z + atan_i
//
//              Angle format: 32-bit signed binary angle measurement (BAM),
//              where 2^32 counts equal one full turn (360 degrees).
//                32'h4000_0000 = +90 deg, 32'h2000_0000 = +45 deg,
//                32'hC000_0000 = -90 deg.
//
//              Notes:
//                - The stage does NOT compensate for the CORDIC gain. Each
//                  iteration scales the vector magnitude by
//                  sqrt(1 + 2^-2i); across many stages this converges to
//                  K ~= 1.6468. The caller must pre-scale the input (e.g.
//                  start with x = 1/K) or post-scale the output.
//                - Overflow/carry outputs of the adders are ignored; the
//                  caller must provide enough headroom in D for the gain.
//                - The elementary-angle table covers STAGE 0..15. Higher
//                  stages fall through to an angle of 0, so they still
//                  rotate x/y but no longer update z. Extend the table
//                  before instantiating more than 16 stages.
//                - The shift amount is STAGE truncated to SHIFT_WIDTH bits,
//                  so STAGE should be kept below D.
//
// Parameters:
//   D     — Signed coordinate (x, y) width in bits (default 18).
//   STAGE — CORDIC iteration index i; sets the shift amount and the
//           elementary angle atan(2^-i) (default 0).
//
// Ports:
//   i_x     [D-1:0] — Current x coordinate (signed, two's complement)
//   i_y     [D-1:0] — Current y coordinate (signed, two's complement)
//   i_angle [31:0]  — Residual angle z still to be rotated (signed BAM)
//   o_x     [D-1:0] — Next-stage x coordinate
//   o_y     [D-1:0] — Next-stage y coordinate
//   o_angle [31:0]  — Next-stage residual angle
//-----------------------------------------------------------------------------
`default_nettype none
module cordic_stage
#(  //----------------------------------//-----------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-----------------------------------------------
    parameter integer D = 18,           // Signed coordinate width in bits
    parameter integer STAGE = 0         // Iteration index i (shift amount / atan index)
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//-----------------------------------------------
    input  wire [D-1:0]  i_x,           // Current x coordinate (signed)
    input  wire [D-1:0]  i_y,           // Current y coordinate (signed)
    input  wire [31:0]   i_angle,       // Residual angle z (signed BAM, 2^32 = 360 deg)
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//-----------------------------------------------
    output wire [D-1:0]  o_x,           // Next-stage x coordinate
    output wire [D-1:0]  o_y,           // Next-stage y coordinate
    output wire [31:0]   o_angle        // Next-stage residual angle
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Width of the shift_rotate shift-amount port. $clog2(D) bits are enough to
    // encode shifts 0..D-1; clamp to at least 1 bit so the port is never zero width.
    localparam integer SHIFT_WIDTH = (D <= 2) ? 1 : $clog2(D);
    // Constant shift amount for this stage: x and y are shifted right by i = STAGE.
    localparam [SHIFT_WIDTH-1:0] SHIFT_AMOUNT = STAGE[SHIFT_WIDTH-1:0];

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire [D-1:0] w_x_shifted;               // x >>> i (arithmetic, sign-preserving)
    wire [D-1:0] w_y_shifted;               // y >>> i (arithmetic, sign-preserving)
    wire [31:0]  w_elementary_angle;        // atan(2^-i) in BAM units
    wire [D-1:0] w_x_operand_b;             // +/-(y >>> i) operand for the x update
    wire [D-1:0] w_y_operand_b;             // +/-(x >>> i) operand for the y update
    wire [31:0]  w_angle_operand_b;         // +/-atan(2^-i) operand for the z update
    wire         w_unused_x_overflow;       // x adder overflow (intentionally ignored)
    wire         w_unused_y_overflow;       // y adder overflow (intentionally ignored)
    wire         w_unused_angle_overflow;   // z adder overflow (intentionally ignored)

    //-----------------------------------------------------------------------------------
    // Elementary Angle Table
    //-----------------------------------------------------------------------------------
    // Returns atan(2^-iteration) as a 32-bit BAM value:
    //     elementary_angle(i) = round(atan(2^-i) / (2*pi) * 2^32)
    // e.g. i = 0 -> atan(1)   = 45.000 deg -> 32'h2000_0000
    //      i = 1 -> atan(1/2) = 26.565 deg -> 32'h12e4_051d
    // For large i, atan(2^-i) ~= 2^-i, so each entry is roughly half the previous.
    // Evaluated at elaboration time (STAGE is constant), so it synthesizes to a
    // constant rather than a lookup table.
    function automatic [31:0] elementary_angle;
        input integer iteration;
        begin
            case (iteration)
                0:  elementary_angle = 32'h2000_0000;   // 45.000000 deg
                1:  elementary_angle = 32'h12e4_051d;   // 26.565051 deg
                2:  elementary_angle = 32'h09fb_385b;   // 14.036243 deg
                3:  elementary_angle = 32'h0511_11d4;   //  7.125016 deg
                4:  elementary_angle = 32'h028b_0d43;   //  3.576334 deg
                5:  elementary_angle = 32'h0145_d7e1;   //  1.789911 deg
                6:  elementary_angle = 32'h00a2_f61e;   //  0.895174 deg
                7:  elementary_angle = 32'h0051_7c55;   //  0.447614 deg
                8:  elementary_angle = 32'h0028_be53;   //  0.223811 deg
                9:  elementary_angle = 32'h0014_5f2f;   //  0.111906 deg
                10: elementary_angle = 32'h000a_2f98;   //  0.055953 deg
                11: elementary_angle = 32'h0005_17cc;   //  0.027976 deg
                12: elementary_angle = 32'h0002_8be6;   //  0.013988 deg
                13: elementary_angle = 32'h0001_45f3;   //  0.006994 deg
                14: elementary_angle = 32'h0000_a2fa;   //  0.003497 deg
                15: elementary_angle = 32'h0000_517d;   //  0.001749 deg
                default: elementary_angle = 32'h0000_0000; // Not tabulated (see header notes)
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Rotation Direction / Operand Selection
    //-----------------------------------------------------------------------------------
    // i_angle[31] is the sign of the residual angle z and selects the rotation
    // direction d. Each "b" operand is either passed through (add) or bit-inverted
    // (first half of a two's complement subtract); the matching carry-in on the
    // adder below supplies the "+1" that completes the subtraction.
    //
    //   z >= 0 (d = +1, rotate counter-clockwise):
    //     x: b = ~(y>>>i), ci = 1  ->  x - (y>>>i)
    //     y: b =  (x>>>i), ci = 0  ->  y + (x>>>i)
    //     z: b = ~atan_i,  ci = 1  ->  z - atan_i
    //
    //   z <  0 (d = -1, rotate clockwise):
    //     x: b =  (y>>>i), ci = 0  ->  x + (y>>>i)
    //     y: b = ~(x>>>i), ci = 1  ->  y - (x>>>i)
    //     z: b =  atan_i,  ci = 0  ->  z + atan_i
    assign w_elementary_angle = elementary_angle(STAGE);
    assign w_x_operand_b = i_angle[31] ? w_y_shifted : ~w_y_shifted;
    assign w_y_operand_b = i_angle[31] ? ~w_x_shifted : w_x_shifted;
    assign w_angle_operand_b = i_angle[31] ? w_elementary_angle
                                            : ~w_elementary_angle;

    //-----------------------------------------------------------------------------------
    // Coordinate Shifters
    //-----------------------------------------------------------------------------------
    // Multiply x and y by 2^-i using an arithmetic right shift (shift_direction = 1
    // -> right, shift_type = 2'b01 -> arithmetic) so negative values keep their sign.
    // The shift amount is a constant, so synthesis reduces each barrel shifter to
    // plain wiring with sign extension.
    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_x (
        .a(i_x),
        .shift_direction(1'b1),             // Right
        .shift_amount(SHIFT_AMOUNT),        // i = STAGE
        .shift_type(2'b01),                 // Arithmetic
        .c(w_x_shifted)
    );

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_y (
        .a(i_y),
        .shift_direction(1'b1),             // Right
        .shift_amount(SHIFT_AMOUNT),        // i = STAGE
        .shift_type(2'b01),                 // Arithmetic
        .c(w_y_shifted)
    );

    //-----------------------------------------------------------------------------------
    // Add / Subtract Updates
    //-----------------------------------------------------------------------------------
    // x' = x - d * (y >>> i)
    // Subtract when z >= 0, so carry-in is the inverted sign bit.
    add #(.D(D), .TOP("ripple_carry_add")) u_update_x (
        .a(i_x),
        .b(w_x_operand_b),
        .ci(~i_angle[31]),                  // 1 completes the two's complement subtract
        .signed_unsigned(1'b1),             // Signed overflow on co (unused)
        .c(o_x),
        .co(w_unused_x_overflow)
    );

    // y' = y + d * (x >>> i)
    // Subtract when z < 0, so carry-in is the sign bit itself.
    add #(.D(D), .TOP("ripple_carry_add")) u_update_y (
        .a(i_y),
        .b(w_y_operand_b),
        .ci(i_angle[31]),                   // 1 completes the two's complement subtract
        .signed_unsigned(1'b1),             // Signed overflow on co (unused)
        .c(o_y),
        .co(w_unused_y_overflow)
    );

    // z' = z - d * atan(2^-i)
    // Subtract when z >= 0, driving the residual angle toward zero. BAM arithmetic
    // wraps naturally modulo 360 deg, so the overflow output is not needed.
    add #(.D(32), .TOP("ripple_carry_add")) u_update_angle (
        .a(i_angle),
        .b(w_angle_operand_b),
        .ci(~i_angle[31]),                  // 1 completes the two's complement subtract
        .signed_unsigned(1'b1),             // Signed overflow on co (unused)
        .c(o_angle),
        .co(w_unused_angle_overflow)
    );
endmodule

`default_nettype wire
