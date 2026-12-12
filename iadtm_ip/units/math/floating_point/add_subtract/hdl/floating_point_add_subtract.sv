//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_add_subtract
// Modeling:     Behavioral
// Description:  IEEE 754 single-precision floating-point adder/subtractor, correctly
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
//                 3. Extend both significands by guard, round and sticky bits (27 bits)
//                    and shift the smaller right by the exponent difference; the bits
//                    shifted out are ORed into the sticky bit (bit 0).
//                 4. Add or subtract (28 bits with the carry).
//                 5. An exact zero is +0, or -0 when both operands are -0 or rm is
//                    toward -inf. A carry shifts right by one, keeping the sticky bit;
//                    otherwise shift left until the leading 1 is at bit 26 (a left
//                    shift of more than one happens only when nothing was shifted out).
//                 6. fp_round: round to 24 bits in mode rm, with denormal results,
//                    overflow to inf or the largest finite value, and the flags.
//
//               Exceptions: invalid for a signalling NaN operand or inf - inf; overflow,
//               underflow and inexact from fp_round (underflow: tiny before rounding and
//               inexact).
//               NaNs follow legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a
//               signalling NaN, clear a quiet one. A signalling NaN operand or an
//               invalid operation (inf - inf) gives the default NaN 0x7FBFFFFF and invalid; a
//               quiet NaN operand passes through unchanged and raises nothing (a's if
//               both are quiet; b as given, its sign not flipped by a subtract).
//
// Parameters:
//   D — Operand and result width in bits (must be 32 for IEEE 754 SP).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_add_subtract
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire          subtract,      // 0 = add, 1 = subtract
    input  wire [1:0]    rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0]  a,             // Operand A (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Operand B (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP result
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid,       // Invalid / NaN exception flag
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
    wire        sign_b = b[31] ^ subtract;          // effective sign of B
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
    wire        a_ge_b   = (a[30:0] >= b[30:0]);
    wire        sign_l   = a_ge_b ? sign_a : sign_b;
    wire        sign_s   = a_ge_b ? sign_b : sign_a;
    wire [7:0]  exp_l    = a_ge_b ? exp_a  : exp_b;
    wire [7:0]  exp_s    = a_ge_b ? exp_b  : exp_a;
    wire [22:0] man_l    = a_ge_b ? man_a  : man_b;
    wire [22:0] man_s    = a_ge_b ? man_b  : man_a;
    // A denormal has exponent 1 and no implicit 1
    wire [7:0]  eexp_l   = (exp_l == 8'h00) ? 8'd1 : exp_l;
    wire [7:0]  eexp_s   = (exp_s == 8'h00) ? 8'd1 : exp_s;
    wire [26:0] big      = {(exp_l != 8'h00), man_l, 3'b000};
    wire [26:0] small_x  = {(exp_s != 8'h00), man_s, 3'b000};
    wire [7:0]  d        = eexp_l - eexp_s;
    wire        eff_sub  = sign_l ^ sign_s;

    logic [26:0] small_al;                           // aligned, sticky in bit 0
    always_comb begin : ALIGN
        if (d >= 8'd27)
            small_al = {26'h0, |small_x};
        else
            small_al = (small_x >> d[4:0]) |
                       {26'h0, |(small_x & ~(27'h7FF_FFFF << d[4:0]))};
    end : ALIGN

    //-----------------------------------------------------------------------------------
    // Add or subtract, normalise, round
    //-----------------------------------------------------------------------------------
    wire [27:0] sum = eff_sub ? ({1'b0, big} - {1'b0, small_al})
                              : ({1'b0, big} + {1'b0, small_al});

    logic [4:0]          lz;                         // leading zeros of sum[26:0]
    logic [26:0]         mant;
    logic signed [10:0]  e_norm;
    logic [34:0]         rnd;
    always_comb begin : NORMALISE
        lz = 5'd27;
        for (int i = 0; i <= 26; i++)
            if (sum[i]) lz = 5'(26 - i);
        if (sum[27]) begin
            mant   = {sum[27:2], sum[1] | sum[0]};   // shift right 1, keep the sticky
            e_norm = 11'(eexp_l) + 11'sd1;
        end else begin
            mant   = sum[26:0] << lz;
            e_norm = 11'(eexp_l) - 11'(lz);
        end
        rnd = fp_round(sign_l, e_norm, mant, 1'b0, rm);
    end : NORMALISE

    wire sum_zero = (sum == 28'h0);

    //-----------------------------------------------------------------------------------
    // Output mux (special cases first)
    //-----------------------------------------------------------------------------------
    wire normal = ~is_nan_r & ~is_inf & ~(zero_a & zero_b) & ~sum_zero;
    assign result    = is_invalid             ? 32'h7FBF_FFFF          :  // default NaN
                       nan_a                  ? a                      :  // quiet NaN through
                       nan_b                  ? b                      :
                       is_inf                 ? {inf_sign, 8'hFF, 23'h0} :
                       (zero_a & zero_b)      ? {zero_sign, 31'h0}     :
                       sum_zero               ? {zero_sign, 31'h0}     :
                                                rnd[31:0];
    assign overflow  = normal & rnd[32];
    assign underflow = normal & rnd[33];
    assign invalid   = is_invalid;
    assign inexact   = normal & rnd[34];

endmodule : floating_point_add_subtract
`default_nettype wire
