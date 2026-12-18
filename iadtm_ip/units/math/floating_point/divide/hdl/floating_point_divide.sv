//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_divide
// Modeling:     Combinational ((P + 4)-step restoring significand divide)
// Description:  IEEE 754 binary32 or binary64 (D = 32 or 64) floating-point divider, correctly rounded in
//               the four IEEE rounding modes (BUG-066).
//
//               Algorithm:
//                 1. Extract sign, exponent and significand; a denormal has no implicit
//                    1 and exponent 1. Classify NaN, inf and zero.
//                 2. Normalise both significands so their leading 1 is at bit P - 1 (P = 24 or 53),
//                    lowering the exponents by the shift (denormal operands).
//                 3. Divide {sig_a, P + 3 zero bits} by sig_b: a (P + 4)-step restoring
//                    recurrence on a (P + 1)-bit partial remainder (a 52-bit fixed_point_divide
//                    before 2026-12-01, 3.7x the logic). The quotient lies in
//                    (2^(P+2), 2^(P+4)) and the remainder is the sticky.
//                 4. A quotient of 2^27 or more drops its LSB into the sticky bit;
//                    otherwise the exponent is one lower. Biased exponent:
//                    (exp_a - shift_a) - (exp_b - shift_b) + bias (127 or 1023), any value.
//                 5. fp_round: round to P bits in mode rm, with denormal results,
//                    overflow to inf or the largest finite value, and the flags.
//
//               Exceptions: invalid for a signalling NaN operand, 0/0 or inf/inf;
//               div_by_zero for a finite non-zero dividend over zero (the result is
//               inf); overflow, underflow and inexact from fp_round.
//               NaNs follow legacy MIPS (FIR.Has2008 = 0): the fraction's top bit (22, or 51 for binary64) set marks a
//               signalling NaN, clear a quiet one. A signalling NaN operand or an
//               invalid operation (0/0, inf/inf) gives the default NaN (0x7FBFFFFF; 0x7FF7FFFFFFFFFFFF for binary64) and invalid; a
//               quiet NaN operand passes through unchanged and raises nothing (a's if
//               both are quiet).
//
// Parameters:
//   D — Operand and result width in bits (32 for binary32, 64 for binary64).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_divide
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (32: binary32, 64: binary64)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [1:0]    rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0]  a,             // Dividend  (IEEE 754)
    input  wire [D-1:0]  b,             // Divisor   (IEEE 754)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 quotient
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid,       // Invalid / NaN exception flag
    output wire          div_by_zero,   // Divide-by-zero exception flag
    output wire          inexact        // Inexact: the rounded result differs from the exact one
);

    // ceil(log2(value)) for the widths below. XST 14.7 (the ML505 build) has no
    // $clog2; this is math_common_pkg::clog2's loop, kept local so this unit's file
    // lists need no package.
    function automatic integer fp_clog2(input integer value);
        integer i, temp;
        begin
            temp = 1;
            fp_clog2 = 0;
            for (i = 0; i < 32; i = i + 1)
                if (temp < value) begin
                    temp = temp * 2;
                    fp_clog2 = fp_clog2 + 1;
                end
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Format (D = 32: binary32, D = 64: binary64)
    //-----------------------------------------------------------------------------------
    localparam int EW    = (D == 64) ? 11 : 8;          // exponent field width
    localparam int MW    = D - 1 - EW;                  // fraction field width
    localparam int P     = MW + 1;                      // significand bits
    localparam int BIAS  = (1 << (EW - 1)) - 1;         // exponent bias
    localparam int EMAX  = (1 << EW) - 1;               // all-ones exponent (inf, NaN)
    localparam int XW    = EW + 5;                      // signed working exponent width
    localparam int RW    = P + 3;                       // significand, guard, round
    localparam int SW    = fp_clog2(RW);                // shift-amount width
    localparam logic [D-1:0] DEFAULT_NAN = {1'b0, {EW{1'b1}}, 1'b0, {(MW-1){1'b1}}};

    //-----------------------------------------------------------------------------------
    // fp_round — rounding stage (BUG-066). The same function is in
    // floating_point_add_subtract, floating_point_multiply and floating_point_divide:
    // keep the three in step.
    //
    //   mant  : RW bits with the leading 1 at the top: P significant bits, guard, round
    //   sticky: OR of every bit below mant
    //   e     : biased exponent of mant's top bit, any value (below 1 gives a denormal)
    //   rm    : FCSR.RM: 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf
    //
    //   Returns {inexact, underflow, overflow, result[D-1:0]}. Overflow: the result
    //   rounded with unbounded exponent is 2^(BIAS+1) or more; it becomes inf, or the
    //   largest finite value when the mode rounds toward zero for that sign. Underflow:
    //   tiny before rounding (e < 1) and inexact.
    //-----------------------------------------------------------------------------------
    function automatic logic [D+2:0] fp_round(
        input logic                 sign,
        input logic signed [XW-1:0] e,
        input logic        [RW-1:0] mant,
        input logic                 sticky,
        input logic        [1:0]    rm
    );
        logic        [RW-1:0] m;
        logic                 st;
        logic        [EW-1:0] exp_field;
        logic signed [XW-1:0] sh;
        logic                 g;
        logic                 rs;
        logic                 inexact;
        logic                 inc;
        logic        [D-1:0]  packed_r;
        logic                 ovf;
        logic                 to_inf;
        logic        [D-1:0]  res;
        m  = mant;
        st = sticky;
        if (e < XW'(1)) begin
            // Denormal: shift right by 1 - e, into the sticky bit
            sh = XW'(1) - e;
            if (sh >= XW'(RW)) begin
                st = st | (|m);
                m  = '0;
            end else begin
                st = st | (|(m & ~({RW{1'b1}} << sh[SW-1:0])));
                m  = m >> sh[SW-1:0];
            end
            exp_field = '0;
        end else begin
            exp_field = (e > XW'(EMAX - 1)) ? EW'(EMAX) : e[EW-1:0];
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
        // exponent, and a denormal that rounds up to the smallest normal becomes
        // exponent 1
        packed_r = {1'b0, exp_field, m[RW-2:3]} + D'(inc);
        ovf      = (e > XW'(EMAX - 1)) || (packed_r[D-2:MW] == {EW{1'b1}});
        to_inf   = (rm == 2'd0) || ((rm == 2'd2) && !sign) || ((rm == 2'd3) && sign);
        if (ovf)
            res = to_inf ? {sign, {EW{1'b1}}, {MW{1'b0}}}
                         : {sign, {(EW-1){1'b1}}, 1'b0, {MW{1'b1}}};
        else
            res = {sign, packed_r[D-2:0]};
        return {inexact | ovf, (e < XW'(1)) & inexact, ovf, res};
    endfunction : fp_round

    //-----------------------------------------------------------------------------------
    // Field extraction and classification
    //-----------------------------------------------------------------------------------
    wire          sign_a = a[D-1];
    wire          sign_b = b[D-1];
    wire [EW-1:0] exp_a  = a[D-2:MW];
    wire [EW-1:0] exp_b  = b[D-2:MW];
    wire [MW-1:0] man_a  = a[MW-1:0];
    wire [MW-1:0] man_b  = b[MW-1:0];

    wire nan_a  = (exp_a == EW'(EMAX)) && (man_a != '0);
    wire nan_b  = (exp_b == EW'(EMAX)) && (man_b != '0);
    wire inf_a  = (exp_a == EW'(EMAX)) && (man_a == '0);
    wire inf_b  = (exp_b == EW'(EMAX)) && (man_b == '0);
    wire zero_a = (a[D-2:0] == '0);
    wire zero_b = (b[D-2:0] == '0);

    // NaNs, legacy MIPS: the fraction's top bit set = signalling
    wire snan_a = nan_a & man_a[MW-1];
    wire snan_b = nan_b & man_b[MW-1];
    wire any_nan = nan_a | nan_b;
    wire is_invalid  = snan_a | snan_b | (~any_nan & ((inf_a & inf_b) | (zero_a & zero_b)));
    wire is_nan_r    = any_nan | is_invalid;            // the result is a NaN
    wire is_div_zero = zero_b & ~zero_a & ~is_nan_r & ~inf_a;
    wire is_inf      = ((inf_a & ~is_nan_r) | is_div_zero);
    wire is_zero_r   = ((zero_a | inf_b) & ~is_nan_r & ~is_inf);
    wire sign_res    = sign_a ^ sign_b;

    // A denormal has exponent 1 and no implicit 1
    wire [EW-1:0] eexp_a = (exp_a == '0) ? EW'(1) : exp_a;
    wire [EW-1:0] eexp_b = (exp_b == '0) ? EW'(1) : exp_b;
    wire [P-1:0]  sig_a  = {(exp_a != '0), man_a};
    wire [P-1:0]  sig_b  = {(exp_b != '0), man_b};

    //-----------------------------------------------------------------------------------
    // Normalise the significands (leading 1 to bit P-1)
    //-----------------------------------------------------------------------------------
    localparam int LW = fp_clog2(P + 1);
    logic [LW-1:0] lz_a;
    logic [LW-1:0] lz_b;
    logic [P-1:0]  nsig_a;
    logic [P-1:0]  nsig_b;
    always_comb begin : NORM_IN
        lz_a = LW'(P);
        lz_b = LW'(P);
        for (int i = 0; i <= P - 1; i++) begin
            if (sig_a[i]) lz_a = LW'(P - 1 - i);
            if (sig_b[i]) lz_b = LW'(P - 1 - i);
        end
        nsig_a = sig_a << lz_a;
        nsig_b = sig_b << lz_b;
    end : NORM_IN

    //-----------------------------------------------------------------------------------
    // Significand quotient: {nsig_a, (P+3)'b0} / nsig_b, in (2^(P+2), 2^(P+4))
    //   Both significands are normalised to [2^(P-1), 2^P), so the quotient has P+4
    //   bits and the partial remainder stays below 2 * nsig_b < 2^(P+1). A (P+4)-step
    //   restoring recurrence on a (P+1)-bit remainder gives the same quotient and
    //   remainder as a full divide of {nsig_a, (P+3)'b0} by nsig_b: for binary32, 2,106
    //   LEs for the unit on a Cyclone IV GX, against 7,825 with the 52-bit
    //   fixed_point_divide it replaced.
    //-----------------------------------------------------------------------------------
    logic [P+3:0] quotient_raw;
    logic [P:0]   remainder_raw;
    always_comb begin : SIG_DIV
        logic [P:0]   r;
        logic [P+1:0] diff;
        r = {1'b0, nsig_a};
        for (int i = P + 3; i >= 0; i--) begin
            diff = {1'b0, r} - {2'b00, nsig_b};
            quotient_raw[i] = ~diff[P+1];                // r >= nsig_b
            if (!diff[P+1]) r = diff[P:0];
            if (i != 0)     r = {r[P-1:0], 1'b0};       // next quotient bit
        end
        remainder_raw = r;
    end : SIG_DIV

    //-----------------------------------------------------------------------------------
    // Round
    //-----------------------------------------------------------------------------------
    wire [P+3:0] q       = quotient_raw;
    wire         rem_nz  = |remainder_raw;
    logic signed [XW-1:0] e_norm;
    logic [RW-1:0]        mant;
    logic                 sticky;
    logic [D+2:0]         rnd;
    always_comb begin : ROUND
        e_norm = (XW'(eexp_a) - XW'(lz_a)) - (XW'(eexp_b) - XW'(lz_b)) + XW'(BIAS);
        if (q[P+3]) begin
            mant   = q[P+3:1];
            sticky = q[0] | rem_nz;
        end else begin
            mant   = q[P+2:0];
            sticky = rem_nz;
            e_norm = e_norm - XW'(1);
        end
        rnd = fp_round(sign_res, e_norm, mant, sticky, rm);
    end : ROUND

    //-----------------------------------------------------------------------------------
    // Output mux (special cases first)
    //-----------------------------------------------------------------------------------
    wire normal = ~is_nan_r & ~is_inf & ~is_zero_r;
    assign result      = is_invalid ? DEFAULT_NAN                         :
                         nan_a      ? a                                   :  // quiet NaN through
                         nan_b      ? b                                   :
                         is_inf     ? {sign_res, {EW{1'b1}}, {MW{1'b0}}}  :
                         is_zero_r  ? {sign_res, {(D-1){1'b0}}}           :
                                      rnd[D-1:0];
    assign overflow    = normal & rnd[D];
    assign underflow   = normal & rnd[D+1];
    assign invalid     = is_invalid;
    assign div_by_zero = is_div_zero;
    assign inexact     = normal & rnd[D+2];

endmodule : floating_point_divide
`default_nettype wire
