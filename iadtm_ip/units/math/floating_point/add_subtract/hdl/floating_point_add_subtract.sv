//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_add_subtract
// Modeling:     Structural
// Description:  IEEE 754 single-precision floating-point adder/subtractor.
//               When subtract=0: result = a + b.
//               When subtract=1: result = a − b.
//
//               This module owns the IEEE 754 field management: sign, exponent,
//               special-case classification, mantissa alignment, normalisation, and
//               result packing.  Integer arithmetic is delegated to the fixed_point
//               library:
//                 • fixed_point_compare      — determine which exponent is larger
//                 • fixed_point_add_subtract — compute exponent difference
//                 • fixed_point_shift_rotate — align the smaller mantissa (right shift)
//                 • fixed_point_add_subtract — add/subtract 26-bit aligned mantissas
//                 • fixed_point_count_leading_zeros — detect normalisation shift amount
//                 • fixed_point_shift_rotate — normalise sum (left shift)
//
//               Algorithm (placeholder — core arithmetic via fixed_point library):
//                 1. Extract sign, biased exponent, mantissa from each operand.
//                 2. Classify: NaN, Inf, zero; compute effective sign of B.
//                 3. Compare magnitudes to identify the larger; compute |exp_diff|.
//                 4. Align the smaller mantissa by right-shifting |exp_diff| positions.
//                 5. Add or subtract 26-bit mantissas (captures carry and borrow).
//                 6. The larger magnitude is the minuend, so a subtraction never borrows;
//                    the result takes its sign, and an exact cancellation gives +0.
//                 7. Count leading zeros of the 26-bit sum for normalisation.
//                 8. Left-shift sum to normalise; adjust exponent accordingly.
//                 9. Round to nearest-even (TODO: improve with guard/round/sticky).
//                10. Select special-case or normal result.
//
// ── Datapath Diagram ─────────────────────────────────────────────────────────────────
//
//   a[31:0] ──► sign_a | exp_a[7:0] | man_a[22:0]
//   b[31:0] ──► sign_b | exp_b[7:0] | man_b[22:0]
//                         │                │
//              ┌───────────▼────────────┐  │
//              │ fixed_point_compare D=8│  │  (identify larger exponent)
//              └───────────┬────────────┘  │
//                   exp_gt (exp_a >= exp_b)│
//                          │               │
//              ┌───────────▼────────────────────────────┐
//              │ fixed_point_add_subtract D=8, subtract=1│  (|exp_a − exp_b|)
//              └───────────┬────────────────────────────┘
//                          │ exp_diff[7:0]
//              ┌───────────▼──────────────────────────────┐
//              │ fixed_point_shift_rotate D=26, right shift│  (align smaller mantissa)
//              └───────────┬──────────────────────────────┘
//                          │ man_small_aligned[25:0]
//              ┌───────────▼───────────────────────────────┐
//              │ fixed_point_add_subtract D=26              │  (add/subtract mantissas)
//              └───────────┬───────────────────────────────┘
//                          │ mantissa_sum[25:0]
//              ┌───────────▼───────────────────────────────┐
//              │ fixed_point_count_leading_zeros D=26       │  (normalisation amount)
//              └───────────┬───────────────────────────────┘
//                          │ sum_lzc[4:0]
//              ┌───────────▼───────────────────────────────┐
//              │ fixed_point_shift_rotate D=26, left shift  │  (normalise)
//              └───────────┬───────────────────────────────┘
//                          │ sum_norm[25:0]
//                    Round, adjust exponent, pack → result
//
// Parameters:
//   D — Operand and result width in bits (must be 32 for IEEE 754 SP).
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module floating_point_add_subtract
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire          subtract,      // 0 = add, 1 = subtract
    input  wire [D-1:0]  a,             // Operand A (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Operand B (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP result
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid        // Invalid / NaN exception flag
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int EXP_W  = 8;          // Exponent field width
    localparam int MAN_W  = 23;         // Mantissa fraction field width
    localparam int MAN26  = 26;         // Extended mantissa width (1 implicit + 23 + 2 spare)
    localparam int SHF_S  = 5;          // Shift-amount width for D=26 (clog2(26)=5)
    localparam int EXP9   = 9;          // 9-bit extended exponent
    localparam int CLZ5   = 5;          // clog2(26) = 5 — leading-zero count width

    //-----------------------------------------------------------------------------------
    // Field Extraction
    //-----------------------------------------------------------------------------------
    wire              sign_a     = a[31];
    wire              sign_b_raw = b[31];
    wire [EXP_W-1:0]  exp_a      = a[30:23];
    wire [EXP_W-1:0]  exp_b      = b[30:23];
    wire [MAN_W-1:0]  man_a      = a[22:0];
    wire [MAN_W-1:0]  man_b      = b[22:0];

    // Effective sign of B: flip when subtracting
    wire sign_b = sign_b_raw ^ subtract;

    //-----------------------------------------------------------------------------------
    // Special-Case Flags
    //-----------------------------------------------------------------------------------
    wire nan_a       = (exp_a == 8'hFF) && (man_a != 23'h0);
    wire nan_b       = (exp_b == 8'hFF) && (man_b != 23'h0);
    wire inf_a       = (exp_a == 8'hFF) && (man_a == 23'h0);
    wire inf_b       = (exp_b == 8'hFF) && (man_b == 23'h0);
    wire zero_a      = (exp_a == 8'h00) && (man_a == 23'h0);
    wire zero_b_mag  = (exp_b == 8'h00) && (man_b == 23'h0);

    // Invalid: NaN, or Inf − Inf (same magnitude, opposite effective signs)
    wire is_invalid    = nan_a | nan_b | (inf_a & inf_b & (sign_a ^ sign_b));
    wire is_inf        = (inf_a | inf_b) & ~is_invalid;
    wire inf_sign      = inf_a ? sign_a : sign_b;
    wire is_zero_both  = zero_a & zero_b_mag;

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_compare (determine larger exponent)
    //
    //   Compares the magnitudes {exponent, fraction}, so the "large" operand is the larger
    //   value and an effective subtraction never borrows. Comparing exponents alone took
    //   the wrong operand when they were equal (1.0 - 1.5 wrapped instead of giving -0.5).
    //-----------------------------------------------------------------------------------
    wire exp_gt, exp_eq, exp_lt;

    fixed_point_compare
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D - 1             )) // 31-bit magnitude {exponent, fraction}
    u_exp_cmp                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( a[D-2:0]          ), // [I][31]  Magnitude of A
        .b              ( b[D-2:0]          ), // [I][31]  Magnitude of B
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .gt             ( exp_gt            ), // [O][1]   |a| > |b|
        .eq             ( exp_eq            ), // [O][1]   |a| == |b|
        .lt             ( exp_lt            ));// [O][1]   |a| < |b|

    //-----------------------------------------------------------------------------------
    // Mux: select large/small exponent and mantissa based on comparison
    //-----------------------------------------------------------------------------------
    wire              exp_a_ge_b   = exp_gt | exp_eq;  // |a| >= |b| (so exp_a >= exp_b too)

    wire [EXP_W-1:0]  exp_large    = exp_a_ge_b ? exp_a    : exp_b;
    wire [EXP_W-1:0]  exp_small    = exp_a_ge_b ? exp_b    : exp_a;
    wire              sign_large   = exp_a_ge_b ? sign_a   : sign_b;
    wire              sign_small   = exp_a_ge_b ? sign_b   : sign_a;

    // 26-bit extended mantissas: {implicit_1, fraction, 2-bit padding}
    wire [MAN26-1:0] man_large_ext = {(exp_large != 8'h00) ? 1'b1 : 1'b0,
                                       exp_a_ge_b ? man_a : man_b, 2'b00};
    wire [MAN26-1:0] man_small_ext = {(exp_small != 8'h00) ? 1'b1 : 1'b0,
                                       exp_a_ge_b ? man_b : man_a, 2'b00};

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_add_subtract (|exp_large − exp_small|)
    //-----------------------------------------------------------------------------------
    wire [EXP_W-1:0] exp_diff_raw;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( EXP_W             )) // 8-bit exponent difference
    u_exp_diff                                 //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( 1'b1              ), // [I][1]   Subtraction (large − small)
        .a              ( exp_large         ), // [I][8]   Larger biased exponent
        .b              ( exp_small         ), // [I][8]   Smaller biased exponent
        .ci             ( 1'b0              ), // [I][1]   No borrow-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( exp_diff_raw      ), // [O][8]   Exponent difference (≥ 0)
        .co             (                   ));// [O][1]   (unused)

    // Cap shift amount at 25 to avoid losing all mantissa bits
    wire [SHF_S-1:0] shift_amt = (exp_diff_raw > 8'd25) ? 5'd25 : exp_diff_raw[4:0];

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_shift_rotate (align smaller mantissa)
    //
    //   Right-logical-shift man_small_ext by shift_amt to align with man_large_ext.
    //   shift_direction=1 (right), shift_type=2'b00 (logical).
    //-----------------------------------------------------------------------------------
    wire [MAN26-1:0] man_small_aligned;

    fixed_point_shift_rotate
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( MAN26             ), // 26-bit extended mantissa
        .S              ( SHF_S             )) // 5-bit shift amount (clog2(26)=5)
    u_align_shift                              //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( man_small_ext     ), // [I][26]  Smaller mantissa to align
        .shift_direction( 1'b1              ), // [I][1]   1 = right shift
        .shift_amount   ( shift_amt         ), // [I][5]   Shift by exponent difference
        .shift_type     ( 2'b00             ), // [I][2]   0 = logical shift
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( man_small_aligned ));// [O][26]  Aligned smaller mantissa

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Determine effective subtract and operand order
    //-----------------------------------------------------------------------------------
    // effective_subtract: true when the two operands have opposite effective signs
    wire eff_sub = sign_large ^ sign_small;

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_add_subtract (add/subtract aligned mantissas)
    //
    //   Operates on 26-bit extended mantissas (carries into bit 25, borrows from bit 0).
    //-----------------------------------------------------------------------------------
    wire [MAN26-1:0] mantissa_sum;
    wire             sum_co;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( MAN26             )) // 26-bit extended mantissa
    u_man_add_sub                              //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( eff_sub           ), // [I][1]   0=add, 1=subtract
        .a              ( man_large_ext     ), // [I][26]  Larger aligned mantissa
        .b              ( man_small_aligned ), // [I][26]  Smaller aligned mantissa
        .ci             ( 1'b0              ), // [I][1]   No carry/borrow-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( mantissa_sum      ), // [O][26]  Mantissa sum/difference
        .co             ( sum_co            ));// [O][1]   Carry-out (add) / borrow (sub)

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_count_leading_zeros (normalisation amount)
    //-----------------------------------------------------------------------------------
    wire [CLZ5-1:0] sum_lzc;

    fixed_point_count_leading_zeros
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( 32                ), // power-of-2 >= MAN26; CLZ needs 2^n
        .C              ( CLZ5              )) // 5-bit count (clog2(32) = 5)
    u_sum_clz                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( {mantissa_sum, 6'b0} ), // [I][32] right-pad MAN26 to power-of-2
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( sum_lzc           ));// [O][5]   Leading-zero count

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_shift_rotate (normalise — left shift)
    //-----------------------------------------------------------------------------------
    wire [MAN26-1:0] sum_norm;

    fixed_point_shift_rotate
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( MAN26             ), // 26-bit mantissa
        .S              ( SHF_S             )) // 5-bit shift amount
    u_norm_shift                               //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( mantissa_sum      ), // [I][26]  Mantissa sum (unnormalised)
        .shift_direction( 1'b0              ), // [I][1]   0 = left shift
        .shift_amount   ( sum_lzc           ), // [I][5]   Shift by LZC to normalise
        .shift_type     ( 2'b00             ), // [I][2]   0 = logical shift
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( sum_norm          ));// [O][26]  Normalised mantissa

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Sign, Exponent Reconstruction, Round, Pack
    //
    //   For a carry-out (sum_co=1, eff_sub=0): sum is in [2,4); shift right, exp+1.
    //   For a normalised sum: sum_norm[25]=1 after LZC left-shift.
    //   Result exponent = exp_large − sum_lzc + 1 (accounts for alignment to bit 24).
    //
    //   TODO: add full guard/round/sticky rounding.
    //-----------------------------------------------------------------------------------
    logic              sign_result;
    logic [EXP9-1:0]   exp_result;
    logic [MAN_W-1:0]  man_result;
    logic [D-1:0]       result_normal;

    always_comb begin : fp_add_sub_pack
        // Determine result sign: sign of the larger magnitude operand
        sign_result = sign_large;

        // Carry-out: sum overflowed one bit (sum in [2,4))
        // Right-shift sum by 1 and increment exponent
        if (sum_co && !eff_sub) begin
            // The carry is the new implicit 1; the fraction is the 23 bits below it.
            // (This took the carry as the top fraction bit and skipped bit 23, so
            // 1.0 + 1.0 gave 3.0.)
            man_result  = mantissa_sum[25:3];
            exp_result  = {1'b0, exp_large} + 9'd1;
        end else if (mantissa_sum == '0) begin
            // Exact cancellation: +0 (round to nearest).
            sign_result = 1'b0;
            man_result  = '0;
            exp_result  = '0;
        end else begin
            // Normalised: use sum_norm[24:2] as the 23-bit mantissa fraction
            // After left-normalization, the leading 1 is already restored to the
            // packed exponent's reference point, so only subtract the leading-zero
            // count from the larger input exponent.
            man_result  = sum_norm[24:2];
            exp_result  = {1'b0, exp_large} - {4'b0, sum_lzc};
        end

        result_normal = {sign_result, exp_result[7:0], man_result};
    end : fp_add_sub_pack

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — Output Mux
    //-----------------------------------------------------------------------------------
    assign result    = is_invalid      ? 32'hFFC00000                       :
                       is_inf          ? {inf_sign, 8'hFF, 23'h0}           :
                       is_zero_both    ? {sign_result, 31'h0}               :
                                          result_normal;

    assign overflow  = (~is_invalid) & (~is_inf) & (exp_result >= 9'd255);
    assign underflow = (~is_invalid) & (~is_zero_both) & (exp_result == 9'd0);
    assign invalid   = is_invalid;

endmodule : floating_point_add_subtract
`default_nettype wire
