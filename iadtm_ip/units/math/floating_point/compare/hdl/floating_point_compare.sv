//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point_compare
// Modeling:     Structural
// Description:  IEEE 754 binary32 or binary64 (D = 32 or 64) floating-point ordered comparator.
//               Delegates 31-bit magnitude comparison to fixed_point_compare;
//               this module owns sign handling, ±0 equality, and NaN classification.
//
//               Algorithm:
//                 1. Extract sign, exponent, mantissa from each operand.
//                 2. Detect NaN: exponent = 8'hFF, mantissa ≠ 0 → unordered.
//                 3. Detect ±0: both magnitude fields [30:0] are zero → equal.
//                 4. Different signs: negative < positive (regardless of magnitude).
//                 5. Same sign, positive: compare 31-bit magnitudes via
//                    fixed_point_compare (unsigned).
//                 6. Same sign, negative: invert the magnitude comparison result
//                    (larger magnitude means more negative).
//
// ── Datapath Diagram ────────────────────────────────────────────────────────────────
//
//   a[31:0] ──┬── sign_a          sign_b ──┬── b[31:0]
//              │                            │
//              └── [30:0]        [30:0] ───┘
//                    │                │
//              nan/zero detection     nan/zero detection
//                    │                │
//                    └──── magnitude ─┘
//                               │
//                   ┌───────────┴──────────────┐
//                   │  fixed_point_compare D=31 │
//                   │  (unsigned magnitude)     │
//                   └───────────┬──────────────┘
//                               │ mag_gt / mag_eq / mag_lt
//                               ▼
//                   ┌──────────────────────────┐
//                   │  Sign / NaN / ±0 mux     │
//                   └──────┬──────┬──────┬─────┘
//                          │      │      │
//                         gt     eq     lt     unordered
//
// Parameters:
//   D — Operand width in bits (32 for binary32, 64 for binary64).
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point_compare
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (32: binary32, 64: binary64)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [D-1:0]  a,             // Operand A (IEEE 754)
    input  wire [D-1:0]  b,             // Operand B (IEEE 754)
    //----------------------------------//---------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//---------------------------------------------
    output wire          gt,            // a > b (IEEE 754 ordered)
    output wire          eq,            // a == b
    output wire          lt,            // a < b
    output wire          unordered      // At least one operand is NaN
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int EXP_W = (D == 64) ? 11 : 8; // Exponent field width (binary64 / binary32)
    localparam int MAN_W = D - 1 - EXP_W;      // Mantissa fraction field width

    //-----------------------------------------------------------------------------------
    // Field Extraction
    //-----------------------------------------------------------------------------------
    wire              sign_a = a[D-1];
    wire              sign_b = b[D-1];
    wire [EXP_W-1:0]  exp_a  = a[D-2:MAN_W];
    wire [EXP_W-1:0]  exp_b  = b[D-2:MAN_W];
    wire [MAN_W-1:0]  man_a  = a[MAN_W-1:0];
    wire [MAN_W-1:0]  man_b  = b[MAN_W-1:0];

    //-----------------------------------------------------------------------------------
    // Special-Case Detection
    //-----------------------------------------------------------------------------------
    wire nan_a_w     = (exp_a == '1) && (man_a != '0);
    wire nan_b_w     = (exp_b == '1) && (man_b != '0);
    wire unordered_w = nan_a_w | nan_b_w;
    wire both_zero   = (a[D-2:0] == '0) && (b[D-2:0] == '0);

    //-----------------------------------------------------------------------------------
    // Module Instantiation — fixed_point_compare (unsigned magnitude comparison)
    //
    //   IEEE 754 encoding preserves magnitude order when the sign bit is excluded.
    //-----------------------------------------------------------------------------------
    wire mag_gt, mag_eq, mag_lt;

    fixed_point_compare
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D-1               )) // Magnitude field width (bits [D-2:0])
    u_mag_cmp                                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( a[D-2:0]          ), // [I][D-1] Magnitude of operand A
        .b              ( b[D-2:0]          ), // [I][D-1] Magnitude of operand B
        .signed_unsigned( 1'b0              ), // [I][1]   Unsigned comparison
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .gt             ( mag_gt            ), // [O][1]   |a| > |b|
        .eq             ( mag_eq            ), // [O][1]   |a| == |b|
        .lt             ( mag_lt            ));// [O][1]   |a| < |b|

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Sign / NaN / ±0 output mux
    //-----------------------------------------------------------------------------------
    logic gt_w, eq_w, lt_w;

    always_comb begin : fp_cmp_mux
        if (unordered_w) begin
            gt_w = 1'b0; eq_w = 1'b0; lt_w = 1'b0;
        end else if (both_zero) begin
            gt_w = 1'b0; eq_w = 1'b1; lt_w = 1'b0;
        end else if (sign_a != sign_b) begin
            gt_w = ~sign_a; eq_w = 1'b0; lt_w = sign_a;
        end else if (~sign_a) begin
            gt_w = mag_gt;  eq_w = mag_eq; lt_w = mag_lt;
        end else begin
            gt_w = mag_lt;  eq_w = mag_eq; lt_w = mag_gt;
        end
    end : fp_cmp_mux

    assign gt        = gt_w;
    assign eq        = eq_w;
    assign lt        = lt_w;
    assign unordered = unordered_w;

endmodule : floating_point_compare
`default_nettype wire
