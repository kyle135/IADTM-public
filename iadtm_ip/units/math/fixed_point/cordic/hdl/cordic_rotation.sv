//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   cordic_rotation
// Modeling:    RTL (iterative, one CORDIC iteration per clock)
// Description: Sequential circular CORDIC rotator in rotation mode. Rotates
//              the vector (i_x, i_y) by i_angle using a single shared
//              shift/add datapath that is reused once per clock for
//              ITERATIONS cycles. This trades throughput for area compared
//              with an unrolled chain of cordic_stage instances.
//
//              Iteration i, with direction d = sign(z):
//
//                d   = (z >= 0) ? +1 : -1
//                x'  = x - d * (y >>> i)
//                y'  = y + d * (x >>> i)
//                z'  = z - d * atan(2^-i)
//
//              After ITERATIONS steps z ~= 0 and
//                o_x ~= K * (x*cos(angle) - y*sin(angle))
//                o_y ~= K * (x*sin(angle) + y*cos(angle))
//              where K ~= 1.6468 is the CORDIC gain (not compensated here).
//
//              Quadrant pre-rotation:
//                CORDIC only converges for |angle| <= sum(atan(2^-i)) ~=
//                99.88 deg. Requests outside +/-90 deg are first rotated by
//                180 deg, which is free: negate x and y, and add 180 deg to
//                the angle (flip the BAM sign bit). The residual angle is
//                then always within +/-90 deg.
//
//              Angle format: 32-bit signed binary angle measurement (BAM),
//              where 2^32 counts equal one full turn (360 degrees).
//                32'h4000_0000 = +90 deg, 32'h2000_0000 = +45 deg,
//                32'hC000_0000 = -90 deg, 32'h8000_0000 = -180 deg.
//
//              Handshake / timing (edge 0 is the edge that samples i_start):
//                edge 0                : request captured, o_busy rises
//                edges 1..ITERATIONS   : iterations 0..ITERATIONS-1 run
//                edge ITERATIONS       : o_x/o_y load, o_valid pulses for
//                                        one cycle, o_busy falls
//                - i_x, i_y and i_angle only need to be valid in the cycle
//                  i_start is high; they are registered on acceptance.
//                - i_start is ignored while o_busy is high.
//                - A new i_start may be issued in the cycle o_valid is
//                  high, giving one result every ITERATIONS+1 clocks.
//                - o_x/o_y hold their value until the next result.
//
//              Notes:
//                - The caller must pre-scale the input by 1/K or post-scale
//                  the output, and must leave enough headroom in D for the
//                  gain; adder overflow outputs are ignored.
//                - Negating the most negative D-bit value wraps to itself,
//                  so avoid x or y = -2^(D-1) for outer-quadrant angles.
//                - The elementary-angle table has 16 entries and is indexed
//                  by r_iteration[3:0], so ITERATIONS must be 1..16. The
//                  shift amount is also r_iteration, so keep
//                  ITERATIONS <= D.
//
// Parameters:
//   D          — Signed coordinate (x, y) width in bits (default 18).
//   ITERATIONS — Number of CORDIC iterations, 1..16 (default 16). Each one
//                adds roughly one bit of angular precision.
//
// Ports:
//   i_clk           — System clock
//   i_rst_n         — Active-low synchronous reset
//   i_start         — Start pulse, accepted only while idle
//   o_busy          — High while iterations are in progress
//   o_valid         — One-cycle pulse when o_x/o_y hold a new result
//   i_x     [D-1:0] — Input x coordinate (signed)
//   i_y     [D-1:0] — Input y coordinate (signed)
//   i_angle [31:0]  — Rotation angle (signed BAM)
//   o_x     [D-1:0] — Rotated x coordinate, scaled by K
//   o_y     [D-1:0] — Rotated y coordinate, scaled by K
//-----------------------------------------------------------------------------
`default_nettype none

module cordic_rotation
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 18,                   // Signed coordinate width
    parameter integer ITERATIONS = 16           // Circular CORDIC iterations (1-16)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and control                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire             i_clk,              // System clock
    input  wire             i_rst_n,            // Active-low synchronous reset
    input  wire             i_start,            // Start pulse, accepted while idle
    output wire             o_busy,             // Iteration in progress
    output reg              o_valid,            // Result valid pulse
    //------------------------------------------//---------------------------------------
    // Rotation request                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0]     i_x,                // Signed input x coordinate
    input  wire [D-1:0]     i_y,                // Signed input y coordinate
    input  wire [31:0]      i_angle,            // Signed binary angle, full turn = 2^32
    //------------------------------------------//---------------------------------------
    // Rotation result                          // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [D-1:0]     o_x,                // Signed rotated x coordinate, scaled by K
    output reg  [D-1:0]     o_y                 // Signed rotated y coordinate, scaled by K
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // Iteration counter width: enough bits to count 0..ITERATIONS-1 (at least 1 bit).
    localparam integer ITERATION_WIDTH = (ITERATIONS <= 1) ? 1 : $clog2(ITERATIONS);
    // shift_rotate shift-amount port width: enough to encode shifts 0..D-1.
    localparam integer SHIFT_WIDTH = (D <= 2) ? 1 : $clog2(D);
    // +/-90 deg in BAM; angles outside this range get the 180 deg pre-rotation.
    localparam signed [31:0] POSITIVE_QUARTER_TURN = 32'sh4000_0000;
    localparam signed [31:0] NEGATIVE_QUARTER_TURN = 32'shc000_0000;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Iteration state
    reg                    r_busy;                      // Iterating; also gates i_start
    reg  [ITERATION_WIDTH-1:0] r_iteration;             // Current iteration index i
    reg  [D-1:0]          r_x;                          // Working x coordinate
    reg  [D-1:0]          r_y;                          // Working y coordinate
    reg  [31:0]           r_angle;                      // Residual angle z still to rotate

    // Quadrant pre-rotation
    wire                   w_outer_quadrant;            // |i_angle| > 90 deg
    wire [D-1:0]           w_negated_input_x;           // -i_x
    wire [D-1:0]           w_negated_input_y;           // -i_y
    wire                   w_unused_input_x_overflow;   // Negation overflow (ignored)
    wire                   w_unused_input_y_overflow;   // Negation overflow (ignored)
    wire [D-1:0]           w_initial_x;                 // x loaded on i_start
    wire [D-1:0]           w_initial_y;                 // y loaded on i_start
    wire [31:0]            w_initial_angle;             // z loaded on i_start

    // Shared iteration datapath
    wire [SHIFT_WIDTH-1:0] w_shift_amount;              // i, the right-shift distance
    wire [D-1:0]           w_x_shifted;                 // x >>> i
    wire [D-1:0]           w_y_shifted;                 // y >>> i
    wire [31:0]            w_elementary_angle;          // atan(2^-i) in BAM units
    wire [D-1:0]           w_x_operand_b;               // +/-(y >>> i) for the x update
    wire [D-1:0]           w_y_operand_b;               // +/-(x >>> i) for the y update
    wire [31:0]            w_angle_operand_b;           // +/-atan(2^-i) for the z update
    wire [D-1:0]           w_next_x;                    // x after this iteration
    wire [D-1:0]           w_next_y;                    // y after this iteration
    wire [31:0]            w_next_angle;                // z after this iteration
    wire                   w_unused_x_overflow;         // x adder overflow (ignored)
    wire                   w_unused_y_overflow;         // y adder overflow (ignored)
    wire                   w_unused_angle_overflow;     // z adder overflow (ignored)

    //-----------------------------------------------------------------------------------
    // Elementary angle table
    //-----------------------------------------------------------------------------------
    // Returns atan(2^-iteration) as a 32-bit BAM value:
    //     elementary_angle(i) = round(atan(2^-i) / (2*pi) * 2^32)
    // Unlike cordic_stage, the index here is the run-time iteration counter, so this
    // synthesizes to a 16-entry constant lookup table (ROM) driven by r_iteration.
    function automatic [31:0] elementary_angle;
        input [3:0] iteration;
        begin
            case (iteration)
                4'd0:  elementary_angle = 32'h2000_0000;    // 45.000000 deg
                4'd1:  elementary_angle = 32'h12e4_051d;    // 26.565051 deg
                4'd2:  elementary_angle = 32'h09fb_385b;    // 14.036243 deg
                4'd3:  elementary_angle = 32'h0511_11d4;    //  7.125016 deg
                4'd4:  elementary_angle = 32'h028b_0d43;    //  3.576334 deg
                4'd5:  elementary_angle = 32'h0145_d7e1;    //  1.789911 deg
                4'd6:  elementary_angle = 32'h00a2_f61e;    //  0.895174 deg
                4'd7:  elementary_angle = 32'h0051_7c55;    //  0.447614 deg
                4'd8:  elementary_angle = 32'h0028_be53;    //  0.223811 deg
                4'd9:  elementary_angle = 32'h0014_5f2f;    //  0.111906 deg
                4'd10: elementary_angle = 32'h000a_2f98;    //  0.055953 deg
                4'd11: elementary_angle = 32'h0005_17cc;    //  0.027976 deg
                4'd12: elementary_angle = 32'h0002_8be6;    //  0.013988 deg
                4'd13: elementary_angle = 32'h0001_45f3;    //  0.006994 deg
                4'd14: elementary_angle = 32'h0000_a2fa;    //  0.003497 deg
                4'd15: elementary_angle = 32'h0000_517d;    //  0.001749 deg
                default: elementary_angle = 32'h0000_0000;  // Unreachable for a 4-bit index
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_busy = r_busy;

    // Quadrant pre-rotation. If the request is outside +/-90 deg, rotate it by 180 deg
    // before iterating: (x, y) -> (-x, -y) and angle -> angle + 180 deg. Adding 180 deg
    // (2^31) modulo 2^32 only flips the MSB, so it is a single XOR. The result always
    // lands within +/-90 deg, inside the CORDIC convergence range.
    assign w_outer_quadrant = ($signed(i_angle) > POSITIVE_QUARTER_TURN)
                            || ($signed(i_angle) < NEGATIVE_QUARTER_TURN);
    assign w_initial_x = w_outer_quadrant ? w_negated_input_x : i_x;
    assign w_initial_y = w_outer_quadrant ? w_negated_input_y : i_y;
    assign w_initial_angle = w_outer_quadrant ? (i_angle ^ 32'h8000_0000)
                                               : i_angle;

    // Iteration i uses shift distance i and elementary angle atan(2^-i).
    assign w_shift_amount = r_iteration;
    assign w_elementary_angle = elementary_angle(r_iteration[3:0]);

    // Rotation direction / operand selection. r_angle[31] is the sign of the residual
    // angle z. Each "b" operand is passed through (add) or bit-inverted (first half of
    // a two's complement subtract, a - b = a + ~b + 1); the matching adder carry-in
    // below supplies the "+1".
    //
    //   z >= 0 (d = +1):  x - (y>>>i),  y + (x>>>i),  z - atan_i
    //   z <  0 (d = -1):  x + (y>>>i),  y - (x>>>i),  z + atan_i
    assign w_x_operand_b = r_angle[31] ? w_y_shifted : ~w_y_shifted;
    assign w_y_operand_b = r_angle[31] ? ~w_x_shifted : w_x_shifted;
    assign w_angle_operand_b = r_angle[31] ? w_elementary_angle
                                           : ~w_elementary_angle;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Two-state controller (idle / busy):
    //   idle: wait for i_start, then load the pre-rotated request and go busy.
    //   busy: each clock, register one iteration's result and advance r_iteration.
    //         On the last iteration, publish the result to o_x/o_y, pulse o_valid,
    //         and return to idle.
    always_ff @(posedge i_clk) begin : ROTATION_SEQUENCE
        if (!i_rst_n) begin
            r_busy      <= 1'b0;
            r_iteration <= '0;
            r_x         <= '0;
            r_y         <= '0;
            r_angle     <= '0;
            o_valid     <= 1'b0;
            o_x         <= '0;
            o_y         <= '0;
        end
        else begin
            // Default: o_valid is a single-cycle pulse.
            o_valid <= 1'b0;
            if (!r_busy) begin
                // Idle: accept a new request.
                if (i_start) begin
                    r_busy      <= 1'b1;
                    r_iteration <= '0;
                    r_x         <= w_initial_x;
                    r_y         <= w_initial_y;
                    r_angle     <= w_initial_angle;
                end
            end
            else begin
                // Busy: commit iteration r_iteration.
                r_x     <= w_next_x;
                r_y     <= w_next_y;
                r_angle <= w_next_angle;
                if (r_iteration == ITERATIONS-1) begin
                    // Final iteration: publish the result and return to idle. The
                    // outputs take w_next_* directly so they include this iteration.
                    r_busy  <= 1'b0;
                    o_valid <= 1'b1;
                    o_x     <= w_next_x;
                    o_y     <= w_next_y;
                end
                else begin
                    r_iteration <= r_iteration + 1'b1;
                end
            end
        end
    end : ROTATION_SEQUENCE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Input negation for the 180 deg pre-rotation: -v = 0 + ~v + 1.
    add #(.D(D), .TOP("ripple_carry_add")) u_negate_input_x (
        .a({D{1'b0}}), .b(~i_x), .ci(1'b1), .signed_unsigned(1'b1),
        .c(w_negated_input_x), .co(w_unused_input_x_overflow)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_negate_input_y (
        .a({D{1'b0}}), .b(~i_y), .ci(1'b1), .signed_unsigned(1'b1),
        .c(w_negated_input_y), .co(w_unused_input_y_overflow)
    );

    // Variable arithmetic right shift by i (shift_direction = 1 -> right,
    // shift_type = 2'b01 -> arithmetic, sign-preserving). These are real barrel
    // shifters here because the shift amount changes every clock.
    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_x (
        .a(r_x), .shift_direction(1'b1), .shift_amount(w_shift_amount),
        .shift_type(2'b01), .c(w_x_shifted)
    );

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_y (
        .a(r_y), .shift_direction(1'b1), .shift_amount(w_shift_amount),
        .shift_type(2'b01), .c(w_y_shifted)
    );

    // x' = x - d * (y >>> i): subtract when z >= 0, so carry-in = ~sign.
    add #(.D(D), .TOP("ripple_carry_add")) u_update_x (
        .a(r_x), .b(w_x_operand_b), .ci(~r_angle[31]), .signed_unsigned(1'b1),
        .c(w_next_x), .co(w_unused_x_overflow)
    );

    // y' = y + d * (x >>> i): subtract when z < 0, so carry-in = sign.
    add #(.D(D), .TOP("ripple_carry_add")) u_update_y (
        .a(r_y), .b(w_y_operand_b), .ci(r_angle[31]), .signed_unsigned(1'b1),
        .c(w_next_y), .co(w_unused_y_overflow)
    );

    // z' = z - d * atan(2^-i): subtract when z >= 0, driving z toward zero. BAM wraps
    // modulo 360 deg, so the overflow output is not needed.
    add #(.D(32), .TOP("ripple_carry_add")) u_update_angle (
        .a(r_angle), .b(w_angle_operand_b), .ci(~r_angle[31]),
        .signed_unsigned(1'b1), .c(w_next_angle), .co(w_unused_angle_overflow)
    );

endmodule : cordic_rotation

`default_nettype wire
