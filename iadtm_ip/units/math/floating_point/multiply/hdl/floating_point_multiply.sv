//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_multiply
// Modeling:     Structural
// Description:  IEEE 754 single-precision floating-point multiplier.
//               This module owns the IEEE 754 sign, exponent, and special-case
//               management.  The 24-bit significand multiplication is delegated to
//               fixed_point_multiply; exponent arithmetic to fixed_point_add_subtract;
//               normalization leading-zero detection to fixed_point_count_leading_zeros.
//
//               Algorithm (placeholder — core arithmetic via fixed_point library):
//                 1. Extract sign, biased exponent, mantissa from each operand.
//                 2. Classify special cases: NaN, Inf, zero.
//                 3. Result sign = sign_a XOR sign_b.
//                 4. Compute biased exponent sum: E_a + E_b − 127 (bias correction).
//                    Uses two fixed_point_add_subtract instances (9-bit).
//                 5. Build 24-bit significands (prepend implicit 1 for normals).
//                    Delegate 24×24→48 multiply to fixed_point_multiply.
//                 6. Detect normalisation via fixed_point_count_leading_zeros on
//                    48-bit product.
//                 7. Round to nearest-even (TODO: improve with guard/round/sticky).
//                 8. Pack special-case and normal results via output mux.
//
// ── Datapath Diagram ─────────────────────────────────────────────────────────────────
//
//   a[31:0] ──► sign_a | exp_a | man_a ──────────────────────────────┐
//   b[31:0] ──► sign_b | exp_b | man_b ────────────────────────────┐ │
//                        │                                           │ │
//              sign_a XOR sign_b = sign_res                         │ │
//                               ┌────────────────────────┐          │ │
//                               │ fixed_point_add_subtract│          │ │
//                               │ D=9: exp_a + exp_b     │          │ │
//                               └──────────┬─────────────┘          │ │
//                                          │ exp_ab[8:0]             │ │
//                               ┌──────────▼─────────────┐          │ │
//                               │ fixed_point_add_subtract│          │ │
//                               │ D=9: exp_ab − 127      │          │ │
//                               └──────────┬─────────────┘          │ │
//                                          │ exp_sum[8:0]    sig_b──┘ │
//                                          │                 sig_a────┘
//                               ┌──────────┴──────────────────────────┐
//                               │ fixed_point_multiply  D=24, R=48    │
//                               └──────────┬──────────────────────────┘
//                                          │ product[47:0]
//                               ┌──────────▼──────────────────────────┐
//                               │ fixed_point_count_leading_zeros D=48│
//                               └──────────┬──────────────────────────┘
//                                          │ prod_lzc[5:0]
//                                 Normalise, round, pack (SV logic)
//                                          │
//                                        result
//
// Parameters:
//   D — Operand and result width in bits (must be 32 for IEEE 754 SP).
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module floating_point_multiply
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [D-1:0]  a,             // Multiplicand A (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Multiplier   B (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP product
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid        // Invalid / NaN exception flag
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int EXP_W = 8;           // Exponent field width
    localparam int MAN_W = 23;          // Mantissa fraction field width
    localparam int SIG_W = 24;          // Significand width (1 implicit + 23 fraction)
    localparam int PRD_W = 48;          // Full product width (2 × SIG_W)
    localparam int CLZ_W = 6;           // clog2(48)=6 leading-zero count width
    localparam int EXP9  = 9;           // 9-bit extended exponent for over/underflow detect

    //-----------------------------------------------------------------------------------
    // Field Extraction
    //-----------------------------------------------------------------------------------
    wire              sign_a = a[31];
    wire              sign_b = b[31];
    wire [EXP_W-1:0]  exp_a  = a[30:23];
    wire [EXP_W-1:0]  exp_b  = b[30:23];
    wire [MAN_W-1:0]  man_a  = a[22:0];
    wire [MAN_W-1:0]  man_b  = b[22:0];

    //-----------------------------------------------------------------------------------
    // Special-Case Flags
    //-----------------------------------------------------------------------------------
    wire nan_a      = (exp_a == 8'hFF) && (man_a != 23'h0);
    wire nan_b      = (exp_b == 8'hFF) && (man_b != 23'h0);
    wire inf_a      = (exp_a == 8'hFF) && (man_a == 23'h0);
    wire inf_b      = (exp_b == 8'hFF) && (man_b == 23'h0);
    wire zero_a     = (exp_a == 8'h00) && (man_a == 23'h0);
    wire zero_b     = (exp_b == 8'h00) && (man_b == 23'h0);

    wire is_invalid = nan_a | nan_b | (inf_a & zero_b) | (zero_a & inf_b);
    wire is_inf     = (inf_a | inf_b) & ~is_invalid;
    wire is_zero_r  = (zero_a | zero_b) & ~is_invalid;

    //-----------------------------------------------------------------------------------
    // Result Sign
    //-----------------------------------------------------------------------------------
    wire sign_res = sign_a ^ sign_b;

    //-----------------------------------------------------------------------------------
    // Significands (24-bit: implicit leading 1 for normal numbers)
    //-----------------------------------------------------------------------------------
    wire [SIG_W-1:0] sig_a = {(exp_a != 8'h00) ? 1'b1 : 1'b0, man_a};
    wire [SIG_W-1:0] sig_b = {(exp_b != 8'h00) ? 1'b1 : 1'b0, man_b};

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_add_subtract (exp_a + exp_b)
    //-----------------------------------------------------------------------------------
    wire [EXP9-1:0] exp_ab;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( EXP9              )) // 9-bit extended exponent
    u_exp_add                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( 1'b0              ), // [I][1]   Addition
        .a              ( {1'b0, exp_a}     ), // [I][9]   Biased exponent A
        .b              ( {1'b0, exp_b}     ), // [I][9]   Biased exponent B
        .ci             ( 1'b0              ), // [I][1]   No carry-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( exp_ab            ), // [O][9]   exp_a + exp_b
        .co             (                   ));// [O][1]   (unused)

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_add_subtract (exp_ab − 127 bias correction)
    //-----------------------------------------------------------------------------------
    wire [EXP9-1:0] exp_sum;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( EXP9              )) // 9-bit extended exponent
    u_exp_sub_bias                             //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( 1'b1              ), // [I][1]   Subtraction (remove bias once)
        .a              ( exp_ab            ), // [I][9]   exp_a + exp_b
        .b              ( 9'd127            ), // [I][9]   IEEE 754 SP bias
        .ci             ( 1'b0              ), // [I][1]   No borrow-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( exp_sum           ), // [O][9]   Biased result exponent
        .co             (                   ));// [O][1]   (unused)

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_multiply (24×24 → 48-bit significand product)
    //-----------------------------------------------------------------------------------
    wire [PRD_W-1:0] product;

    fixed_point_multiply
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( SIG_W             ), // 24-bit significand operands
        .R              ( PRD_W             )) // 48-bit full product
    u_sig_mul                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( sig_a             ), // [I][24]  Significand A
        .b              ( sig_b             ), // [I][24]  Significand B
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned multiply
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( product           ));// [O][48]  Full significand product

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_count_leading_zeros (normalisation detection)
    //
    //   For normal inputs product is in [2^46, 2^48):
    //     prod_lzc == 0 → bit 47 set → right-shift by 1, exp+1
    //     prod_lzc == 1 → bit 46 set → already normalised
    //-----------------------------------------------------------------------------------
    wire [CLZ_W-1:0] prod_lzc;

    fixed_point_count_leading_zeros
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( PRD_W             ), // 48-bit product
        .C              ( CLZ_W             )) // 6-bit count (clog2(48) = 6)
    u_prod_clz                                 //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( product           ), // [I][48]  Product to inspect
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( prod_lzc          ));// [O][6]   Leading-zero count

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Normalise, Round (nearest-even), Pack
    //
    //   TODO: add full guard/round/sticky rounding; full denormal handling.
    //-----------------------------------------------------------------------------------
    logic [MAN_W-1:0] man_norm;
    logic             guard_bit;
    logic [EXP9-1:0]  exp_norm;
    logic [23:0]       man_rounded;
    logic [EXP9-1:0]  exp_final;
    logic [MAN_W-1:0] man_final;
    logic [D-1:0]      result_normal;

    always_comb begin : fp_mul_norm_round_pack
        // Default: prod_lzc == 1 (bit 46 set — normalised)
        man_norm  = product[45:23];
        guard_bit = product[22];
        exp_norm  = exp_sum;

        if (prod_lzc == 6'd0) begin
            man_norm  = product[46:24];
            guard_bit = product[23];
            exp_norm  = exp_sum + 9'd1;
        end
        // prod_lzc >= 2: denormal inputs — placeholder uses default above

        // Round to nearest-even (TODO: full guard/round/sticky)
        if (guard_bit && man_norm[0])
            man_rounded = {1'b0, man_norm} + 24'd1;
        else
            man_rounded = {1'b0, man_norm};

        if (man_rounded[23]) begin
            exp_final = exp_norm + 9'd1;
            man_final = man_rounded[23:1];
        end else begin
            exp_final = exp_norm;
            man_final = man_rounded[22:0];
        end

        result_normal = {sign_res, exp_final[7:0], man_final};
    end : fp_mul_norm_round_pack

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — Output Mux (special cases take priority)
    //-----------------------------------------------------------------------------------
    assign result    = is_invalid ? 32'hFFC00000                   :
                       is_inf     ? {sign_res, 8'hFF, 23'h0}       :
                       is_zero_r  ? {sign_res, 31'h0}              :
                                     result_normal;

    assign overflow  = (~is_invalid) & (~is_inf)    & (exp_final >= 9'd255);
    assign underflow = (~is_invalid) & (~is_zero_r) & (exp_final == 9'd0);
    assign invalid   = is_invalid;

endmodule : floating_point_multiply
`default_nettype wire
