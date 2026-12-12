//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_multiply
// Modeling:     Mixed (fixed_point_multiply for the significand product)
// Description:  IEEE 754 single-precision floating-point multiplier, correctly rounded
//               in the four IEEE rounding modes (BUG-066).
//
//               Algorithm:
//                 1. Extract sign, exponent and significand; a denormal has no implicit
//                    1 and exponent 1. Classify NaN, inf and zero.
//                 2. Multiply the 24-bit significands (fixed_point_multiply, 48 bits).
//                 3. Shift the product left until its leading 1 is at bit 47 (more than
//                    one place only for a denormal operand); bits 47:21 are the 27-bit
//                    significand with guard and round, bits 20:0 the sticky bit.
//                 4. Biased exponent: exp_a + exp_b - 127 + 1 - shift, any value.
//                 5. fp_round: round to 24 bits in mode rm, with denormal results,
//                    overflow to inf or the largest finite value, and the flags.
//
//               Exceptions: invalid for a signalling NaN operand or 0 * inf; overflow,
//               underflow and inexact from fp_round.
//               NaNs follow legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a
//               signalling NaN, clear a quiet one. A signalling NaN operand or an
//               invalid operation (0 * inf) gives the default NaN 0x7FBFFFFF and invalid; a
//               quiet NaN operand passes through unchanged and raises nothing (a's if
//               both are quiet).
//
// Parameters:
//   D — Operand and result width in bits (must be 32 for IEEE 754 SP).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_multiply
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [1:0]    rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0]  a,             // Multiplicand A (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Multiplier   B (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP product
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
    wire is_invalid = snan_a | snan_b | (~any_nan & ((inf_a & zero_b) | (zero_a & inf_b)));
    wire is_nan_r   = any_nan | is_invalid;             // the result is a NaN
    wire is_inf     = (inf_a | inf_b) & ~is_nan_r;
    wire is_zero_r  = (zero_a | zero_b) & ~is_nan_r & ~is_inf;
    wire sign_res   = sign_a ^ sign_b;

    // A denormal has exponent 1 and no implicit 1
    wire [7:0]  eexp_a = (exp_a == 8'h00) ? 8'd1 : exp_a;
    wire [7:0]  eexp_b = (exp_b == 8'h00) ? 8'd1 : exp_b;
    wire [23:0] sig_a  = {(exp_a != 8'h00), man_a};
    wire [23:0] sig_b  = {(exp_b != 8'h00), man_b};

    //-----------------------------------------------------------------------------------
    // Significand product (24 x 24 -> 48 bits)
    //-----------------------------------------------------------------------------------
    wire [47:0] product;
    fixed_point_multiply
    #(  .D               ( 24                ), // 24-bit significands
        .R               ( 48                )) // 48-bit product
    u_sig_mul
    (   .a               ( sig_a             ), // [I][24]  Significand A
        .b               ( sig_b             ), // [I][24]  Significand B
        .signed_unsigned ( 1'b0              ), // [I][1]   Unsigned
        .c               ( product           ));// [O][48]  Product

    //-----------------------------------------------------------------------------------
    // Normalise and round
    //-----------------------------------------------------------------------------------
    logic [5:0]          lz;                         // leading zeros of the product
    logic [47:0]         prod_n;
    logic signed [10:0]  e_norm;
    logic [34:0]         rnd;
    always_comb begin : NORMALISE
        lz = 6'd48;
        for (int i = 0; i <= 47; i++)
            if (product[i]) lz = 6'(47 - i);
        prod_n = product << lz;
        e_norm = 11'(eexp_a) + 11'(eexp_b) - 11'sd126 - 11'(lz);
        rnd    = fp_round(sign_res, e_norm, prod_n[47:21], |prod_n[20:0], rm);
    end : NORMALISE

    //-----------------------------------------------------------------------------------
    // Output mux (special cases first)
    //-----------------------------------------------------------------------------------
    wire normal = ~is_nan_r & ~is_inf & ~is_zero_r;
    assign result    = is_invalid ? 32'h7FBF_FFFF            :  // default NaN
                       nan_a      ? a                        :  // quiet NaN through
                       nan_b      ? b                        :
                       is_inf     ? {sign_res, 8'hFF, 23'h0} :
                       is_zero_r  ? {sign_res, 31'h0}        :
                                    rnd[31:0];
    assign overflow  = normal & rnd[32];
    assign underflow = normal & rnd[33];
    assign invalid   = is_invalid;
    assign inexact   = normal & rnd[34];

endmodule : floating_point_multiply
`default_nettype wire
