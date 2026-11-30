//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      floating_point_arithmetic
// Unit Name:    floating_point
// Modeling:     Structural
// Description:  Top-level integration module for IEEE 754 single-precision floating-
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
//   D — Operand and result width in bits.  Must equal 32 for IEEE 754 SP.
//---------------------------------------------------------------------------------------
`default_nettype wire
module floating_point
#(  //----------------------------------//---------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//---------------------------------------------
    parameter int D = 32                // Operand width in bits (IEEE 754 SP = 32)
)  (//----------------------------------//---------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//---------------------------------------------
    input  wire [2:0]   op,             // Operation selector (FP_ADD/SUB/MUL/DIV/CMP)
    input  wire [1:0]   rm,             // Rounding mode (FCSR.RM): 0 RN, 1 RZ, 2 RP, 3 RM
    input  wire [D-1:0] a,              // Operand A (IEEE 754 SP)
    input  wire [D-1:0] b,              // Operand B (IEEE 754 SP)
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

    //-----------------------------------------------------------------------------------
    // Local Parameters — Operation Codes
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] FP_ADD = 3'b000; // Add:     result = a + b
    localparam logic [2:0] FP_SUB = 3'b001; // Subtract: result = a - b
    localparam logic [2:0] FP_MUL = 3'b010; // Multiply: result = a * b
    localparam logic [2:0] FP_DIV = 3'b011; // Divide:   result = a / b
    localparam logic [2:0] FP_CMP = 3'b100; // Compare:  result = '0; gt/eq/lt/unordered valid

    //-----------------------------------------------------------------------------------
    // Internal Nets — Per-Unit Results and Flags
    //-----------------------------------------------------------------------------------
    wire [D-1:0] add_sub_result;
    wire         add_sub_overflow, add_sub_underflow, add_sub_invalid, add_sub_inexact;

    wire [D-1:0] mul_result;
    wire         mul_overflow, mul_underflow, mul_invalid, mul_inexact;

    wire [D-1:0] div_result;
    wire         div_overflow, div_underflow, div_invalid, div_div_by_zero, div_inexact;

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Result / Flag Mux
    //
    //   All four arithmetic units evaluate combinationally every cycle.
    //   The op selector steers one unit's result and exception flags to the outputs.
    //   Compare outputs bypass the mux and are always valid.
    //-----------------------------------------------------------------------------------
    always_comb begin : fp_output_mux
        case (op)
            FP_ADD, FP_SUB: begin
                result      = add_sub_result;
                overflow    = add_sub_overflow;
                underflow   = add_sub_underflow;
                invalid     = add_sub_invalid;
                div_by_zero = 1'b0;
                inexact     = add_sub_inexact;
            end
            FP_MUL: begin
                result      = mul_result;
                overflow    = mul_overflow;
                underflow   = mul_underflow;
                invalid     = mul_invalid;
                div_by_zero = 1'b0;
                inexact     = mul_inexact;
            end
            FP_DIV: begin
                result      = div_result;
                overflow    = div_overflow;
                underflow   = div_underflow;
                invalid     = div_invalid;
                div_by_zero = div_div_by_zero;
                inexact     = div_inexact;
            end
            default: begin  // FP_CMP and reserved encodings
                result      = '0;
                overflow    = 1'b0;
                underflow   = 1'b0;
                invalid     = 1'b0;
                div_by_zero = 1'b0;
                inexact     = 1'b0;
            end
        endcase
    end : fp_output_mux

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point_add_subtract
    //
    //   subtract is wired to op[0]:  ADD (op=000 → sub=0),  SUB (op=001 → sub=1).
    //   The unit is always active; the mux above selects its outputs when needed.
    //-----------------------------------------------------------------------------------
    floating_point_add_subtract
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // Operand width in bits (IEEE 754 SP)
    u_floating_point_add_subtract              //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .subtract       ( op[0]             ), // [I][1]   0=add, 1=subtract (op LSB)
        .rm             ( rm                ), // [I][2]   Rounding mode
        .a              ( a                 ), // [I][D]   Operand A (IEEE 754 SP)
        .b              ( b                 ), // [I][D]   Operand B (IEEE 754 SP)
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .result         ( add_sub_result    ), // [O][D]   IEEE 754 SP result
        .overflow       ( add_sub_overflow  ), // [O][1]   Overflow exception
        .underflow      ( add_sub_underflow ), // [O][1]   Underflow exception
        .invalid        ( add_sub_invalid   ), // [O][1]   Invalid / NaN exception
        .inexact        ( add_sub_inexact   ));// [O][1]   Inexact

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point_multiply
    //-----------------------------------------------------------------------------------
    floating_point_multiply
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // Operand width in bits (IEEE 754 SP)
    u_floating_point_multiply                  //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .rm             ( rm                ), // [I][2]   Rounding mode
        .a              ( a                 ), // [I][D]   Multiplicand A (IEEE 754 SP)
        .b              ( b                 ), // [I][D]   Multiplier   B (IEEE 754 SP)
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .result         ( mul_result        ), // [O][D]   IEEE 754 SP product
        .overflow       ( mul_overflow      ), // [O][1]   Overflow exception
        .underflow      ( mul_underflow     ), // [O][1]   Underflow exception
        .invalid        ( mul_invalid       ), // [O][1]   Invalid / NaN exception
        .inexact        ( mul_inexact       ));// [O][1]   Inexact

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point_divide
    //-----------------------------------------------------------------------------------
    floating_point_divide
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // Operand width in bits (IEEE 754 SP)
    u_floating_point_divide                    //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .rm             ( rm                ), // [I][2]   Rounding mode
        .a              ( a                 ), // [I][D]   Dividend  (IEEE 754 SP)
        .b              ( b                 ), // [I][D]   Divisor   (IEEE 754 SP)
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .result         ( div_result        ), // [O][D]   IEEE 754 SP quotient
        .overflow       ( div_overflow      ), // [O][1]   Overflow exception
        .underflow      ( div_underflow     ), // [O][1]   Underflow exception
        .invalid        ( div_invalid       ), // [O][1]   Invalid / NaN exception
        .div_by_zero    ( div_div_by_zero   ), // [O][1]   Divide-by-zero exception
        .inexact        ( div_inexact       ));// [O][1]   Inexact

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point_compare
    //
    //   Compare outputs bypass the mux and are always valid regardless of op.
    //-----------------------------------------------------------------------------------
    floating_point_compare
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // Operand width in bits (IEEE 754 SP)
    u_floating_point_compare                   //----------------------------------------
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][D]   Operand A (IEEE 754 SP)
        .b              ( b                 ), // [I][D]   Operand B (IEEE 754 SP)
        //------------------------------------//----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .gt             ( gt                ), // [O][1]   a > b
        .eq             ( eq                ), // [O][1]   a == b
        .lt             ( lt                ), // [O][1]   a < b
        .unordered      ( unordered         ));// [O][1]   NaN operand present

endmodule : floating_point
`default_nettype wire
