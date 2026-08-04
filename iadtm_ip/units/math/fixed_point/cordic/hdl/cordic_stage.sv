`default_nettype none

module cordic_stage #(
    parameter integer D = 18,
    parameter integer STAGE = 0
) (
    input  wire [D-1:0]  i_x,
    input  wire [D-1:0]  i_y,
    input  wire [31:0]   i_angle,
    output wire [D-1:0]  o_x,
    output wire [D-1:0]  o_y,
    output wire [31:0]   o_angle
);
    localparam integer SHIFT_WIDTH = (D <= 2) ? 1 : $clog2(D);
    localparam [SHIFT_WIDTH-1:0] SHIFT_AMOUNT = STAGE[SHIFT_WIDTH-1:0];

    wire [D-1:0] w_x_shifted;
    wire [D-1:0] w_y_shifted;
    wire [31:0]  w_elementary_angle;
    wire [D-1:0] w_x_operand_b;
    wire [D-1:0] w_y_operand_b;
    wire [31:0]  w_angle_operand_b;
    wire         w_unused_x_overflow;
    wire         w_unused_y_overflow;
    wire         w_unused_angle_overflow;

    function automatic [31:0] elementary_angle;
        input integer iteration;
        begin
            case (iteration)
                0:  elementary_angle = 32'h2000_0000;
                1:  elementary_angle = 32'h12e4_051d;
                2:  elementary_angle = 32'h09fb_385b;
                3:  elementary_angle = 32'h0511_11d4;
                4:  elementary_angle = 32'h028b_0d43;
                5:  elementary_angle = 32'h0145_d7e1;
                6:  elementary_angle = 32'h00a2_f61e;
                7:  elementary_angle = 32'h0051_7c55;
                8:  elementary_angle = 32'h0028_be53;
                9:  elementary_angle = 32'h0014_5f2f;
                10: elementary_angle = 32'h000a_2f98;
                11: elementary_angle = 32'h0005_17cc;
                12: elementary_angle = 32'h0002_8be6;
                13: elementary_angle = 32'h0001_45f3;
                14: elementary_angle = 32'h0000_a2fa;
                15: elementary_angle = 32'h0000_517d;
                default: elementary_angle = 32'h0000_0000;
            endcase
        end
    endfunction

    assign w_elementary_angle = elementary_angle(STAGE);
    assign w_x_operand_b = i_angle[31] ? w_y_shifted : ~w_y_shifted;
    assign w_y_operand_b = i_angle[31] ? ~w_x_shifted : w_x_shifted;
    assign w_angle_operand_b = i_angle[31] ? w_elementary_angle
                                            : ~w_elementary_angle;

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_x (
        .a(i_x),
        .shift_direction(1'b1),
        .shift_amount(SHIFT_AMOUNT),
        .shift_type(2'b01),
        .c(w_x_shifted)
    );

    shift_rotate #(.D(D), .S(SHIFT_WIDTH)) u_shift_y (
        .a(i_y),
        .shift_direction(1'b1),
        .shift_amount(SHIFT_AMOUNT),
        .shift_type(2'b01),
        .c(w_y_shifted)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_update_x (
        .a(i_x),
        .b(w_x_operand_b),
        .ci(~i_angle[31]),
        .signed_unsigned(1'b1),
        .c(o_x),
        .co(w_unused_x_overflow)
    );

    add #(.D(D), .TOP("ripple_carry_add")) u_update_y (
        .a(i_y),
        .b(w_y_operand_b),
        .ci(i_angle[31]),
        .signed_unsigned(1'b1),
        .c(o_y),
        .co(w_unused_y_overflow)
    );

    add #(.D(32), .TOP("ripple_carry_add")) u_update_angle (
        .a(i_angle),
        .b(w_angle_operand_b),
        .ci(~i_angle[31]),
        .signed_unsigned(1'b1),
        .c(o_angle),
        .co(w_unused_angle_overflow)
    );
endmodule

`default_nettype wire