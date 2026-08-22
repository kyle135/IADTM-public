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
    input  wire             i_rst_n,             // Active-low synchronous reset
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
    localparam integer ITERATION_WIDTH = (ITERATIONS <= 1) ? 1 : $clog2(ITERATIONS);
    localparam integer SHIFT_WIDTH = (D <= 2) ? 1 : $clog2(D);
    localparam signed [31:0] POSITIVE_QUARTER_TURN = 32'sh4000_0000;
    localparam signed [31:0] NEGATIVE_QUARTER_TURN = 32'shc000_0000;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg                    r_busy;
    reg  [ITERATION_WIDTH-1:0] r_iteration;
    reg  [D-1:0]          r_x;
    reg  [D-1:0]          r_y;
    reg  [31:0]           r_angle;

    wire                   w_outer_quadrant;
    wire [D-1:0]           w_negated_input_x;
    wire [D-1:0]           w_negated_input_y;
    wire                   w_unused_input_x_overflow;
    wire                   w_unused_input_y_overflow;
    wire [D-1:0]           w_initial_x;
    wire [D-1:0]           w_initial_y;
    wire [31:0]            w_initial_angle;
    wire [SHIFT_WIDTH-1:0] w_shift_amount;
    wire [D-1:0]           w_x_shifted;
    wire [D-1:0]           w_y_shifted;
    wire [31:0]            w_elementary_angle;
    wire [D-1:0]           w_x_operand_b;
    wire [D-1:0]           w_y_operand_b;
    wire [31:0]            w_angle_operand_b;
    wire [D-1:0]           w_next_x;
    wire [D-1:0]           w_next_y;
    wire [31:0]            w_next_angle;
    wire                   w_unused_x_overflow;
    wire                   w_unused_y_overflow;
    wire                   w_unused_angle_overflow;

    function automatic [31:0] elementary_angle;
        input [3:0] iteration;
        begin
            case (iteration)
                4'd0:  elementary_angle = 32'h2000_0000;
                4'd1:  elementary_angle = 32'h12e4_051d;
                4'd2:  elementary_angle = 32'h09fb_385b;
                4'd3:  elementary_angle = 32'h0511_11d4;
                4'd4:  elementary_angle = 32'h028b_0d43;
                4'd5:  elementary_angle = 32'h0145_d7e1;
                4'd6:  elementary_angle = 32'h00a2_f61e;
                4'd7:  elementary_angle = 32'h0051_7c55;
                4'd8:  elementary_angle = 32'h0028_be53;
                4'd9:  elementary_angle = 32'h0014_5f2f;
                4'd10: elementary_angle = 32'h000a_2f98;
                4'd11: elementary_angle = 32'h0005_17cc;
                4'd12: elementary_angle = 32'h0002_8be6;
                4'd13: elementary_angle = 32'h0001_45f3;
                4'd14: elementary_angle = 32'h0000_a2fa;
                4'd15: elementary_angle = 32'h0000_517d;
                default: elementary_angle = 32'h0000_0000;
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_busy = r_busy;
    assign w_outer_quadrant = ($signed(i_angle) > POSITIVE_QUARTER_TURN)
                            || ($signed(i_angle) < NEGATIVE_QUARTER_TURN);
    assign w_initial_x = w_outer_quadrant ? w_negated_input_x : i_x;
    assign w_initial_y = w_outer_quadrant ? w_negated_input_y : i_y;
    assign w_initial_angle = w_outer_quadrant ? (i_angle ^ 32'h8000_0000)
                                               : i_angle;
    assign w_shift_amount = r_iteration;
    assign w_elementary_angle = elementary_angle(r_iteration[3:0]);

    assign w_x_operand_b = r_angle[31] ? w_y_shifted : ~w_y_shifted;
    assign w_y_operand_b = r_angle[31] ? ~w_x_shifted : w_x_shifted;
    assign w_angle_operand_b = r_angle[31] ? w_elementary_angle
                                           : ~w_elementary_angle;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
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
            o_valid <= 1'b0;
            if (!r_busy) begin
                if (i_start) begin
                    r_busy      <= 1'b1;
                    r_iteration <= '0;
                    r_x         <= w_initial_x;
                    r_y         <= w_initial_y;
                    r_angle     <= w_initial_angle;
                end
            end
            else begin
                r_x     <= w_next_x;
                r_y     <= w_next_y;
                r_angle <= w_next_angle;
                if (r_iteration == ITERATIONS-1) begin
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
    add #(.D(D), .TOP("ripple_carry_add")) u_negate_input_x (
        .a({D{1'b0}}), .b(~i_x), .ci(1'b1), .signed_unsigned(1'b1),
        .c(w_negated_input_x), .co(w_unused_input_x_overflow)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_negate_input_y (
        .a({D{1'b0}}), .b(~i_y), .ci(1'b1), .signed_unsigned(1'b1),
        .c(w_negated_input_y), .co(w_unused_input_y_overflow)
    );

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_x (
        .a(r_x), .shift_direction(1'b1), .shift_amount(w_shift_amount),
        .shift_type(2'b01), .c(w_x_shifted)
    );

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_y (
        .a(r_y), .shift_direction(1'b1), .shift_amount(w_shift_amount),
        .shift_type(2'b01), .c(w_y_shifted)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_update_x (
        .a(r_x), .b(w_x_operand_b), .ci(~r_angle[31]), .signed_unsigned(1'b1),
        .c(w_next_x), .co(w_unused_x_overflow)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_update_y (
        .a(r_y), .b(w_y_operand_b), .ci(r_angle[31]), .signed_unsigned(1'b1),
        .c(w_next_y), .co(w_unused_y_overflow)
    );

    add #(.D(32), .TOP("ripple_carry_add")) u_update_angle (
        .a(r_angle), .b(w_angle_operand_b), .ci(~r_angle[31]),
        .signed_unsigned(1'b1), .c(w_next_angle), .co(w_unused_angle_overflow)
    );

endmodule : cordic_rotation

`default_nettype wire