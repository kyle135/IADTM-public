//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_muldiv.sv
//  Module:      mot_68000_muldiv
//  Description:
//      MULU/MULS (16 x 16 -> 32) and DIVU/DIVS (32 / 16 -> 16-bit quotient and 16-bit
//      remainder) for the 68000. A multiply completes the cycle after i_start. A divide
//      runs a restoring division on magnitudes, one quotient bit per cycle (16 cycles),
//      then fixes up signs: the quotient is negative when the operands' signs differ,
//      and the remainder takes the dividend's sign. Overflow -- a quotient that does not
//      fit in 16 bits (unsigned) or in -32768..32767 (signed) -- is detected before the
//      loop and reported at once with the destination left unchanged; the caller
//      handles divide-by-zero (vector 5) and never starts a divide by zero.
//      Flags follow the Programmer's Reference Manual: N and Z from the product or
//      quotient, V set only on divide overflow (N and Z are then left as they were),
//      C always clear, X untouched.
//
//  Date:        2026-09-27
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_muldiv
(   //------------------------------------------//---------------------------------------
    // Clock and reset                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rst_n,                // Active-low reset
    //------------------------------------------//---------------------------------------
    // Operation                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_start,                // One-cycle request
    input  wire  [ 1:0] i_op,                   // 00=MULU, 01=MULS, 10=DIVU, 11=DIVS
    input  wire  [15:0] i_src,                  // Source word (multiplier / divisor)
    input  wire  [31:0] i_dst,                  // Dn (multiplicand in [15:0] / dividend)
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_busy,                 // Operation in progress
    output logic        o_done,                 // One-cycle completion pulse
    output logic [31:0] o_result,               // Product, or {remainder, quotient}
    output logic        o_overflow,             // Divide overflow: o_result not valid
    output logic        o_n,                    // N flag (product / quotient)
    output logic        o_z                     // Z flag (product / quotient)
);

    localparam logic [1:0] OP_MULU = 2'b00, OP_MULS = 2'b01, OP_DIVU = 2'b10, OP_DIVS = 2'b11;

    typedef enum logic [1:0] {IDLE, DIV_LOOP, FINISH} state_t;
    state_t      r_state;
    logic [ 1:0] r_op;
    logic [31:0] r_product;
    logic [16:0] r_rem;                         // Partial remainder (17 bits: may exceed divisor)
    logic [15:0] r_quo;                         // Quotient bits shifted in
    logic [15:0] r_dvs;                         // Divisor magnitude
    logic [ 4:0] r_count;
    logic        r_q_neg;                       // Quotient is negative (signed divide)
    logic        r_r_neg;                       // Remainder is negative (signed divide)

    // Operand magnitudes and the overflow pre-check. With the dividend's high word below
    // the divisor, the magnitude quotient fits in 16 bits, and a 16-step loop suffices.
    logic        w_signed;
    logic        w_dd_neg, w_dv_neg;
    logic [31:0] w_dd_mag;
    logic [15:0] w_dv_mag;
    logic        w_mag_ovf;
    logic [31:0] w_mul_s, w_mul_u;
    logic [16:0] w_rem_shift;
    logic [16:0] w_rem_sub;
    logic [15:0] w_q_signed;
    logic [15:0] w_r_signed;
    logic        w_sign_ovf;

    assign w_signed  = (i_op == OP_DIVS);
    assign w_dd_neg  = w_signed && i_dst[31];
    assign w_dv_neg  = w_signed && i_src[15];
    assign w_dd_mag  = w_dd_neg ? -i_dst : i_dst;
    assign w_dv_mag  = w_dv_neg ? -i_src : i_src;
    assign w_mag_ovf = (w_dd_mag[31:16] >= w_dv_mag);

    assign w_mul_u   = i_dst[15:0] * i_src;
    assign w_mul_s   = $signed(i_dst[15:0]) * $signed(i_src);

    assign w_rem_shift = {r_rem[15:0], r_quo[15]};
    assign w_rem_sub   = w_rem_shift - {1'b0, r_dvs};

    assign w_q_signed  = r_q_neg ? -r_quo : r_quo;
    assign w_r_signed  = r_r_neg ? -r_rem[15:0] : r_rem[15:0];
    // A signed quotient must fit in -32768..32767.
    assign w_sign_ovf  = (r_op == OP_DIVS) && (r_q_neg ? (r_quo > 16'h8000) : r_quo[15]);

    assign o_busy = (r_state != IDLE);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : MULDIV
        if (!i_rst_n) begin
            r_state    <= IDLE;
            r_op       <= OP_MULU;
            r_product  <= 32'd0;
            r_rem      <= 17'd0;
            r_quo      <= 16'd0;
            r_dvs      <= 16'd0;
            r_count    <= 5'd0;
            r_q_neg    <= 1'b0;
            r_r_neg    <= 1'b0;
            o_done     <= 1'b0;
            o_result   <= 32'd0;
            o_overflow <= 1'b0;
            o_n        <= 1'b0;
            o_z        <= 1'b0;
        end else begin
            o_done <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_op <= i_op;
                    if (!i_op[1]) begin                         // multiply: one cycle
                        o_result   <= (i_op == OP_MULS) ? w_mul_s : w_mul_u;
                        o_n        <= (i_op == OP_MULS) ? w_mul_s[31] : w_mul_u[31];
                        o_z        <= ((i_op == OP_MULS) ? w_mul_s : w_mul_u) == 32'd0;
                        o_overflow <= 1'b0;
                        o_done     <= 1'b1;
                    end else if (w_mag_ovf) begin               // quotient can't fit: report now
                        o_overflow <= 1'b1;
                        o_done     <= 1'b1;
                    end else begin
                        r_rem   <= {1'b0, w_dd_mag[31:16]};
                        r_quo   <= w_dd_mag[15:0];
                        r_dvs   <= w_dv_mag;
                        r_q_neg <= w_dd_neg ^ w_dv_neg;
                        r_r_neg <= w_dd_neg;
                        r_count <= 5'd16;
                        r_state <= DIV_LOOP;
                    end
                end
                DIV_LOOP: begin
                    // Restoring division step: shift the next dividend bit in, subtract
                    // the divisor if it fits, and record the quotient bit.
                    if (!w_rem_sub[16]) begin
                        r_rem <= w_rem_sub;
                        r_quo <= {r_quo[14:0], 1'b1};
                    end else begin
                        r_rem <= w_rem_shift;
                        r_quo <= {r_quo[14:0], 1'b0};
                    end
                    r_count <= r_count - 5'd1;
                    if (r_count == 5'd1) r_state <= FINISH;
                end
                FINISH: begin
                    o_overflow <= w_sign_ovf;
                    o_result   <= {w_r_signed, w_q_signed};
                    o_n        <= w_q_signed[15];
                    o_z        <= (w_q_signed == 16'd0);
                    o_done     <= 1'b1;
                    r_state    <= IDLE;
                end
                default: r_state <= IDLE;
            endcase
        end
    end : MULDIV

endmodule : mot_68000_muldiv
`default_nettype wire
