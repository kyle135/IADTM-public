//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point
// Modeling:     Structural
// Description:  Top-level integration module for IEEE 754 binary32 or binary64 (D = 32 or 64) floating-
//               point arithmetic.  All four functional units (add/subtract, multiply,
//               divide, compare) operate on the shared operand pair (a, b) in
//               parallel.  The 3-bit `op` selector muxes one arithmetic result to
//               the `result` output and gates the corresponding exception flags.
//               Compare outputs (gt / eq / lt / unordered) are always valid.
//
// ── Operation Encoding ───────────────────────────────────────────────────────────────
//
//   op    Mnemonic  Operation
//   ─────────────────────────────────────────────────────
//   3'b000  FP_ADD   result = a + b
//   3'b001  FP_SUB   result = a - b
//   3'b010  FP_MUL   result = a * b
//   3'b011  FP_DIV   result = a / b
//   3'b100  FP_CMP   compare flags valid; result = '0
//   ─────────────────────────────────────────────────────
//
// ── Datapath Overview ────────────────────────────────────────────────────────────────
//
//                     ┌──────────────────────────────┐
//    a[31:0] ─────────┤                              │
//    b[31:0] ─────────┤  floating_point_add_subtract ├─── add_sub_result[31:0]
//    op[0]   ─────────┤  (subtract = op[0])          ├─┐  add_sub_overflow
//                     └──────────────────────────────┘ │  add_sub_underflow
//                                                       │  add_sub_invalid
//                     ┌──────────────────────────────┐  │
//    a[31:0] ─────────┤                              │  │
//    b[31:0] ─────────┤  floating_point_multiply     ├──┤  mul_result[31:0]
//                     └──────────────────────────────┘  │  mul_overflow
//                                                       │  mul_underflow
//                     ┌──────────────────────────────┐  │  mul_invalid
//    a[31:0] ─────────┤                              │  │
//    b[31:0] ─────────┤  floating_point_divide       ├──┤  div_result[31:0]
//                     └──────────────────────────────┘  │  div_overflow
//                                                       │  div_underflow
//                     ┌──────────────────────────────┐  │  div_invalid
//    a[31:0] ─────────┤                              │  │  div_by_zero
//    b[31:0] ─────────┤  floating_point_compare      ├──┤
//                     └──────────────────────────────┘  │  ─── gt / eq / lt / unordered
//                                                       │       (always valid)
//                                          op[2:0] ──►  │
//                                                    ┌──▼──────────────────────┐
//                                                    │  Result / Flag Mux      │
//                                                    └─┬───┬───┬───────────────┘
//                                                      │   │   │
//                                                result│   │   │ overflow/underflow
//                                                      ▼   ▼   ▼  invalid/div_by_zero/inexact
//
// ── Exception Flag Semantics ─────────────────────────────────────────────────────────
//
//   overflow    — Active when the result rounded with unbounded exponent is 2^128 or
//                 more; the result is then inf, or the largest finite value when rm
//                 rounds toward zero for its sign. Always 0 for FP_CMP.
//
//   underflow   — Active when the exact result is tiny (below 2^−126 in magnitude,
//                 non-zero) before rounding and the result is inexact; the result is
//                 a correctly rounded denormal or zero. Always 0 for FP_CMP.
//
//   ADD, SUB, MUL and DIV are correctly rounded in the mode rm (FCSR.RM: 0 nearest
//   even, 1 toward zero, 2 toward +inf, 3 toward -inf), with denormal operands and
//   results (BUG-066).
//
//   invalid     — Active when the selected operation is undefined:
//                 NaN input, Inf − Inf, Inf * 0, 0 / 0, Inf / Inf.
//                 Always 0 for FP_CMP (use `unordered` instead).
//
//   div_by_zero — Active only for FP_DIV when a finite non-zero dividend is
//                 divided by zero (result → ±Inf).  Always 0 for all other ops.
//
//   inexact     — Active when the delivered result differs from the exact one: the
//                 rounding discarded non-zero bits, or the result overflowed. Special
//                 results (NaN, Inf from an Inf operand, exact zeros, divide by zero)
//                 are exact. Always 0 for FP_CMP.
//
// ── Parameters ───────────────────────────────────────────────────────────────────────
//   D — Operand and result width in bits.  32 for binary32, 64 for binary64.
//---------------------------------------------------------------------------------------
`default_nettype wire
(* blackbox *) module floating_point
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (32: binary32, 64: binary64)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [2:0]   op,             // Operation selector (FP_ADD/SUB/MUL/DIV/CMP)
    input  wire [1:0]   rm,             // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0] a,              // Operand A (IEEE 754)
    input  wire [D-1:0] b,              // Operand B (IEEE 754)
    //----------------------------------//---------------------------------------------
    // Arithmetic Output                // Descriptions
    //----------------------------------//---------------------------------------------
    output logic [D-1:0] result,        // Muxed arithmetic result (ADD/SUB/MUL/DIV)
    //----------------------------------//---------------------------------------------
    // Exception Flags                  // Descriptions
    //----------------------------------//---------------------------------------------
    output logic         overflow,      // Overflow  (ADD/SUB/MUL/DIV)
    output logic         underflow,     // Underflow (ADD/SUB/MUL/DIV)
    output logic         invalid,       // Invalid / NaN (ADD/SUB/MUL/DIV)
    output logic         div_by_zero,   // Divide-by-zero (DIV only)
    output logic         inexact,       // Inexact (ADD/SUB/MUL/DIV; includes overflow)
    //----------------------------------//---------------------------------------------
    // Comparison Outputs               // Descriptions
    //----------------------------------//---------------------------------------------
    output wire          gt,            // a > b (always valid)
    output wire          eq,            // a == b (always valid)
    output wire          lt,            // a < b (always valid)
    output wire          unordered      // NaN operand present (always valid)
);
endmodule
`default_nettype wire
`default_nettype wire
(* blackbox *) module fp_sqrt
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int D = 32                // Data width (IEEE 754 single precision = 32)
)  (//----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [D-1:0] a,             // Operand (IEEE 754 single)
    input  wire  [1:0]   rm,            // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    output logic [D-1:0] result,        // sqrt(a) (IEEE 754 single)
    output logic         invalid,       // Invalid-operation exception flag
    output logic         inexact        // Inexact exception flag
);
endmodule
`default_nettype wire
(* blackbox *) module fp_convert
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int D = 32                // Data width (IEEE 754 single precision = 32)
)  (//----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [D-1:0] a,             // Operand: single (CVT.W.S) or word (CVT.S.W)
    input  wire  [1:0]   rm,            // Rounding mode (FCSR.RM)
    output logic [D-1:0] ws_result,     // CVT.W.S result (signed int32)
    output logic         ws_invalid,    // CVT.W.S Invalid (NaN, infinity or out of range)
    output logic         ws_inexact,    // CVT.W.S Inexact
    output logic [D-1:0] sw_result,     // CVT.S.W result (IEEE 754 single)
    output logic         sw_inexact     // CVT.S.W Inexact
);
endmodule
