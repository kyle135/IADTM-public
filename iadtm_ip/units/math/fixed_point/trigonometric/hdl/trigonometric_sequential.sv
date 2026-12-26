//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        trigonometric_sequential.sv
// Module:      trigonometric_sequential
// Description: The six functions of trigonometric, one angle at a time over D + F + 35
//              clocks, with the same results bit for bit. trigonometric is one
//              combinational path through four multiplies and a divide; this unit has one
//              pipelined multiply-add and four bit-serial dividers.
//
//              Every step of the two polynomials is x * y + constant, so one
//              fused_multiply_add (PIPELINE = 1) does them all. A round is six clocks and
//              holds a sine step and, one clock behind it, a cosine step:
//
//                round   sine step                 cosine step
//                  0     sq  = r * r               -
//                  1     s   = sq * C7 + C5        c   = sq * C6 + C4
//                  2     s   = sq * s  + C3        c   = sq * c  + C2
//                  3     s   = sq * s  + 1         c   = sq * c  + 1
//                  4     sin = r  * s              cos = +/- c
//
//              The four ratios are then divided together, one quotient bit per clock, on
//              magnitudes.
//
//              i_start is taken while o_busy is low. o_valid is high for one clock when
//              the outputs change; they hold until the next result.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module trigonometric_sequential
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32,                   // Data width in bits
    parameter integer F = 14                    // Fraction bits (1-30, below D)
)
(   //------------------------------------------//---------------------------------------
    // Clock and control                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Start pulse, accepted while idle
    output wire           o_busy,               // Calculation in progress
    output reg            o_valid,              // Result valid pulse
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0]   i_angle,              // Signed radians in [-pi, pi]
    //------------------------------------------//---------------------------------------
    // Results                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [D-1:0]   o_sine,               // Signed sine
    output reg  [D-1:0]   o_cosine,             // Signed cosine
    output reg  [D-1:0]   o_tangent,            // Signed tangent, 0 at a pole
    output reg            o_tangent_undefined,  // Tangent pole
    output reg  [D-1:0]   o_cosecant,           // Signed cosecant, 0 at a pole
    output reg            o_cosecant_undefined, // Cosecant pole
    output reg  [D-1:0]   o_secant,             // Signed secant, 0 at a pole
    output reg            o_secant_undefined,   // Secant pole
    output reg  [D-1:0]   o_cotangent,          // Signed cotangent, 0 at a pole
    output reg            o_cotangent_undefined // Cotangent pole
);

    //-----------------------------------------------------------------------------------
    // Local parameters: the constants of trigonometric
    //-----------------------------------------------------------------------------------
    localparam signed [D-1:0] ONE         = {{(D-1){1'b0}}, 1'b1} << F;
    localparam signed [D-1:0] PI          = 64'sd3373259426 >>> (30-F);
    localparam signed [D-1:0] HALF_PI     = 64'sd1686629713 >>> (30-F);
    localparam signed [D-1:0] NEG_PI      = -PI;
    localparam signed [D-1:0] NEG_HALF_PI = -HALF_PI;
    localparam signed [D-1:0] SIN_C3      = -(ONE / 6);
    localparam signed [D-1:0] SIN_C5      = ONE / 120;
    localparam signed [D-1:0] SIN_C7      = -(ONE / 5040);
    localparam signed [D-1:0] COS_C2      = -(ONE / 2);
    localparam signed [D-1:0] COS_C4      = ONE / 24;
    localparam signed [D-1:0] COS_C6      = -(ONE / 720);
    localparam signed [D-1:0] EPSILON     = 32; // A denominator this near 0 is a pole

    localparam integer        Q           = D + F;            // Dividend and quotient width
    localparam integer        CW          = $clog2(Q);        // Divide counter width
    localparam integer        TANGENT = 0, COSECANT = 1, SECANT = 2, COTANGENT = 3;

    typedef enum logic [2:0] {
        S_IDLE, S_COMPARE, S_REDUCE, S_POLYNOMIAL, S_MAGNITUDE, S_LOAD, S_DIVIDE, S_OUTPUT
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t                 r_state;
    logic [2:0]             r_round;            // 0-4
    logic [2:0]             r_phase;            // 0-5 within a round
    logic [CW-1:0]          r_count;            // Quotient bits still to come after this one

    logic signed [D-1:0]    r_angle;
    logic [D-1:0]           r_pi_minus, r_neg_pi_minus;
    logic                   r_above, r_below;   // Angle beyond +pi/2, -pi/2
    logic [D-1:0]           r_reduced;
    logic                   r_reflect;          // Cosine changes sign

    logic [D-1:0]           r_mul_a, r_mul_b, r_mul_c;
    wire  [2*D-1:0]         w_fma;
    wire  [D-1:0]           w_step = w_fma[F +: D];
    logic [D-1:0]           r_square, r_s, r_c;
    logic signed [D-1:0]    r_sine, r_cosine;

    logic [D-1:0]           r_sine_mag, r_cosine_mag;
    logic                   r_sine_pole, r_cosine_pole;
    logic [3:0][D-1:0]      r_den;              // Denominator magnitudes
    logic [3:0][D-1:0]      r_rem;              // Partial remainders
    logic [3:0][Q-1:0]      r_quo;              // Dividend out at the top, quotient in below
    logic [3:0]             w_negative, w_pole;
    logic [3:0][D-1:0]      w_ratio;

    assign o_busy = (r_state != S_IDLE);

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            o_valid <= 1'b0;
        end
        else begin
            o_valid <= (r_state == S_OUTPUT);
            case (r_state)
                S_IDLE:       if (i_start) r_state <= S_COMPARE;
                S_COMPARE:    r_state <= S_REDUCE;
                S_REDUCE:     r_state <= S_POLYNOMIAL;
                S_POLYNOMIAL: if (r_round == 3'd4 && r_phase == 3'd5) r_state <= S_MAGNITUDE;
                S_MAGNITUDE:  r_state <= S_LOAD;
                S_LOAD:       r_state <= S_DIVIDE;
                S_DIVIDE:     if (r_count == '0) r_state <= S_OUTPUT;
                default:      r_state <= S_IDLE;
            endcase
        end
    end

    always_ff @(posedge i_clk) begin
        if (r_state != S_POLYNOMIAL) begin
            r_round <= 3'd0;
            r_phase <= 3'd0;
        end
        else if (r_phase == 3'd5) begin
            r_round <= r_round + 3'd1;
            r_phase <= 3'd0;
        end
        else begin
            r_phase <= r_phase + 3'd1;
        end
        r_count <= (r_state == S_DIVIDE) ? r_count - CW'(1) : CW'(Q-1);
    end

    //-----------------------------------------------------------------------------------
    // Angle reduction to [-pi/2, pi/2]
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (r_state == S_IDLE) r_angle <= i_angle;
        r_pi_minus     <= PI     - r_angle;
        r_neg_pi_minus <= NEG_PI - r_angle;
        r_above        <= r_angle > HALF_PI;
        r_below        <= r_angle < NEG_HALF_PI;
        if (r_state == S_REDUCE) begin
            r_reduced <= r_above ? r_pi_minus : r_below ? r_neg_pi_minus : r_angle;
            r_reflect <= r_above | r_below;
        end
    end

    //-----------------------------------------------------------------------------------
    // Polynomials: operands at phase 0 (sine) and 1 (cosine), results at phase 4 and 5
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (r_phase == 3'd0) begin
            r_mul_a <= (r_round == 3'd0 || r_round == 3'd4) ? r_reduced : r_square;
            case (r_round)
                3'd0:    begin r_mul_b <= r_reduced; r_mul_c <= '0;     end
                3'd1:    begin r_mul_b <= SIN_C7;    r_mul_c <= SIN_C5; end
                3'd2:    begin r_mul_b <= r_s;       r_mul_c <= SIN_C3; end
                3'd3:    begin r_mul_b <= r_s;       r_mul_c <= ONE;    end
                default: begin r_mul_b <= r_s;       r_mul_c <= '0;     end
            endcase
        end
        else begin
            r_mul_a <= r_square;
            r_mul_b <= (r_round == 3'd1) ? COS_C6 : r_c;
            r_mul_c <= (r_round == 3'd1) ? COS_C4 : (r_round == 3'd2) ? COS_C2 : ONE;
        end
        if (r_state == S_POLYNOMIAL) begin
            if (r_phase == 3'd4) begin
                if (r_round == 3'd0) r_square <= w_step;
                r_s <= w_step;
                if (r_round == 3'd4) r_sine <= w_step;
            end
            if (r_phase == 3'd5 && r_round != 3'd4) r_c <= w_step;
            if (r_round == 3'd4) r_cosine <= r_reflect ? -r_c : r_c;
        end
    end

    // The constant goes in at the product's scale, so taking the product's upper part after
    // the addition gives the same bits as adding after the multiply
    fused_multiply_add
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                 ), // Multiplicand width
        .PIPELINE           ( 1'b1              )) // Three clocks
    u_multiply_add                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clock                                   // Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // System clock
        //-----------------------------------------//------------------------------------
        // Operands                                // Descriptions
        //-----------------------------------------//------------------------------------
        .i_multiplicand     ( r_mul_a           ), // Reduced angle or its square
        .i_multiplier       ( r_mul_b           ), // Polynomial so far
        .i_addend           ( {{D{r_mul_c[D-1]}}, r_mul_c} << F ), // Next coefficient
        .i_signed_unsigned  ( 1'b1              ), // Signed
        //-----------------------------------------//------------------------------------
        // Results                                 // Descriptions
        //-----------------------------------------//------------------------------------
        .o_result           ( w_fma             ), // Double-width sum
        .o_overflow         (                   ));// Unused: wraps like trigonometric

    //-----------------------------------------------------------------------------------
    // Ratios: restoring division of magnitudes, then the sign (truncates toward zero)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (r_state == S_MAGNITUDE) begin
            r_sine_mag    <= r_sine[D-1]   ? -r_sine   : r_sine;
            r_cosine_mag  <= r_cosine[D-1] ? -r_cosine : r_cosine;
            r_sine_pole   <= (r_sine   >= -EPSILON) && (r_sine   <= EPSILON);
            r_cosine_pole <= (r_cosine >= -EPSILON) && (r_cosine <= EPSILON);
        end
        for (int k = 0; k < 4; k++) begin
            if (r_state == S_LOAD) begin
                r_rem[k] <= '0;
                r_den[k] <= (k == TANGENT || k == SECANT) ? r_cosine_mag : r_sine_mag;
                r_quo[k] <= {(k == TANGENT)   ? r_sine_mag   :
                             (k == COTANGENT) ? r_cosine_mag : ONE, {F{1'b0}}};
            end
            else if (r_state == S_DIVIDE) begin
                logic [D:0] shifted;
                logic [D:0] rest;
                shifted  = {r_rem[k], r_quo[k][Q-1]};
                rest     = shifted - {1'b0, r_den[k]};
                r_rem[k] <= rest[D] ? shifted[D-1:0] : rest[D-1:0];
                r_quo[k] <= {r_quo[k][Q-2:0], ~rest[D]};
            end
        end
    end

    assign w_negative = {r_sine[D-1] ^ r_cosine[D-1], r_cosine[D-1],
                         r_sine[D-1],                 r_sine[D-1] ^ r_cosine[D-1]};
    assign w_pole     = {r_sine_pole, r_cosine_pole, r_sine_pole, r_cosine_pole};

    for (genvar gk = 0; gk < 4; gk++) begin : gen_ratio
        assign w_ratio[gk] = w_pole[gk]     ? '0 :
                             w_negative[gk] ? -r_quo[gk][D-1:0] : r_quo[gk][D-1:0];
    end

    //-----------------------------------------------------------------------------------
    // Outputs
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (r_state == S_OUTPUT) begin
            o_sine                <= r_sine;
            o_cosine              <= r_cosine;
            o_tangent             <= w_ratio[TANGENT];
            o_tangent_undefined   <= w_pole[TANGENT];
            o_cosecant            <= w_ratio[COSECANT];
            o_cosecant_undefined  <= w_pole[COSECANT];
            o_secant              <= w_ratio[SECANT];
            o_secant_undefined    <= w_pole[SECANT];
            o_cotangent           <= w_ratio[COTANGENT];
            o_cotangent_undefined <= w_pole[COTANGENT];
        end
    end

endmodule : trigonometric_sequential

`default_nettype wire
