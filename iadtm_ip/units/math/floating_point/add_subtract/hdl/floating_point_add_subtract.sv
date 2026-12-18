//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_add_subtract
// Modeling:     Behavioral
// Description:  IEEE 754 binary32 or binary64 (D = 32 or 64) floating-point adder/subtractor, correctly
//               rounded in the four IEEE rounding modes (BUG-066).
//               When subtract=0: result = a + b.
//               When subtract=1: result = a − b.
//
//               Algorithm:
//                 1. Extract sign, exponent and significand; a denormal has no implicit
//                    1 and exponent 1. Classify NaN, inf and zero; B's sign flips for a
//                    subtraction.
//                 2. Order the operands by magnitude ({exponent, fraction}), so an
//                    effective subtraction never borrows and the result takes the larger
//                    operand's sign.
//                 3. Extend both significands by guard, round and sticky bits (P + 3 bits; P = 24 or 53)
//                    and shift the smaller right by the exponent difference; the bits
//                    shifted out are ORed into the sticky bit (bit 0).
//                 4. Add or subtract (P + 4 bits with the carry).
//                 5. An exact zero is +0, or -0 when both operands are -0 or rm is
//                    toward -inf. A carry shifts right by one, keeping the sticky bit;
//                    otherwise shift left until the leading 1 is at bit P + 2 (a left
//                    shift of more than one happens only when nothing was shifted out).
//                 6. fp_round: round to P bits in mode rm, with denormal results,
//                    overflow to inf or the largest finite value, and the flags.
//
//               Exceptions: invalid for a signalling NaN operand or inf - inf; overflow,
//               underflow and inexact from fp_round (underflow: tiny before rounding and
//               inexact).
//               NaNs follow legacy MIPS (FIR.Has2008 = 0): the fraction's top bit (22, or 51 for binary64) set marks a
//               signalling NaN, clear a quiet one. A signalling NaN operand or an
//               invalid operation (inf - inf) gives the default NaN (0x7FBFFFFF; 0x7FF7FFFFFFFFFFFF for binary64) and invalid; a
//               quiet NaN operand passes through unchanged and raises nothing (a's if
//               both are quiet; b as given, its sign not flipped by a subtract).
//
// Parameters:
//   D — Operand and result width in bits (32 for binary32, 64 for binary64).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_add_subtract
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (32: binary32, 64: binary64)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire          subtract,      // 0 = add, 1 = subtract
    input  wire [1:0]    rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0]  a,             // Operand A (IEEE 754)
    input  wire [D-1:0]  b,             // Operand B (IEEE 754)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 result
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid,       // Invalid / NaN exception flag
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
    wire          sign_b = b[D-1] ^ subtract;       // effective sign of B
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
    wire is_invalid = snan_a | snan_b | (~any_nan & inf_a & inf_b & (sign_a ^ sign_b));
    wire is_nan_r   = any_nan | is_invalid;             // the result is a NaN
    wire is_inf     = (inf_a | inf_b) & ~is_nan_r;
    wire inf_sign   = inf_a ? sign_a : sign_b;
    // Sign of an exact zero: the common sign of like-signed operands, else +0, or -0
    // when rounding toward -inf
    wire zero_sign  = (sign_a == sign_b) ? sign_a : (rm == 2'd3);

    //-----------------------------------------------------------------------------------
    // Order by magnitude and align
    //-----------------------------------------------------------------------------------
    wire          a_ge_b   = (a[D-2:0] >= b[D-2:0]);
    wire          sign_l   = a_ge_b ? sign_a : sign_b;
    wire          sign_s   = a_ge_b ? sign_b : sign_a;
    wire [EW-1:0] exp_l    = a_ge_b ? exp_a  : exp_b;
    wire [EW-1:0] exp_s    = a_ge_b ? exp_b  : exp_a;
    wire [MW-1:0] man_l    = a_ge_b ? man_a  : man_b;
    wire [MW-1:0] man_s    = a_ge_b ? man_b  : man_a;
    // A denormal has exponent 1 and no implicit 1
    wire [EW-1:0] eexp_l   = (exp_l == '0) ? EW'(1) : exp_l;
    wire [EW-1:0] eexp_s   = (exp_s == '0) ? EW'(1) : exp_s;
    wire [RW-1:0] big      = {(exp_l != '0), man_l, 3'b000};
    wire [RW-1:0] small_x  = {(exp_s != '0), man_s, 3'b000};
    wire [EW-1:0] d        = eexp_l - eexp_s;
    wire          eff_sub  = sign_l ^ sign_s;

    logic [RW-1:0] small_al;                         // aligned, sticky in bit 0
    always_comb begin : ALIGN
        if (d >= EW'(RW))
            small_al = {{(RW-1){1'b0}}, |small_x};
        else
            small_al = (small_x >> d[SW-1:0]) |
                       {{(RW-1){1'b0}}, |(small_x & ~({RW{1'b1}} << d[SW-1:0]))};
    end : ALIGN

    //-----------------------------------------------------------------------------------
    // Add or subtract, normalise, round
    //-----------------------------------------------------------------------------------
    wire [RW:0] sum = eff_sub ? ({1'b0, big} - {1'b0, small_al})
                              : ({1'b0, big} + {1'b0, small_al});

    logic [SW:0]          lz;                        // leading zeros of sum[RW-1:0]
    logic [RW-1:0]        mant;
    logic signed [XW-1:0] e_norm;
    logic [D+2:0]         rnd;
    always_comb begin : NORMALISE
        lz = (SW+1)'(RW);
        for (int i = 0; i <= RW - 1; i++)
            if (sum[i]) lz = (SW+1)'(RW - 1 - i);
        if (sum[RW]) begin
            mant   = {sum[RW:2], sum[1] | sum[0]};   // shift right 1, keep the sticky
            e_norm = XW'(eexp_l) + XW'(1);
        end else begin
            mant   = sum[RW-1:0] << lz;
            e_norm = XW'(eexp_l) - XW'(lz);
        end
        rnd = fp_round(sign_l, e_norm, mant, 1'b0, rm);
    end : NORMALISE

    wire sum_zero = (sum == '0);

    //-----------------------------------------------------------------------------------
    // Output mux (special cases first)
    //-----------------------------------------------------------------------------------
    wire normal = ~is_nan_r & ~is_inf & ~(zero_a & zero_b) & ~sum_zero;
    assign result    = is_invalid             ? DEFAULT_NAN                       :
                       nan_a                  ? a                                 :  // quiet NaN through
                       nan_b                  ? b                                 :
                       is_inf                 ? {inf_sign, {EW{1'b1}}, {MW{1'b0}}} :
                       (zero_a & zero_b)      ? {zero_sign, {(D-1){1'b0}}}        :
                       sum_zero               ? {zero_sign, {(D-1){1'b0}}}        :
                                                rnd[D-1:0];
    assign overflow  = normal & rnd[D];
    assign underflow = normal & rnd[D+1];
    assign invalid   = is_invalid;
    assign inexact   = normal & rnd[D+2];

endmodule : floating_point_add_subtract
`default_nettype wire
