//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_divide
// Modeling:     Combinational (28-step restoring significand divide)
// Description:  IEEE 754 single-precision floating-point divider, correctly rounded in
//               the four IEEE rounding modes (BUG-066).
//
//               Algorithm:
//                 1. Extract sign, exponent and significand; a denormal has no implicit
//                    1 and exponent 1. Classify NaN, inf and zero.
//                 2. Normalise both significands so their leading 1 is at bit 23,
//                    lowering the exponents by the shift (denormal operands).
//                 3. Divide {sig_a, 27 zero bits} by sig_b: a 28-step restoring
//                    recurrence on a 25-bit partial remainder (a 52-bit fixed_point_divide
//                    before 2026-12-01, 3.7x the logic). The quotient lies in
//                    (2^26, 2^28) and the remainder is the sticky.
//                 4. A quotient of 2^27 or more drops its LSB into the sticky bit;
//                    otherwise the exponent is one lower. Biased exponent:
//                    (exp_a - shift_a) - (exp_b - shift_b) + 127, any value.
//                 5. fp_round: round to 24 bits in mode rm, with denormal results,
//                    overflow to inf or the largest finite value, and the flags.
//
//               Exceptions: invalid for a signalling NaN operand, 0/0 or inf/inf;
//               div_by_zero for a finite non-zero dividend over zero (the result is
//               inf); overflow, underflow and inexact from fp_round.
//               NaNs follow legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a
//               signalling NaN, clear a quiet one. A signalling NaN operand or an
//               invalid operation (0/0, inf/inf) gives the default NaN 0x7FBFFFFF and invalid; a
//               quiet NaN operand passes through unchanged and raises nothing (a's if
//               both are quiet).
//
// Parameters:
//   D — Operand and result width in bits (must be 32 for IEEE 754 SP).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_divide
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [1:0]    rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0]  a,             // Dividend  (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Divisor   (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP quotient
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid,       // Invalid / NaN exception flag
    output wire          div_by_zero,   // Divide-by-zero exception flag
    output wire          inexact        // Inexact: the rounded result differs from the exact one
);

    //-----------------------------------------------------------------------------------
    // fp_round — rounding stage (BUG-066). The same function is in
    // floating_point_add_subtract, floating_point_multiply and floating_point_divide:
    // keep the three in step.
    //
    //   mant  : 27 bits with the leading 1 at bit 26: 24 significant bits, guard, round
    //   sticky: OR of every bit below mant
    //   e     : biased exponent of mant[26], any value (below 1 gives a denormal)
    //   rm    : FCSR.RM: 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf
    //
    //   Returns {inexact, underflow, overflow, result[31:0]}. Overflow: the result rounded
    //   with unbounded exponent is 2^128 or more; it becomes inf, or the largest finite
    //   value when the mode rounds toward zero for that sign. Underflow: tiny before
    //   rounding (e < 1) and inexact.
    //-----------------------------------------------------------------------------------
    function automatic logic [34:0] fp_round(
        input logic               sign,
        input logic signed [10:0] e,
        input logic        [26:0] mant,
        input logic               sticky,
        input logic        [1:0]  rm
    );
        logic        [26:0] m;
        logic               st;
        logic        [7:0]  exp_field;
        logic signed [10:0] sh;
        logic               g;
        logic               rs;
        logic               inexact;
        logic               inc;
        logic        [31:0] packed_r;
        logic               ovf;
        logic               to_inf;
        logic        [31:0] res;
        m  = mant;
        st = sticky;
        if (e < 11'sd1) begin
            // Denormal: shift right by 1 - e, into the sticky bit
            sh = 11'sd1 - e;
            if (sh >= 11'sd27) begin
                st = st | (|m);
                m  = '0;
            end else begin
                st = st | (|(m & ~(27'h7FF_FFFF << sh[4:0])));
                m  = m >> sh[4:0];
            end
            exp_field = 8'd0;
        end else begin
            exp_field = (e > 11'sd254) ? 8'd255 : e[7:0];
        end
        g       = m[2];
        rs      = m[1] | m[0] | st;
        inexact = g | rs;
        case (rm)
            2'd0:    inc = g & (rs | m[3]);           // nearest, ties to even
            2'd1:    inc = 1'b0;                      // toward zero
            2'd2:    inc = ~sign & inexact;           // toward +inf
            default: inc =  sign & inexact;           // toward -inf
        endcase
        // {exponent, fraction} + increment: a carry out of the fraction bumps the
        // exponent, and a denormal that rounds up to 2^-126 becomes exponent 1
        packed_r = {1'b0, exp_field, m[25:3]} + 32'(inc);
        ovf      = (e > 11'sd254) || (packed_r[30:23] == 8'hFF);
        to_inf   = (rm == 2'd0) || ((rm == 2'd2) && !sign) || ((rm == 2'd3) && sign);
        if (ovf)
            res = to_inf ? {sign, 8'hFF, 23'h0} : {sign, 8'hFE, 23'h7F_FFFF};
        else
            res = {sign, packed_r[30:0]};
        return {inexact | ovf, (e < 11'sd1) & inexact, ovf, res};
    endfunction : fp_round

    //-----------------------------------------------------------------------------------
    // Field extraction and classification
    //-----------------------------------------------------------------------------------
    wire        sign_a = a[31];
    wire        sign_b = b[31];
    wire [7:0]  exp_a  = a[30:23];
    wire [7:0]  exp_b  = b[30:23];
    wire [22:0] man_a  = a[22:0];
    wire [22:0] man_b  = b[22:0];

    wire nan_a  = (exp_a == 8'hFF) && (man_a != 23'h0);
    wire nan_b  = (exp_b == 8'hFF) && (man_b != 23'h0);
    wire inf_a  = (exp_a == 8'hFF) && (man_a == 23'h0);
    wire inf_b  = (exp_b == 8'hFF) && (man_b == 23'h0);
    wire zero_a = (a[30:0] == 31'h0);
    wire zero_b = (b[30:0] == 31'h0);

    // NaNs, legacy MIPS: fraction bit 22 set = signalling
    wire snan_a = nan_a & man_a[22];
    wire snan_b = nan_b & man_b[22];
    wire any_nan = nan_a | nan_b;
    wire is_invalid  = snan_a | snan_b | (~any_nan & ((inf_a & inf_b) | (zero_a & zero_b)));
    wire is_nan_r    = any_nan | is_invalid;            // the result is a NaN
    wire is_div_zero = zero_b & ~zero_a & ~is_nan_r & ~inf_a;
    wire is_inf      = ((inf_a & ~is_nan_r) | is_div_zero);
    wire is_zero_r   = ((zero_a | inf_b) & ~is_nan_r & ~is_inf);
    wire sign_res    = sign_a ^ sign_b;

    // A denormal has exponent 1 and no implicit 1
    wire [7:0]  eexp_a = (exp_a == 8'h00) ? 8'd1 : exp_a;
    wire [7:0]  eexp_b = (exp_b == 8'h00) ? 8'd1 : exp_b;
    wire [23:0] sig_a  = {(exp_a != 8'h00), man_a};
    wire [23:0] sig_b  = {(exp_b != 8'h00), man_b};

    //-----------------------------------------------------------------------------------
    // Normalise the significands (leading 1 to bit 23)
    //-----------------------------------------------------------------------------------
    logic [4:0]  lz_a;
    logic [4:0]  lz_b;
    logic [23:0] nsig_a;
    logic [23:0] nsig_b;
    always_comb begin : NORM_IN
        lz_a = 5'd24;
        lz_b = 5'd24;
        for (int i = 0; i <= 23; i++) begin
            if (sig_a[i]) lz_a = 5'(23 - i);
            if (sig_b[i]) lz_b = 5'(23 - i);
        end
        nsig_a = sig_a << lz_a;
        nsig_b = sig_b << lz_b;
    end : NORM_IN

    //-----------------------------------------------------------------------------------
    // Significand quotient: {nsig_a, 27'b0} / nsig_b, in (2^26, 2^28)
    //   Both significands are normalised to [2^23, 2^24), so the quotient has 28 bits
    //   and the partial remainder stays below 2 * nsig_b < 2^25. A 28-step restoring
    //   recurrence on a 25-bit remainder gives the same quotient and remainder as a
    //   full 52-bit divide of {nsig_a, 27'b0} by nsig_b: 2,106 LEs for the unit on a
    //   Cyclone IV GX, against 7,825 with the 52-bit fixed_point_divide it replaced.
    //-----------------------------------------------------------------------------------
    logic [27:0] quotient_raw;
    logic [24:0] remainder_raw;
    always_comb begin : SIG_DIV
        logic [24:0] r;
        logic [25:0] diff;
        r = {1'b0, nsig_a};
        for (int i = 27; i >= 0; i--) begin
            diff = {1'b0, r} - {2'b00, nsig_b};
            quotient_raw[i] = ~diff[25];                 // r >= nsig_b
            if (!diff[25]) r = diff[24:0];
            if (i != 0)    r = {r[23:0], 1'b0};          // next quotient bit
        end
        remainder_raw = r;
    end : SIG_DIV

    //-----------------------------------------------------------------------------------
    // Round
    //-----------------------------------------------------------------------------------
    wire [27:0] q       = quotient_raw[27:0];
    wire        rem_nz  = |remainder_raw;
    logic signed [10:0] e_norm;
    logic [26:0]        mant;
    logic               sticky;
    logic [34:0]        rnd;
    always_comb begin : ROUND
        e_norm = (11'(eexp_a) - 11'(lz_a)) - (11'(eexp_b) - 11'(lz_b)) + 11'sd127;
        if (q[27]) begin
            mant   = q[27:1];
            sticky = q[0] | rem_nz;
        end else begin
            mant   = q[26:0];
            sticky = rem_nz;
            e_norm = e_norm - 11'sd1;
        end
        rnd = fp_round(sign_res, e_norm, mant, sticky, rm);
    end : ROUND

    //-----------------------------------------------------------------------------------
    // Output mux (special cases first)
    //-----------------------------------------------------------------------------------
    wire normal = ~is_nan_r & ~is_inf & ~is_zero_r;
    assign result      = is_invalid ? 32'h7FBF_FFFF            :  // default NaN
                         nan_a      ? a                        :  // quiet NaN through
                         nan_b      ? b                        :
                         is_inf     ? {sign_res, 8'hFF, 23'h0} :
                         is_zero_r  ? {sign_res, 31'h0}        :
                                      rnd[31:0];
    assign overflow    = normal & rnd[32];
    assign underflow   = normal & rnd[33];
    assign invalid     = is_invalid;
    assign div_by_zero = is_div_zero;
    assign inexact     = normal & rnd[34];

endmodule : floating_point_divide
`default_nettype wire
