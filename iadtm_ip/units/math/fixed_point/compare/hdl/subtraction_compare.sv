//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   compare
// Algorithm:   subtraction_compare
// Modeling:    Structural
// Description: D-bit comparator built on the block_carry_look_ahead_add adder.
//
//              Computes diff = a − b = a + ~b + 1 (two's complement negation
//              via one's complement + carry-in of 1).  The carry-out and sign
//              bit of the difference determine all three flags:
//
//              Unsigned mode (signed_unsigned = 0):
//                carry_out = 1  →  a ≥ b  (no borrow)
//                carry_out = 0  →  a < b  (borrow occurred)
//                eq             →  diff == 0
//                gt             →  carry_out && !eq
//                lt             →  !carry_out
//
//              Signed mode (signed_unsigned = 1):
//                overflow V = (a[MSB] ≠ b[MSB]) && (diff[MSB] ≠ a[MSB])
//                  Overflow occurs when:
//                    a ≥ 0, b < 0, result < 0 (positive overflow)
//                    a < 0, b ≥ 0, result ≥ 0 (negative overflow)
//                eq  = diff == 0
//                lt  = diff[MSB] XOR V      (negative result, corrected for overflow)
//                gt  = !lt && !eq
//
//              Timing:   depth of block_carry_look_ahead_add + 2 gate levels
//              Area:     D block_carry_look_ahead_add cells + OR-reduce + mux
//
// Notes:
//   - The adder used (block_carry_look_ahead_add) is the fastest per
//     Nangate45 synthesis at D=32 (593 ps).
//   - This module re-uses the adder datapath — useful in ALUs where the
//     subtract unit is already present and a shared comparator is needed.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module subtraction_compare
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D = 32               // Input width in bits
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                 // First  input operand
    input  wire [D-1:0] b,                 // Second input operand
    input  wire         signed_unsigned,   // 0 = unsigned, 1 = signed
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire         gt,                // Greater-than flag
    output wire         eq,                // Equal flag
    output wire         lt                 // Less-than flag
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire [D-1:0] b_inv;      // One's complement of b
    wire [D-1:0] diff;       // Difference: a - b
    wire         carry_out;  // Carry-out from adder (= NOT borrow for unsigned)
    wire         overflow;   // Signed overflow flag
    wire         diff_zero;  // NOR reduction: diff == 0

    //-------------------------------------------------------------------------
    // Continuous Assignments
    //-------------------------------------------------------------------------

    // One's complement of b; carry-in of 1 forms two's complement negation.
    assign b_inv = ~b;

    // Equality: all diff bits are 0
    assign diff_zero = ~|diff;

    // Signed overflow: a and b have different signs, and result has wrong sign.
    //   V = (a[MSB] != b[MSB]) && (diff[MSB] != a[MSB])
    assign overflow = (a[D-1] ^ b[D-1]) & (diff[D-1] ^ a[D-1]);

    // Unsigned flags
    wire gt_u, lt_u;
    assign gt_u = carry_out & ~diff_zero;  // a >= b but not equal → a > b
    assign lt_u = ~carry_out;              // borrow occurred → a < b

    // Signed flags (diff[MSB] XOR overflow detects true signed negativity)
    wire gt_s, lt_s;
    assign lt_s = diff[D-1] ^ overflow;
    assign gt_s = ~lt_s & ~diff_zero;

    // Mux between signed and unsigned based on mode
    assign eq = diff_zero;
    assign gt = signed_unsigned ? gt_s : gt_u;
    assign lt = signed_unsigned ? lt_s : lt_u;

    //-------------------------------------------------------------------------
    // Module Instantiation — use the fastest adder (two-level blocked CLA)
    //-------------------------------------------------------------------------
    block_carry_look_ahead_add
    #(  .D  ( D      ))
    u_sub
    (   .a  ( a      ),  // [I][D] Operand A (minuend)
        .b  ( b_inv  ),  // [I][D] ~B (one's complement of subtrahend)
        .ci ( 1'b1   ),  // [I][1] +1 completes two's complement negation
        .c  ( diff   ),  // [O][D] Difference
        .co ( carry_out ));// [O][1] Carry-out (NOT borrow for unsigned)

endmodule : subtraction_compare
`default_nettype wire
