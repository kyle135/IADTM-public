//---------------------------------------------------------------------------------------
// Module:   fp_sqrt
// Purpose:  IEEE 754 single-precision square root for the MIPS32 CP1 SQRT.S
//           instruction.
//
// Algorithm:
//   Bit-by-bit non-restoring sqrt of the 24-bit mantissa (implicit-1 + 23
//   fraction bits) operating in two padded extra bits per step. Output is
//   produced combinationally; the surrounding coprocessor_1 issues SQRT.S as
//   an arithmetic op that lets the existing FPU_LATENCY window (~25 cycles)
//   absorb the timing.
//
// Special cases handled:
//   * +0   → +0
//   * -0   → -0          (IEEE allows either +0 or -0; we preserve sign)
//   * +Inf → +Inf
//   * -Inf → qNaN, Invalid raised
//   * sNaN/qNaN → qNaN, Invalid raised on sNaN input
//   * x < 0 (and not NaN) → qNaN, Invalid raised
//   * Subnormals → flushed to ±0 (FS-style); no Invalid raised for +sub
//
// Rounding: round-toward-zero (truncation). Round-to-nearest-even is left as
// follow-up work for the broader IEEE 754 rounding overhaul tracked in the
// CP1 Completion Roadmap.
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
    output logic [D-1:0] result,        // sqrt(a) (IEEE 754 single)
    output logic         invalid        // Invalid-operation exception flag
);

    //-----------------------------------------------------------------------------------
    // IEEE 754 single-precision field extraction
    //-----------------------------------------------------------------------------------
    localparam logic [D-1:0] QNAN  = 32'h7FC0_0000;  // canonical quiet NaN
    localparam logic [D-1:0] POS_0 = 32'h0000_0000;
    localparam logic [D-1:0] NEG_0 = 32'h8000_0000;
    localparam logic [D-1:0] POS_INF = 32'h7F80_0000;

    wire        a_sign  = a[31];
    wire [7:0]  a_exp   = a[30:23];
    wire [22:0] a_frac  = a[22:0];

    wire a_is_zero    = (a_exp == 8'h00) && (a_frac == 23'h0);
    wire a_is_inf     = (a_exp == 8'hFF) && (a_frac == 23'h0);
    wire a_is_nan     = (a_exp == 8'hFF) && (a_frac != 23'h0);
    wire a_is_snan    = a_is_nan && (a_frac[22] == 1'b0);
    wire a_is_subnorm = (a_exp == 8'h00) && (a_frac != 23'h0);

    //-----------------------------------------------------------------------------------
    // Significand assembly. Insert the implicit '1' bit, then make the
    // unbiased exponent even by left-shifting the mantissa by one position
    // when E is odd. After this, the 25-bit significand 's' represents
    // s = 1.xxxx × 2^k where k = (E-127)/2 (integer) for the final exponent.
    //-----------------------------------------------------------------------------------
    wire signed [9:0] a_exp_unbiased = $signed({2'b00, a_exp}) - 10'sd127;
    wire        exp_odd              = a_exp_unbiased[0];
    wire [24:0] sig                  = exp_odd ? {1'b0, 1'b1, a_frac, 1'b0}
                                               : {1'b1, a_frac, 1'b0, 1'b0};

    //-----------------------------------------------------------------------------------
    // Bit-by-bit non-restoring sqrt of `sig`.
    //
    // At each step we pad two zero bits onto the bottom of the working
    // remainder, then try to subtract the candidate (q << 2) | 2'b01 from
    // the new remainder. If it fits, the next quotient bit is 1; otherwise
    // it is 0. We extract 24 quotient bits (1 hidden + 23 fraction).
    //-----------------------------------------------------------------------------------
    localparam int Q_BITS = 24;

    function automatic [Q_BITS-1:0] sqrt24(input [49:0] in);
        // 50 = 2 × 25 bits; we walk MSB pair down to LSB pair.
        reg [Q_BITS-1:0] q;
        reg [Q_BITS+1:0] rem;
        reg [Q_BITS+1:0] trial;
        integer          i;
        begin
            q   = '0;
            rem = '0;
            for (i = Q_BITS - 1; i >= 0; i = i - 1) begin
                rem   = {rem[Q_BITS-1:0], in[2*i +: 2]};
                trial = {q,             2'b01};
                if (rem >= trial) begin
                    rem   = rem - trial;
                    q     = {q[Q_BITS-2:0], 1'b1};
                end else begin
                    q     = {q[Q_BITS-2:0], 1'b0};
                end
            end
            sqrt24 = q;
        end
    endfunction

    wire [Q_BITS-1:0] q_full = sqrt24({sig, {25{1'b0}}});

    //-----------------------------------------------------------------------------------
    // Compose the result. q_full = 1.xxxxx in Q1.23 fixed-point; drop the
    // leading 1, take the 23 fraction bits. Final unbiased exponent is the
    // floor((E-127)/2). For exp_odd, we already adjusted by left-shifting,
    // so the divide-by-two on E is integer arithmetic-shift right by 1.
    //-----------------------------------------------------------------------------------
    wire signed [9:0] result_exp_unbiased = a_exp_unbiased >>> 1;
    wire        [8:0] result_exp_biased   = result_exp_unbiased[8:0] + 9'd127;

    wire [D-1:0] result_normal = {1'b0, result_exp_biased[7:0], q_full[22:0]};

    //-----------------------------------------------------------------------------------
    // Special-case dispatch.
    //-----------------------------------------------------------------------------------
    always_comb begin
        invalid = 1'b0;
        if (a_is_nan) begin
            result  = QNAN;
            invalid = a_is_snan;          // signaling NaN raises Invalid
        end else if (a_is_zero) begin
            result  = a_sign ? NEG_0 : POS_0;
        end else if (a_sign) begin
            // Any non-zero negative (including -Inf): Invalid → qNaN
            result  = QNAN;
            invalid = 1'b1;
        end else if (a_is_inf) begin
            result  = POS_INF;
        end else if (a_is_subnorm) begin
            // Flush positive subnormals to +0 (FS-style); follow-up work
            // covers subnormal-preserving sqrt.
            result  = POS_0;
        end else begin
            result  = result_normal;
        end
    end

endmodule : fp_sqrt
`default_nettype wire
