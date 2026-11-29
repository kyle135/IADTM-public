//---------------------------------------------------------------------------------------
// Module:   fp_convert
// Purpose:  Single-precision <-> word conversions for the MIPS32 CP1 CVT.W.S and
//           CVT.S.W instructions.
//
//   * CVT.W.S - IEEE 754 single -> signed int32, round-toward-zero, saturating on
//     overflow, NaN and infinity (0x7FFF_FFFF, or 0x8000_0000 for a large negative
//     value) with Invalid raised, per MIPS32 PRA Volume II (CVT.W).
//   * CVT.S.W - signed int32 -> IEEE 754 single, round-toward-zero. A priority
//     encoder over the magnitude finds the leading bit.
//
// Output is combinational. coprocessor_1 issues both as arithmetic ops, so they are
// held in EX for FPU_LATENCY cycles like ADD.S (BUG-060): the negate, leading-one
// search and shift are about 58.6 ns on an EP4CGX75 -7. Board constraints give
// paths through this instance the same multicycle allowance as u_floating_point
// and u_fp_sqrt.
//---------------------------------------------------------------------------------------
`default_nettype none
module fp_convert
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int D = 32                // Data width (IEEE 754 single precision = 32)
)  (//----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [D-1:0] a,             // Operand: single (CVT.W.S) or word (CVT.S.W)
    output logic [D-1:0] ws_result,     // CVT.W.S result (signed int32)
    output logic         ws_invalid,    // CVT.W.S Invalid (NaN, infinity or out of range)
    output logic [D-1:0] sw_result      // CVT.S.W result (IEEE 754 single)
);

    //-----------------------------------------------------------------------------------
    // CVT.W.S: float -> signed 32-bit integer (round-to-zero with saturation).
    //-----------------------------------------------------------------------------------
    always_comb begin : cvt_ws_eval
        automatic logic        s    = a[31];
        automatic logic [7:0]  e    = a[30:23];
        automatic logic [22:0] f    = a[22:0];
        automatic logic        nan  = (e == 8'hFF) && (f != 23'h0);
        automatic logic        inf  = (e == 8'hFF) && (f == 23'h0);
        automatic logic        zero = (e == 8'h00);                       // includes subnormals -> 0
        automatic logic signed [9:0] e_unb = $signed({2'b00, e}) - 10'sd127;
        automatic logic [55:0] mant_full   = {1'b1, f, 32'h0}; // bit 55 = implicit 1, padded
        automatic logic [55:0] mant_shft;
        automatic logic [31:0] mag_u;
        ws_invalid = 1'b0;
        if (nan || inf) begin
            ws_result  = 32'h7FFF_FFFF;                                   // MIPS "indeterminate" pattern
            ws_invalid = 1'b1;
        end else if (zero) begin
            ws_result  = 32'h0;
        end else if (e_unb < 0) begin
            ws_result  = 32'h0;                                           // |x| < 1 -> 0
        end else if (e_unb > 30) begin
            // Magnitude doesn't fit in 31 unsigned bits -> saturate.
            ws_result  = s ? 32'h8000_0000 : 32'h7FFF_FFFF;
            ws_invalid = 1'b1;
        end else begin
            // Shift right so the implicit '1' (bit 55) lands at bit e_unb: the
            // integer part, with the fraction bits shifted out (round toward zero).
            // (Before BUG-060 it landed at bit 23 + e_unb, 2^23 times too large.)
            mant_shft = mant_full >> (6'd55 - e_unb[5:0]);
            mag_u     = mant_shft[31:0];
            ws_result = s ? -$signed(mag_u) : $signed(mag_u);
        end
    end : cvt_ws_eval

    //-----------------------------------------------------------------------------------
    // CVT.S.W: signed 32-bit integer -> IEEE 754 single (round-to-zero).
    //-----------------------------------------------------------------------------------
    always_comb begin : cvt_sw_eval
        automatic logic [31:0] x_abs;
        automatic logic        sign;
        automatic logic [5:0]  msb_pos;       // 0..31
        automatic logic [22:0] frac;
        automatic logic [7:0]  exp_biased;
        automatic logic [54:0] shifted;
        sign  = a[31];
        x_abs = sign ? (~a + 32'd1) : a;
        if (x_abs == 32'h0) begin
            sw_result = 32'h0;
        end else begin
            // Locate the most-significant set bit of x_abs in [0, 31].
            msb_pos = 6'd0;
            for (int i = 31; i >= 0; i = i - 1)
                if ((x_abs[i] == 1'b1) && (msb_pos == 6'd0))
                    msb_pos = 6'(i);
            // Normalize: left-shift x_abs so bit 30 holds the implicit '1';
            // the next 23 bits supply the fraction. Round-to-zero truncates.
            shifted    = {x_abs, 23'h0} << (6'd31 - msb_pos);
            frac       = shifted[53:31];
            exp_biased = 8'(127 + msb_pos);
            sw_result  = {sign, exp_biased, frac};
        end
    end : cvt_sw_eval

endmodule : fp_convert
`default_nettype wire
