//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Design Name:  MIPS I 32-bit alu
// Module Name:  alu
// Description:  All of the Addition and Subtraction Operations
// Dependencies:

//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module alu_add_subtract
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer   D = 32,             // Data Path width in bits.
    parameter integer   A = 32,             // Address Bus width in bits.
    parameter integer   R = 32,             // Register Count
    parameter integer   O = clog2(R),      // Register Address width in bits
    parameter bit       FAST_ADD = 1'b0     // 1: a prefix adder (alu_fast_add), 0: ripple carry
)  (//--------------------------------------//-------------------------------------------
    // Inputs from Registered Data Sources  // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [D-1:0] instruction,        // MIPS CPU instruction
    input  wire [A-1:0] program_counter,     // Program counter value
    input  wire [D-1:0] gpr_a,              // GPR a register read data.
    input  wire [D-1:0] gpr_b,              // GPR b register read data.
    input  wire [D-1:0] gpr_c,              // GPR c register read data.
    input  wire [D-1:0] gpr_h,              // Special Purpose Register Hi data.
    input  wire [D-1:0] gpr_l,              // Special Purpose Register Lo data.
    //--------------------------------------//-------------------------------------------
    // Outputs from Registered Data Sources // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg  [D-1:0] gpr_a_dat,          // GPR a register data output.
    output reg          gpr_a_val,          // GPR a register valid output.
    output reg  [D-1:0] gpr_b_dat,          // GPR b register data output.
    output reg          gpr_b_val,          // GPR b register valid output.
    output reg  [D-1:0] gpr_c_dat,          // GPR c register data output.
    output reg          gpr_c_val,          // GPR c register valid output.
    output reg  [D-1:0] gpr_h_dat,          // Special Purpose Register Hi data output.
    output reg          gpr_h_val,          // Special Purpose Register Hi valid output.
    output reg  [D-1:0] gpr_l_dat,          // Special Purpose Register Lo data output.
    output reg          gpr_l_val,          // Special Purpose Register Lo valid output.
    output reg          gpr_o_val,          // OverFlow Flag
    output reg          gpr_z_val           // zero Flag
);

    import mips32_1_hdl_pkg::*;


    //-----------------------------------------------------------------------------------
    // Local Net Declarations.
    //-----------------------------------------------------------------------------------
    reg          subtract;
    reg          signed_unsigned;
    reg  [D-1:0] a, b; 
    wire [D-1:0] c;
    wire         co;
    
    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Case Z definition
    // In the casez the don't-care value can represented by the question mark (?)
    // while the High-Impedence value is represented by the letter z (z).    
    always_comb begin
        if (instruction == {D{1'b0}}) begin
            a = {D{1'b0}};
            b = {D{1'b0}};
            subtract = 1'b0;
            signed_unsigned = 1'b0;
            {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
            {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
            {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
            {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
            {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
            {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
        end
        else begin
            casez(instruction) // synthesis full_case
                //-----------------------------------------------------------------------
                // Arithmetic
                //-----------------------------------------------------------------------
                {ADD_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, ADD_FUNC}: begin : ADD_INSTRUCTION
                    //-------------------------------------------------------------------
                    //    31    26 25  21 20    16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100000 | ADD
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|           
                    // [Name]         add Word (overflow)
                    // [Assembly]     ADD c, a, b
                    // [Operation]    {OF, GPR[c]} <- GPR[a] + GPR[b]
                    // [Description]  The 32-bit word value in GPR[a] is added to the
                    // 32-bit value in GPR[b] to produce a 32-bit result.
                    // • If the addition results in 32-bit 2’s complement arithmetic
                    //   overflow, the destination register is not modified and an 
                    //   Integer Overflow exception occurs.
                    // • If the addition does not overflow, the 32-bit result is placed
                    //   into GPR[c].
                    a = gpr_a;                                              // Operand A
                    b = gpr_b;                                              // Operand B
                    subtract = 1'b0;                                        // Addition
                    signed_unsigned = 1'b1;                                 // Signed Addition
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};                 // No change
                    {gpr_c_val, gpr_c_dat} = co ? {1'b0, gpr_c} : {1'b1, c};// Update
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    {gpr_o_val, gpr_z_val} = {1'(co), ~|gpr_c_dat};// Overflow and zero flags
                end : ADD_INSTRUCTION
                {ADDI_OP,  5'b?????, 5'b?????, 16'b????????????????}: begin : ADD_IMMEDIATE_SIGNED_INSTRUCTION
                    //-------------------------------------------------------------------
                    //    31    26 25   21 20   16 15               0
                    //   .--------.-------.-------.------------------.
                    // I | 001000 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ADD
                    //   '--------'-------'-------'------------------'
                    //      |6|      |5|     |5|         |16|
                    // [Name]        add Immediate Signed Word
                    // [Assembly]    ADDI b, a, Imm16
                    // [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
                    // [Description] The 16-bit immediate is sign-extended and added to 
                    // the contents of general register GPR[a] to form a 32-bit result. 
                    // The result is placed in general register GPR[b]. An overflow 
                    // exception occurs if the two highest order carry-out bits differ 
                    // (2’s-complement overflow). The destination register GPR[b] is not 
                    // modified when an integer overflow exception occurs.
                    a = gpr_a;                                              // Operand A
                    b = {{16{instruction[15]}}, instruction[15:0]};         // Operand B Sign Extension of immediate value
                    subtract = 1'b0;                                        // Addition
                    signed_unsigned = 1'b1;                                 // Signed Addition
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = co ? {1'b0, gpr_b} : {1'b1, c};// Update
                    {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};                 // No change
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    {gpr_o_val, gpr_z_val} = {co, c == 32'd0};              // Overflow and zero flags
                end : ADD_IMMEDIATE_SIGNED_INSTRUCTION
                {ADDIU_OP, 5'b?????, 5'b?????, 16'b????????????????}: begin : ADD_IMMEDIATE_UNSIGNED_INSTRUCTION
                    //-------------------------------------------------------------------
                    //    31    26 25   21 20   16 15               0
                    //   .--------.-------.-------.------------------.
                    // I | 001001 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ADDIU
                    //   '--------'-------'-------'------------------'
                    //      |6|      |5|     |5|         |16|
                    // [Name]        add Immediate Unsigned Word
                    // [Assembly]    ADDIU 
                    // [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
                    // [Description] The 16-bit signed immediate is added to the 32-bit value 
                    // in GPR[a] and the 32-bit arithmetic result is placed into GPR[b].
                    // No Integer Overflow exception occurs under any circumstances.
                    a = gpr_a;                                              // Operand A
                    b = {{16{instruction[15]}}, instruction[15:0]};         // Operand B Sign Extension of immediate value
                    subtract = 1'b0;                                        // Addition
                    signed_unsigned = 1'b0;                                 // Signed Addition
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = {1'b1, c};                     // Update
                    {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};                 // No change
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    {gpr_o_val, gpr_z_val} = {1'b0, c == 32'd0};            // Overflow and zero flags
                end : ADD_IMMEDIATE_UNSIGNED_INSTRUCTION
                {ADDU_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, ADDU_FUNC}: begin : ADD_UNSIGNED_INSTRUCTION
                    //-------------------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100001 | ADDU
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        add Unsigned Word
                    // [Assembly]    ADDU   c, a, b
                    // [Operation]   GPR[c] = GPR[a] + GPR[b]
                    // [Description] The 32-bit word value in GPR[b] is added to the 
                    // 32-bit value in GPR[a] and the 32-bit arithmetic result is placed
                    // into GPR[c].
                    // No Integer Overflow exception occurs under any circumstances.
                    a = gpr_a;                                              // Operand A
                    b = gpr_b;                                              // Operand B
                    subtract = 1'b0;                                        // Addition
                    signed_unsigned = 1'b0;                                 // Unsigned Addition
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};                 // No change
                    {gpr_c_val, gpr_c_dat} = {1'b1, c};                     // Update
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    {gpr_o_val, gpr_z_val} = {1'b0, c == 32'd0};            // zero flags
                end : ADD_UNSIGNED_INSTRUCTION
                {SUB_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, SUB_FUNC}: begin : SUB_INSTRUCTION
                    //-------------------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100010 | SUB
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        Subtraction with overflow
                    // [Assembly]    SUB  c, a, b
                    // [Operation]   GPR[c] = GPR[a] - GPR[b]
                    // [Description] The 32-bit word value in GPR[b] is subtracted from
                    // the 32-bit in GPR[a] to produce a 32-bit result. If subtraction
                    // results in 32-bit 2's complement arithmetic overflow, then the
                    // destination register is not modified and an Integer Overflow 
                    // exception occurs. If it does not overflow, the 32-bit result is 
                    // placed into GPR[c]
                    a = gpr_a;                                              // Operand A
                    b = gpr_b;                                              // Operand B
                    subtract = 1'b1;                                        // Subtract
                    signed_unsigned = 1'b1;                                 // Signed Subtraction
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};                 // No change
                    {gpr_c_val, gpr_c_dat} = co ? {1'b0, gpr_c} : {1'b1, c};// Update
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    {gpr_o_val, gpr_z_val} = {co, c == 32'd0};              // Overflow and zero flags
                end : SUB_INSTRUCTION
                {SUBU_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, SUBU_FUNC}: begin : SUB_UNSIGNED_INSTRUCTION
                    //-----------------------------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100011 | SUBU
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Name]        Subtraction Unsigned Word
                    // [Assembly]    SUBU c, a, b
                    // [Operation]   GPR[c] = GPR[a] - GPR[b]
                    // [Description] The 32-bit word value in GPR[b] is subtracted from 
                    // the 32-bit  value in GPR[a] and the 32-bit arithmetic result and 
                    // placed into GPR[c].
                    a = gpr_a;                                              // Operand A
                    b = gpr_b;                                              // Operand B
                    subtract = 1'b1;                                        // Subtract
                    signed_unsigned = 1'b0;                                 // Unsigned Subtraction
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};                 // No change
                    {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};                 // No change
                    {gpr_c_val, gpr_c_dat} = {1'b1, c};                     // Update
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                 // No change
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                 // No change
                    // No integer overflow exception occurs under any circumstance.
                    {gpr_o_val, gpr_z_val} = {1'b0, c == 32'd0};            // zero flags
                end : SUB_UNSIGNED_INSTRUCTION
                default: begin
                    a = {D{1'b0}};
                    b = {D{1'b0}};
                    subtract = 1'b0;
                    signed_unsigned = 1'b0;
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                    {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                    {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                    {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
                end
            endcase
        end
    end

    //---------------------------------------------------------------------------
    // Module Instances
    //---------------------------------------------------------------------------
    generate
        if (FAST_ADD) begin : g_fast_add
            wire [D-1:0] w_b = subtract ? ~b : b;
            wire         w_carry;
            alu_fast_add #(.D(D)) u_add
            (   .i_a(a), .i_b(w_b), .i_carry(subtract), .o_sum(c), .o_carry(w_carry));
            assign co = signed_unsigned ? (a[D-1] == w_b[D-1]) && (a[D-1] != c[D-1]) : w_carry;
        end
        else begin : g_add
            fixed_point_add_subtract
            #(  //----------------------------------//-----------------------------------
                // Parameters                       // Descriptions
                //----------------------------------//-----------------------------------
                .D              ( D               ), // Width of operands A, B, C in bits.
                .TOP            ( "ripple_carry_add")) // TOP to be used.
            u_fixed_point_add_subtract                 //
            (   //----------------------------------//-----------------------------------
                // Controls                         // Direction, Size & Descriptions
                //----------------------------------//-----------------------------------
                .subtract       ( subtract       ), // [I][1] Subtract operation select
                //----------------------------------//-----------------------------------
                // Inputs                           // Direction, Size & Descriptions
                //----------------------------------//-----------------------------------
                .a              ( a              ), // [I][N] Operand A
                .b              ( b              ), // [I][N] Operand B
                .ci             ( 1'b0           ), // [I][1] Carry In
                .signed_unsigned ( signed_unsigned), // [I][1] Signed/Unsigned
                //----------------------------------//-----------------------------------
                // Outputs                          // Direction, Size & Descriptions
                //----------------------------------//-----------------------------------
                .c              ( c              ), // [O][N] Result C
                .co             ( co             ));// [O][1] add Overflow
        end
    endgenerate

endmodule : alu_add_subtract
`default_nettype wire
