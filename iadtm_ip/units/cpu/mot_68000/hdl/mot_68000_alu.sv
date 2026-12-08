//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_alu.sv
//  Module:      mot_68000_alu
//  Description:
//      Size-qualified (byte/word/long) integer ALU for the 68000's Gate 5 arithmetic
//      and logic operations: ADD, SUB, CMP, ADDX, SUBX, AND, OR, EOR, NOT, NEG, NEGX,
//      CLR, and TST. Two-operand ops read i_a (destination) and i_b (source); single-
//      operand ops (NOT/NEG/NEGX/CLR/TST) read only i_b. Carry/overflow are computed at
//      the selected operand size by widening the size-masked operands by one bit, so
//      the same adder/subtractor logic serves byte, word, and long without per-width
//      duplication of the surrounding control flow. X is driven equal to C for the
//      operations that affect it (ADD/SUB/ADDX/SUBX/NEG/NEGX) and held low otherwise;
//      the caller applies o_x only for the instructions the datasheet says affect it
//      (notably, CMP and TST never latch X even though this ALU always drives a value).
//      ADDX/SUBX/NEGX report o_z as this operation's own zero result -- the datasheet's
//      "cleared if nonzero, unchanged if zero" rule requires the caller to AND o_z with
//      the previously latched Z rather than overwrite it. Purely combinational: it
//      performs no register-file or bus access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_alu
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Operand width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  3:0] i_op,                   // Operation select (see OP_* localparams)
    input  wire  [  1:0] i_size,                 // 00=byte, 01=word, 10=long
    input  wire  [D-1:0] i_a,                    // Destination operand (two-operand ops)
    input  wire  [D-1:0] i_b,                    // Source operand / sole operand
    input  wire          i_x_in,                 // Extend flag in (ADDX/SUBX/NEGX carry-in)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_result,               // ALU result (low bits valid per i_size)
    output logic          o_n,                   // Negative flag
    output logic          o_z,                   // Zero flag (see ADDX/SUBX/NEGX note above)
    output logic          o_v,                   // Overflow flag
    output logic          o_c,                   // Carry flag
    output logic          o_x                    // Extend flag (mirrors o_c on affecting ops)
);

    //-----------------------------------------------------------------------------------
    // Local parameters -- operation select
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] OP_ADD  = 4'h0;
    localparam logic [3:0] OP_SUB  = 4'h1;
    localparam logic [3:0] OP_CMP  = 4'h2;
    localparam logic [3:0] OP_ADDX = 4'h3;
    localparam logic [3:0] OP_SUBX = 4'h4;
    localparam logic [3:0] OP_AND  = 4'h5;
    localparam logic [3:0] OP_OR   = 4'h6;
    localparam logic [3:0] OP_EOR  = 4'h7;
    localparam logic [3:0] OP_NOT  = 4'h8;
    localparam logic [3:0] OP_NEG  = 4'h9;
    localparam logic [3:0] OP_NEGX = 4'hA;
    localparam logic [3:0] OP_CLR  = 4'hB;
    localparam logic [3:0] OP_TST  = 4'hC;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [D-1:0] c_a_masked, c_b_masked;         // Operands with above-size bits zeroed
    logic [D:0]   c_add_wide;                     // (D+1)-bit add: {0,a}+{0,b}+cin
    logic [D:0]   c_sub_wide;                     // (D+1)-bit sub: {0,a}-{0,b}-cin (dest-src)
    logic [D:0]   c_negsub_wide;                  // (D+1)-bit sub: {0,0}-{0,b}-cin (0-src)
    logic         c_a_msb, c_b_msb, c_r_msb;      // Sign bits at the selected size
    logic         c_is_add;                       // 1 for ADD/ADDX (vs. SUB/SUBX/NEG/NEGX/CMP)
    logic         c_is_sub_from_a;                // 1 for SUB/SUBX/CMP (a-b); 0 for NEG/NEGX (0-b)
    logic [D:0]   c_wide;                          // Selected (D+1)-bit adder/subtractor result
    logic [D-1:0] c_arith_result;                 // Size-masked arithmetic result
    logic         c_arith_c;                       // Carry/borrow-out at the selected size
    logic         c_arith_v;                       // Selected arithmetic overflow
    logic         c_arith_z;                       // Selected arithmetic zero flag
    logic         c_cin;                           // Carry/borrow-in (ADDX/SUBX/NEGX only)
    logic         c_logic_op;                      // AND/OR/EOR/NOT/CLR/TST select this result
                                                    // for N/Z (V=C=X=0 for all of them)
    logic [D-1:0] c_not_result;                    // Size-masked bitwise complement (NOT)
    logic         c_result_msb, c_result_z;        // o_result's sign/zero at the selected size

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Mask operands to the selected size so the shared (D+1)-bit adder's carry-out lands
    // at the right bit position regardless of byte/word/long (see module header). Kept
    // as continuous assigns (not always_comb) -- Icarus Verilog does not support constant
    // replication-based part-selects inside always processes.
    assign c_a_masked = (i_size == 2'b00) ? {{(D-8){1'b0}}, i_a[7:0]}
                      : (i_size == 2'b01) ? {{(D-16){1'b0}}, i_a[15:0]}
                                           : i_a;
    assign c_b_masked = (i_size == 2'b00) ? {{(D-8){1'b0}}, i_b[7:0]}
                      : (i_size == 2'b01) ? {{(D-16){1'b0}}, i_b[15:0]}
                                           : i_b;

    assign c_a_msb = (i_size == 2'b00) ? c_a_masked[7]
                    : (i_size == 2'b01) ? c_a_masked[15]
                                         : c_a_masked[D-1];
    assign c_b_msb = (i_size == 2'b00) ? c_b_masked[7]
                    : (i_size == 2'b01) ? c_b_masked[15]
                                         : c_b_masked[D-1];
    assign c_r_msb = (i_size == 2'b00) ? c_arith_result[7]
                    : (i_size == 2'b01) ? c_arith_result[15]
                                         : c_arith_result[D-1];
    assign c_arith_z = (c_arith_result == '0);

    assign c_is_add        = (i_op == OP_ADD) || (i_op == OP_ADDX);
    assign c_is_sub_from_a  = (i_op == OP_SUB) || (i_op == OP_SUBX) || (i_op == OP_CMP);

    assign c_cin = ((i_op == OP_ADDX) || (i_op == OP_SUBX) || (i_op == OP_NEGX)) ? i_x_in : 1'b0;

    assign c_add_wide    = {1'b0, c_a_masked} + {1'b0, c_b_masked} + {{D{1'b0}}, c_cin};
    assign c_sub_wide    = {1'b0, c_a_masked} - {1'b0, c_b_masked} - {{D{1'b0}}, c_cin};
    assign c_negsub_wide = {(D+1){1'b0}}      - {1'b0, c_b_masked} - {{D{1'b0}}, c_cin};

    // Select the relevant wide adder/subtractor, then extract the carry/borrow-out and
    // the size-masked result at the size-correct bit position -- not always bit D, since
    // a subtraction's borrow sign-extends into the unused upper bits above that point.
    assign c_wide = c_is_add ? c_add_wide : c_is_sub_from_a ? c_sub_wide : c_negsub_wide;

    assign c_arith_c = (i_size == 2'b00) ? c_wide[8]
                      : (i_size == 2'b01) ? c_wide[16]
                                           : c_wide[D];

    assign c_arith_result = (i_size == 2'b00) ? {{(D-8){1'b0}}, c_wide[7:0]}
                           : (i_size == 2'b01) ? {{(D-16){1'b0}}, c_wide[15:0]}
                                                : c_wide[D-1:0];

    // Overflow: add overflows when both operands share a sign that differs from the
    // result's; sub/neg overflow when the operands' signs differ (a vs b, or 0 vs b) and
    // the result's sign differs from the minuend's (a, or 0 for NEG/NEGX).
    assign c_arith_v = c_is_add
                       ? (~(c_a_msb ^ c_b_msb)) & (c_a_msb ^ c_r_msb)
                       : c_is_sub_from_a
                         ? (c_a_msb ^ c_b_msb) & (c_a_msb ^ c_r_msb)
                         : (1'b0 ^ c_b_msb) & (1'b0 ^ c_r_msb);

    assign c_logic_op = (i_op == OP_AND) || (i_op == OP_OR) || (i_op == OP_EOR) ||
                        (i_op == OP_NOT) || (i_op == OP_CLR) || (i_op == OP_TST);

    assign c_not_result = (i_size == 2'b00) ? {{(D-8){1'b0}}, ~c_b_masked[7:0]}
                        : (i_size == 2'b01) ? {{(D-16){1'b0}}, ~c_b_masked[15:0]}
                                             : ~c_b_masked;

    assign c_result_msb = (i_size == 2'b00) ? o_result[7]
                        : (i_size == 2'b01) ? o_result[15]
                                             : o_result[D-1];
    assign c_result_z   = (i_size == 2'b00) ? (o_result[7:0]  == 8'h00)
                        : (i_size == 2'b01) ? (o_result[15:0] == 16'h0000)
                                             : (o_result == '0);

    always_comb begin : RESULT_MUX
        case (i_op)
            OP_ADD, OP_SUB, OP_ADDX, OP_SUBX, OP_NEG, OP_NEGX, OP_CMP: o_result = c_arith_result;
            OP_AND:  o_result = c_a_masked & c_b_masked;
            OP_OR:   o_result = c_a_masked | c_b_masked;
            OP_EOR:  o_result = c_a_masked ^ c_b_masked;
            OP_NOT:  o_result = c_not_result;
            OP_CLR:  o_result = '0;
            OP_TST:  o_result = c_b_masked;                          // Not written back
            default: o_result = i_b;
        endcase
    end : RESULT_MUX

    assign o_n = c_logic_op ? c_result_msb : c_r_msb;
    assign o_z = c_logic_op ? c_result_z   : c_arith_z;
    assign o_v = c_logic_op ? 1'b0 : c_arith_v;
    assign o_c = c_logic_op ? 1'b0 : c_arith_c;
    assign o_x = (c_logic_op || (i_op == OP_CMP)) ? 1'b0 : c_arith_c;

endmodule : mot_68000_alu
`default_nettype wire
