//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_divide
// Modeling:     Structural
// Description:  IEEE 754 single-precision floating-point divider.
//               This module owns the IEEE 754 sign, exponent, special-case, and
//               normalisation management.  The significand division is delegated to
//               fixed_point_divide; exponent arithmetic to fixed_point_add_subtract.
//
//               Algorithm (placeholder — core arithmetic via fixed_point library):
//                 1. Extract sign, biased exponent, mantissa from each operand.
//                 2. Classify special cases: NaN, Inf, zero, divide-by-zero.
//                 3. Result sign = sign_a XOR sign_b.
//                 4. Compute biased exponent: E_a − E_b + 127 (bias restoration).
//                    Uses two fixed_point_add_subtract instances (9-bit).
//                 5. Build 24-bit significands (prepend implicit 1 for normals).
//                    Shift sig_a left by 24 to form a 48-bit dividend.
//                    Delegate 48÷48 → 96-bit division to fixed_point_divide.
//                    Quotient bits [24:1] yield the 24-bit normalised result mantissa.
//                 6. Detect normalisation: check bit 24 of quotient.
//                 7. Round to nearest-even (TODO: improve with full remainder check).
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
//                               │ D=9: exp_a − exp_b     │          │ │
//                               └──────────┬─────────────┘          │ │
//                                          │ exp_diff[8:0]           │ │
//                               ┌──────────▼─────────────┐          │ │
//                               │ fixed_point_add_subtract│          │ │
//                               │ D=9: exp_diff + 127    │          │ │
//                               └──────────┬─────────────┘          │ │
//                                          │ exp_res[8:0]    sig_b──┘ │
//                                          │             {0,sig_b}    │
//                                          │    {sig_a,24'h0}────────┘
//                               ┌──────────┴──────────────────────────┐
//                               │ fixed_point_divide  D=48, R=96      │
//                               │ a = {sig_a, 24'h0}                  │
//                               │ b = {24'h0, sig_b}                  │
//                               └──────────┬──────────────────────────┘
//                                          │ quotient[95:0]
//                                   q[24:0] = quotient[24:0]
//                                 Normalise, round, pack (SV logic)
//                                          │
//                                        result
//
// ── Significand Division Derivation ─────────────────────────────────────────────────
//
//   sig_a, sig_b ∈ [2^23, 2^24)  (normal 24-bit significands)
//
//   Dividend: {sig_a, 24'h0} = sig_a × 2^24  ∈ [2^47, 2^48)
//   Divisor:  {24'h0, sig_b} = sig_b          ∈ [2^23, 2^24)
//
//   Quotient = (sig_a × 2^24) / sig_b  ∈ [2^23, 2^25)
//            → fits in 25 bits (quotient[24:0] of 96-bit result)
//
//   If quotient[24] = 1: normalised result; man = quotient[23:1], exp_final = exp_res.
//   If quotient[24] = 0: shift left 1,     man = quotient[22:0], exp_final = exp_res−1.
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
    input  wire [D-1:0]  a,             // Dividend  (IEEE 754 SP)
    input  wire [D-1:0]  b,             // Divisor   (IEEE 754 SP)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire [D-1:0]  result,        // IEEE 754 SP quotient
    output wire          overflow,      // Overflow exception flag
    output wire          underflow,     // Underflow exception flag
    output wire          invalid,       // Invalid / NaN exception flag
    output wire          div_by_zero    // Divide-by-zero exception flag
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int EXP_W  = 8;          // Exponent field width
    localparam int MAN_W  = 23;         // Mantissa fraction field width
    localparam int SIG_W  = 24;         // Significand width (1 implicit + 23 fraction)
    localparam int DIV_D  = 48;         // Fixed-point divide input width
    localparam int DIV_R  = 96;         // Fixed-point divide result width (2 × DIV_D)
    localparam int EXP9   = 9;          // 9-bit extended exponent for over/underflow detect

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
    wire nan_a       = (exp_a == 8'hFF) && (man_a != 23'h0);
    wire nan_b       = (exp_b == 8'hFF) && (man_b != 23'h0);
    wire inf_a       = (exp_a == 8'hFF) && (man_a == 23'h0);
    wire inf_b       = (exp_b == 8'hFF) && (man_b == 23'h0);
    wire zero_a      = (exp_a == 8'h00) && (man_a == 23'h0);
    wire zero_b      = (exp_b == 8'h00) && (man_b == 23'h0);

    wire is_invalid    = nan_a | nan_b | (inf_a & inf_b) | (zero_a & zero_b);
    wire is_div_zero   = zero_b & ~zero_a & ~is_invalid;
    wire is_inf        = (inf_a & ~inf_b & ~is_invalid) | is_div_zero;
    wire is_zero_r     = zero_a & ~zero_b & ~is_invalid;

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
    // Module Instantiation — fixed_point_add_subtract (exp_a − exp_b)
    //-----------------------------------------------------------------------------------
    wire [EXP9-1:0] exp_diff;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( EXP9              )) // 9-bit extended exponent
    u_exp_sub                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( 1'b1              ), // [I][1]   Subtraction
        .a              ( {1'b0, exp_a}     ), // [I][9]   Biased exponent A (dividend)
        .b              ( {1'b0, exp_b}     ), // [I][9]   Biased exponent B (divisor)
        .ci             ( 1'b0              ), // [I][1]   No borrow-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( exp_diff          ), // [O][9]   exp_a − exp_b
        .co             (                   ));// [O][1]   (unused)

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_add_subtract (exp_diff + 127 bias restore)
    //-----------------------------------------------------------------------------------
    wire [EXP9-1:0] exp_res;

    fixed_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( EXP9              )) // 9-bit extended exponent
    u_exp_add_bias                             //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( 1'b0              ), // [I][1]   Addition (restore bias)
        .a              ( exp_diff          ), // [I][9]   exp_a − exp_b
        .b              ( 9'd127            ), // [I][9]   IEEE 754 SP bias
        .ci             ( 1'b0              ), // [I][1]   No carry-in
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( exp_res           ), // [O][9]   Biased result exponent
        .co             (                   ));// [O][1]   (unused)

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_divide (significand division)
    //
    //   Dividend: {sig_a, 24'h0}  — sig_a shifted left 24 bits (48 bits total)
    //   Divisor:  {24'h0, sig_b}  — sig_b zero-extended to 48 bits
    //   Result:   quotient[95:0]  — use [24:0] (25-bit normalised quotient)
    //-----------------------------------------------------------------------------------
    wire [DIV_R-1:0] quotient_raw;

    fixed_point_divide
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( DIV_D             ), // 48-bit input width
        .R              ( DIV_R             )) // 96-bit result width
    u_sig_div                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( {sig_a, 24'h0}    ), // [I][48]  sig_a × 2^24 (scaled dividend)
        .b              ( {24'h0, sig_b}    ), // [I][48]  sig_b (zero-extended divisor)
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned division
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .c              ( quotient_raw      ));// [O][96]  Full-width quotient

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Normalise, Round (nearest-even), Pack
    //
    //   quotient[24:0]: 25-bit normalised significand result.
    //   If quotient[24]=1: result is in [2^24, 2^25), man = quotient[23:1].
    //   If quotient[24]=0: result is in [2^23, 2^24), man = quotient[22:0], exp−1.
    //
    //   TODO: add full remainder-based rounding; full denormal handling.
    //-----------------------------------------------------------------------------------
    wire [24:0]  quotient = quotient_raw[24:0]; // 25-bit normalised quotient

    logic [MAN_W-1:0]  man_norm;
    logic [EXP9-1:0]   exp_norm;
    logic              guard_bit;
    logic [23:0]        man_rounded;
    logic [EXP9-1:0]   exp_final;
    logic [MAN_W-1:0]  man_final;
    logic [D-1:0]       result_normal;

    always_comb begin : fp_div_norm_round_pack
        if (quotient[24]) begin
            man_norm  = quotient[23:1];
            guard_bit = quotient[0];
            exp_norm  = exp_res;
        end else begin
            man_norm  = quotient[22:0];
            guard_bit = 1'b0;
            exp_norm  = exp_res - 9'd1;
        end

        // Round to nearest-even (TODO: improve with full sticky from remainder)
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
    end : fp_div_norm_round_pack

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — Output Mux (special cases take priority)
    //-----------------------------------------------------------------------------------
    assign result      = is_invalid  ? 32'hFFC00000                   :
                         is_inf      ? {sign_res, 8'hFF, 23'h0}       :
                         is_zero_r   ? {sign_res, 31'h0}              :
                                        result_normal;

    assign overflow    = (~is_invalid) & (~is_inf)    & (exp_final >= 9'd255);
    assign underflow   = (~is_invalid) & (~is_zero_r) & (exp_final == 9'd0);
    assign invalid     = is_invalid;
    assign div_by_zero = is_div_zero;

endmodule : floating_point_divide
`default_nettype wire
