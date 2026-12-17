// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Module:   fp_sqrt
// Purpose:  IEEE 754 single-precision square root for the MIPS32 CP1 SQRT.S
//           instruction, correctly rounded in the mode rm (FCSR.RM).
//
// Algorithm:
//   1. Normalise the significand so its leading 1 is at bit 23 (a denormal operand
//      shifts left by its leading-zero count and lowers the exponent to match).
//   2. Make the unbiased exponent u even: for odd u the radicand is shifted left one
//      place. The radicand rad (25 bits) is then a value in [1, 4) and the result
//      exponent is u / 2.
//   3. Restoring bit-by-bit square root of {rad, 27'b0}: 26 root bits (the 24 kept
//      bits, a guard bit and a round bit) with the leading 1 at bit 25, and a remainder
//      that is non-zero when the root is not exact (it joins the sticky bit).
//   4. Round in rm (RN ties to even; a square root never lies exactly halfway). A carry
//      out of the fraction bumps the exponent. The result of a positive finite operand
//      is always a normal number: no overflow or underflow is possible.
//   Output is produced combinationally; coprocessor_1 issues SQRT.S as an arithmetic op,
//   held in EX for FPU_LATENCY cycles so the multicycle path absorbs the timing.
//
// Special cases:
//   * +0 -> +0, -0 -> -0
//   * +Inf -> +Inf
//   * NaNs are legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a signalling
//     NaN. A quiet NaN passes through unchanged; a signalling one gives the default
//     NaN (0x7FBFFFFF) and Invalid
//   * x < 0 (including -Inf and negative denormals) -> the default NaN, Invalid
//
// Flags: invalid as above; inexact when the root is not exact (never with invalid).
// tools/fp_unary_model.py models this datapath bit for bit and checks it against an
// exact reference in all four rounding modes (BUG-066).
//---------------------------------------------------------------------------------------
`default_nettype none
module fp_sqrt
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int D = 32                // Data width (IEEE 754 single precision = 32)
)  (//----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [D-1:0] a,             // Operand (IEEE 754 single)
    input  wire  [1:0]   rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    output logic [D-1:0] result,        // sqrt(a) (IEEE 754 single)
    output logic         invalid,       // Invalid-operation exception flag
    output logic         inexact        // Inexact exception flag
);

    //-----------------------------------------------------------------------------------
    // IEEE 754 single-precision field extraction
    //-----------------------------------------------------------------------------------
    localparam logic [D-1:0] DNAN    = 32'h7FBF_FFFF;  // legacy MIPS default NaN
    localparam logic [D-1:0] POS_INF = 32'h7F80_0000;

    wire        a_sign  = a[31];
    wire [7:0]  a_exp   = a[30:23];
    wire [22:0] a_frac  = a[22:0];

    wire a_is_zero    = (a_exp == 8'h00) && (a_frac == 23'h0);
    wire a_is_inf     = (a_exp == 8'hFF) && (a_frac == 23'h0);
    wire a_is_nan     = (a_exp == 8'hFF) && (a_frac != 23'h0);
    wire a_is_snan    = a_is_nan && a_frac[22];       // legacy MIPS: bit 22 set

    //-----------------------------------------------------------------------------------
    // 1. Normalise. A denormal has no implicit 1 and exponent 1.
    //-----------------------------------------------------------------------------------
    wire [23:0] sig = {(a_exp != 8'h00), a_frac};
    wire [7:0]  ee  = (a_exp == 8'h00) ? 8'd1 : a_exp;

    logic [4:0] lz;                             // leading zeros of sig (0 for a normal)
    always_comb begin : LEADING_ZEROS
        lz = 5'd0;
        for (int i = 0; i < 24; i++)
            if (sig[i]) lz = 5'(23 - i);        // the highest set bit wins
    end : LEADING_ZEROS

    wire        [23:0] n = sig << lz;           // leading 1 at bit 23
    wire signed [9:0]  u = $signed({2'b00, ee}) - $signed({5'b00000, lz}) - 10'sd127;

    //-----------------------------------------------------------------------------------
    // 2. Even exponent: radicand in [1, 4), result exponent u / 2
    //-----------------------------------------------------------------------------------
    wire               odd = u[0];
    wire        [24:0] rad = odd ? {n, 1'b0} : {1'b0, n};
    wire signed [9:0]  ue  = (u - $signed({9'd0, odd})) >>> 1;

    //-----------------------------------------------------------------------------------
    // 3. Restoring square root: 26 root bits of a 52-bit radicand, and whether the
    //    remainder is non-zero. Returns {root[25:0], remainder_nonzero}.
    //-----------------------------------------------------------------------------------
    function automatic logic [26:0] sqrt26(input logic [51:0] x);
        logic [25:0] q;
        logic [28:0] rem;                       // < 2^28 at every step
        logic [28:0] trial;
        q   = '0;
        rem = '0;
        for (int i = 25; i >= 0; i--) begin
            rem   = {rem[26:0], x[2*i +: 2]};
            trial = {1'b0, q, 2'b01};
            if (rem >= trial) begin
                rem = rem - trial;
                q   = {q[24:0], 1'b1};
            end else begin
                q   = {q[24:0], 1'b0};
            end
        end
        return {q, (rem != '0)};
    endfunction

    wire [26:0] root   = sqrt26({rad, 27'h0});
    wire [23:0] sig24  = root[26:3];            // kept bits, leading 1 at bit 23
    wire        g      = root[2];               // guard
    wire        st     = root[1] | root[0];     // round bit and remainder: sticky

    //-----------------------------------------------------------------------------------
    // 4. Round (the result is positive)
    //-----------------------------------------------------------------------------------
    logic inc;
    always_comb begin : ROUND
        unique case (rm)
            2'd0:    inc = g & (st | sig24[0]); // nearest, ties to even
            2'd1:    inc = 1'b0;                // toward zero
            2'd2:    inc = g | st;              // toward +inf
            default: inc = 1'b0;                // toward -inf
        endcase
    end : ROUND

    wire [8:0]  eb     = 9'(ue + 10'sd127);     // 52 .. 190
    wire [30:0] mag     = {eb[7:0], sig24[22:0]} + 31'(inc);

    //-----------------------------------------------------------------------------------
    // Special-case dispatch.
    //-----------------------------------------------------------------------------------
    always_comb begin
        invalid = 1'b0;
        inexact = 1'b0;
        if (a_is_nan) begin
            result  = a_is_snan ? DNAN : a;   // a quiet NaN passes through
            invalid = a_is_snan;              // a signalling NaN raises Invalid
        end else if (a_is_zero) begin
            result  = a;                  // +0 or -0
        end else if (a_sign) begin
            // Any non-zero negative (including -Inf): Invalid -> qNaN
            result  = DNAN;
            invalid = 1'b1;
        end else if (a_is_inf) begin
            result  = POS_INF;
        end else begin
            result  = {1'b0, mag};        // normal or denormal operand
            inexact = g | st;
        end
    end

endmodule : fp_sqrt
`default_nettype wire
