//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS I 32-bit alu
// Module Name:  ALUMultiplyDivide
// Description:  All of the multiply/divide instructions
// Dependencies:
// · fixed_point_divide.sv
// · fixed_point_multiply.sv
//-------------------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module alu_multiply_divide
#(  //--------------------------------------//-----------------------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//-----------------------------------------------------
    parameter integer   D = 32,             // Data Path width in bits.
    parameter integer   R = 32,             // Register Count
    parameter integer   O = clog2(R)       // Address width for GPR registers.
)  (//--------------------------------------//-----------------------------------------------------
    // Inputs from Registered Data Sources  // Description(s)
    //---------------------------------------//-----------------------------------------------------
    input  wire [D-1:0] instruction,        // Current instruction
    input  wire [D-1:0] program_counter,     // Current Program counter
    input  wire [D-1:0] gpr_a,              // General Purpose Register index A's data.
    input  wire [D-1:0] gpr_b,              // General Purpose Register index B's data.
    input  wire [D-1:0] gpr_c,              // General Purpose Register index C's data.
    input  wire [D-1:0] gpr_h,              // Special Purpose Register Hi data.
    input  wire [D-1:0] gpr_l,              // Special Purpose Register Lo data.
    //--------------------------------------//-----------------------------------------------------
    // Outputs from Registered Data Sources // Description(s)
    //--------------------------------------//-----------------------------------------------------    
    output reg  [D-1:0] gpr_a_dat,          // GPR a register write back data.
    output reg          gpr_a_val,          // GPR a register write back enable.
    output reg  [D-1:0] gpr_b_dat,          // GPR b register write back data.
    output reg          gpr_b_val,          // GPR b register write back enable.
    output reg  [D-1:0] gpr_c_dat,          // GPR c register write back data.
    output reg          gpr_c_val,          // GPR c register write back enable.
    output reg  [D-1:0] gpr_h_dat,          // GPR h register write back data.
    output reg          gpr_h_val,          // GPR h register write back enable.
    output reg  [D-1:0] gpr_l_dat,          // GPR l register write back data
    output reg          gpr_l_val,          // GPR l register write back enable
    output reg          gpr_o_val,          // GPR OverFlow flag 
    output reg          gpr_z_val           // GPR zero flag
);

    import mips32_1_hdl_pkg::*;

    //---------------------------------------------------------------------------------------------
    // Local Net Declarations.
    //---------------------------------------------------------------------------------------------
    reg  [  D-1:0] DIV_a, DIV_b;
    wire [  D-1:0] DIV_q;
    wire [  D-1:0] DIV_r;
    wire [2*D-1:0] DIV_c;
    reg  [  D-1:0] MUL_a, MUL_b;
    wire [2*D-1:0] MUL_c;
    reg            signed_unsigned;
    reg  [2*D-1:0] ACC_c;              // 64-bit accumulate result used by MADD/MADDU/MSUB/MSUBU

    //---------------------------------------------------------------------------------------------
    // Combintational Logic
    //---------------------------------------------------------------------------------------------
    // Case Z definition
    // In the casez the don't-care value can represented by the question mark (?)
    // while the High-Impedence value is represented by the letter z (z).
    always_comb begin
        DIV_a = {D{1'b0}};
        DIV_b = {D{1'b0}};
        MUL_a = {D{1'b0}};
        MUL_b = {D{1'b0}};
        signed_unsigned = 1'b0;
        ACC_c = {2*D{1'b0}};
        {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
        {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
        {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
        {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
        {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
        {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
        casez(instruction) // synthesis full_case
            {DIV_OP,   5'b?????, 5'b?????, 5'b00000, 5'b00000, DIV_FUNC}: begin : DIV_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31    26 25   21 20   16 15 11 10  6 5    0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | 00000 | 00000 | 011010 |  DIV
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|     |5|      |5|   |5|   |6|
                // [Name]        divide Word
                // [Assembly]    DIV  a, b
                // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
                // [Description] The 32-bit word value in GPR[a] is divided by the 32-bit
                // value in GPR[b], treating both operands as signed values.
                // The 32-bit quotient is placed into special ALULoOut and the 32-bit
                // remainder is placed into special alu Hi Out.
                // No arithmetic exception occurs under any circumstances.
                DIV_a = gpr_a;
                DIV_b = gpr_b;
                signed_unsigned = 1'b1;                                     // Signed division
                {gpr_h_val, gpr_h_dat} = {1'b1, DIV_c[2*D-1:D]};           // Hi = remainder
                {gpr_l_val, gpr_l_dat} = {1'b1, DIV_c[  D-1:0]};           // Lo = quotient
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : DIV_INSTRUCTION
            {DIVU_OP,  5'b?????, 5'b?????, 5'b00000, 5'b00000, DIVU_FUNC}: begin : DIVU_INSTRUCTION
                //-------------------------------------------------------------
                // divide (with overflow)
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | 00000 | 00000 | 011011 | DIVU
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|      |5|    |5|     |5|     |6|
                // [Name]        
                // [Assembly]    DIVU    a, b
                // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
                // [Description] divide register GPR[a] by register GPR[b]. Leave the
                // quotient in register lo and the remainder in register hi. Note that
                // if an operand is negative, the remainder is unspecified by the MIPS
                // architecture.
                DIV_a = gpr_a;
                DIV_b = gpr_b;
                signed_unsigned = 1'b0;                                     // Unsigned division
                {gpr_h_val, gpr_h_dat} = {1'b1, DIV_c[2*D-1:D]};           // Hi = remainder
                {gpr_l_val, gpr_l_dat} = {1'b1, DIV_c[  D-1:0]};           // Lo = quotient
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : DIVU_INSTRUCTION
            {MADD_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, MADD_FUNC}: begin : MADD_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 011100 | aaaaa | bbbbb | 00000 | 00000 | 000000 | MADD
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|      |5|    |5|     |5|     |6|
                // [Assembly]    MADD a, b
                // [Operation]   (Hi,Lo) = (Hi,Lo) + GPR[a] * GPR[b]  (signed)
                // [Description] Multiply GPR[a] by GPR[b] treating both as signed 32-bit
                // integers to produce a 64-bit product.  Add the product to the 64-bit
                // value formed by concatenating Hi and Lo.  Write the upper 32 bits of
                // the result to Hi and the lower 32 bits to Lo.
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b1;                                     // Signed multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                ACC_c = {gpr_h, gpr_l} + MUL_c;
                {gpr_h_val, gpr_h_dat} = {1'b1, ACC_c[2*D-1:D]};           // Hi = upper 32 bits
                {gpr_l_val, gpr_l_dat} = {1'b1, ACC_c[  D-1:0]};           // Lo = lower 32 bits
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MADD_INSTRUCTION
            {MADDU_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, MADDU_FUNC}: begin : MADDU_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 011100 | aaaaa | bbbbb | 00000 | 00000 | 000001 | MADDU
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|      |5|    |5|     |5|     |6|
                // [Assembly]    MADDU a, b
                // [Operation]   (Hi,Lo) = (Hi,Lo) + GPR[a] * GPR[b]  (unsigned)
                // [Description] Multiply GPR[a] by GPR[b] treating both as unsigned 32-bit
                // integers to produce a 64-bit product.  Add the product to the 64-bit
                // value formed by concatenating Hi and Lo.  Write the upper 32 bits of
                // the result to Hi and the lower 32 bits to Lo.
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b0;                                     // Unsigned multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                ACC_c = {gpr_h, gpr_l} + MUL_c;
                {gpr_h_val, gpr_h_dat} = {1'b1, ACC_c[2*D-1:D]};           // Hi = upper 32 bits
                {gpr_l_val, gpr_l_dat} = {1'b1, ACC_c[  D-1:0]};           // Lo = lower 32 bits
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MADDU_INSTRUCTION
            {MSUB_OP,   5'b?????, 5'b?????, 5'b?????, 5'b00000, MSUB_FUNC}: begin : MSUB_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 011100 | aaaaa | bbbbb | 00000 | 00000 | 000100 | MSUB
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|      |5|    |5|     |5|     |6|
                // [Assembly]    MSUB a, b
                // [Operation]   (Hi,Lo) = (Hi,Lo) - GPR[a] * GPR[b]  (signed)
                // [Description] Multiply GPR[a] by GPR[b] treating both as signed 32-bit
                // integers to produce a 64-bit product.  Subtract the product from the
                // 64-bit value formed by concatenating Hi and Lo.  Write the upper 32
                // bits of the result to Hi and the lower 32 bits to Lo.
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b1;                                     // Signed multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                ACC_c = {gpr_h, gpr_l} - MUL_c;
                {gpr_h_val, gpr_h_dat} = {1'b1, ACC_c[2*D-1:D]};           // Hi = upper 32 bits
                {gpr_l_val, gpr_l_dat} = {1'b1, ACC_c[  D-1:0]};           // Lo = lower 32 bits
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MSUB_INSTRUCTION
            {MSUBU_OP,   5'b?????, 5'b?????, 5'b?????, 5'b00000, MSUBU_FUNC}: begin : MSUBU_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 011100 | aaaaa | bbbbb | 00000 | 00000 | 000101 | MSUBU
                //   '--------'-------'-------'-------'-------'--------'
                //     |6|       |5|      |5|    |5|     |5|     |6|
                // [Assembly]    MSUBU a, b
                // [Operation]   (Hi,Lo) = (Hi,Lo) - GPR[a] * GPR[b]  (unsigned)
                // [Description] Multiply GPR[a] by GPR[b] treating both as unsigned 32-bit
                // integers to produce a 64-bit product.  Subtract the product from the
                // 64-bit value formed by concatenating Hi and Lo.  Write the upper 32
                // bits of the result to Hi and the lower 32 bits to Lo.
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b0;                                     // Unsigned multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                ACC_c = {gpr_h, gpr_l} - MUL_c;
                {gpr_h_val, gpr_h_dat} = {1'b1, ACC_c[2*D-1:D]};           // Hi = upper 32 bits
                {gpr_l_val, gpr_l_dat} = {1'b1, ACC_c[  D-1:0]};           // Lo = lower 32 bits
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0};
            end : MSUBU_INSTRUCTION
            {MUL_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, MUL_FUNC}: begin : MUL_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31 26 25 21 20 16 15 11 10  6 5    0
                //   .-----.-----.-----.-----.-----.------.
                // R | x00 |  a  |  b  |  c  | 0x0 | 0x18 | MUL (multiply)
                //   '-----'-----'-----'-----'-----'------'
                //     |6|   |5|   |5|   |5|   |5|   |6|
                // [Assembly]    MUL		c, a, b
                // [Operation]   GPR[c] = GPR[a] * GPR[b]
                // [Description]
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b1;                                     // Signed multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b1, MUL_c[D-1:0]};             // Low word to GPR[c]
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};                     // MUL does not modify Hi
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};                     // MUL does not modify Lo
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
            end : MUL_INSTRUCTION
            {MULT_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, MULT_FUNC}: begin : MULT_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31 26 25 21 20 16 15 11 10  6 5    0
                //   .-----.-----.-----.-----.-----.------.
                // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MULT (multiply)
                //   '-----'-----'-----'-----'-----'------'
                //     |6|   |5|   |5|   |5|   |5|   |6|
                // [Assembly]   MULT a, b
                // [Operation]  (Hi,Lo) = GPR[a] * GPR[b]
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b1;                                     // Signed multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                {gpr_h_val, gpr_h_dat} = {1'b1, MUL_c[2*D-1:D]};           // Hi = upper word
                {gpr_l_val, gpr_l_dat} = {1'b1, MUL_c[  D-1:0]};           // Lo = lower word
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
            end : MULT_INSTRUCTION
            {MULTU_OP, 5'b?????, 5'b?????, 5'b?????, 5'b00000, MULTU_FUNC}: begin : MULTU_INSTRUCTION
                //-----------------------------------------------------------------------
                //    31 26 25 21 20 16 15 11 10  6 5    0
                //   .-----.-----.-----.-----.-----.------.
                // R | 0x0 |  a |   b  | 0x0 | 0x0 | 0x19 |  MULTU (multiply Unsigned)
                //   '-----'-----'-----'-----'-----'------'
                //     |6|   |5|   |5|   |5|   |5|   |6|
                // [Assembly]    MULTU	a, b
                // [Operation]   (Hi,Lo) = GPR[a] * GPR[b]
                // [Description] multiply registers GRP[a] and GPR[b]. Leave the low-
                // order word of the product in register lo and the high-order word in
                // register hi.
                MUL_a = gpr_a;
                MUL_b = gpr_b;
                signed_unsigned = 1'b0;                                     // Unsigned multiply
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                {gpr_h_val, gpr_h_dat} = {1'b1, MUL_c[2*D-1:D]};           // Hi = upper word
                {gpr_l_val, gpr_l_dat} = {1'b1, MUL_c[  D-1:0]};           // Lo = lower word
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
            end : MULTU_INSTRUCTION
            //---------------------------------------------------------------------------
            // Moves from and to Hi and Lo. gpr_h and gpr_l arrive forwarded from EX, so a
            // move right after a multiply or divide sees its result.
            //    31    26 25   21 20   16 15   11 10    6 5      0
            //   .--------.-------.-------.-------.-------.--------.
            // R | 000000 | 00000 | 00000 | ccccc | 00000 | 010000 | MFHI c      GPR[c] ← Hi
            // R | 000000 | aaaaa | 00000 | 00000 | 00000 | 010001 | MTHI a      Hi ← GPR[a]
            // R | 000000 | 00000 | 00000 | ccccc | 00000 | 010010 | MFLO c      GPR[c] ← Lo
            // R | 000000 | aaaaa | 00000 | 00000 | 00000 | 010011 | MTLO a      Lo ← GPR[a]
            //   '--------'-------'-------'-------'-------'--------'
            //---------------------------------------------------------------------------
            {MFHI_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MFHI_FUNC}: begin : MFHI_INSTRUCTION
                {gpr_c_val, gpr_c_dat} = {1'b1, gpr_h};
            end : MFHI_INSTRUCTION
            {MTHI_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MTHI_FUNC}: begin : MTHI_INSTRUCTION
                {gpr_h_val, gpr_h_dat} = {1'b1, gpr_a};
            end : MTHI_INSTRUCTION
            {MFLO_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MFLO_FUNC}: begin : MFLO_INSTRUCTION
                {gpr_c_val, gpr_c_dat} = {1'b1, gpr_l};
            end : MFLO_INSTRUCTION
            {MTLO_OP,  5'b?????, 5'b?????, 5'b?????, 5'b?????, MTLO_FUNC}: begin : MTLO_INSTRUCTION
                {gpr_l_val, gpr_l_dat} = {1'b1, gpr_a};
            end : MTLO_INSTRUCTION
            default: begin
                DIV_a = {D{1'b0}};
                DIV_b = {D{1'b0}};
                MUL_a = {D{1'b0}};
                MUL_b = {D{1'b0}};
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
            end
        endcase
    end

    //---------------------------------------------------------------------------------------------
    // Module Instances
    //---------------------------------------------------------------------------------------------
    fixed_point_multiply
    #(  //-------------------------------//--------------------------------------------------------
        // Parameter(s)                  // Description(s)
        //-------------------------------//--------------------------------------------------------
        .D          ( D               )) // Width of operands A, B, C in bits.
    u_fixed_point_multiply                 //
    (   //-------------------------------//--------------------------------------------------------
        // Arithmetic Inputs             // Direction, Size & Description(s)
        //-------------------------------//--------------------------------------------------------
        .a          ( MUL_a           ), // [I][N] Operand A for a * b operation.
        .b          ( MUL_b           ), // [I][N] Operand A for a * b operation.
        .signed_unsigned( signed_unsigned ), // [I][1] Signed indicator
        //-------------------------------//--------------------------------------------------------
        // Arithmetic Outputs            // Direction, Size & Description(s)
        //-------------------------------//--------------------------------------------------------
        .c          ( MUL_c           ));// [O][2N] C for c = a * b operation.

    assign DIV_c = {DIV_r, DIV_q};

    fixed_point_divide
    #(  //-------------------------------//--------------------------------------------------------
        // Parameter(s)                  // Description(s)
        //-------------------------------//--------------------------------------------------------
        .D          ( D               )  // Width of data in bits.
    )                                    //
    u_fixed_point_divide                   //
    (   //-------------------------------//--------------------------------------------------------
        // Arithmetic Inputs             // Direction, Size & Description(s)
        //-------------------------------//--------------------------------------------------------
        .dividend   ( DIV_a           ), // [I][N] Operand A for c = a / b operation.
        .divisor    ( DIV_b           ), // [I][N] Operand B for c = a / b operation.
        .signed_unsigned( signed_unsigned ), // [I][1] Signed indicator
        //-------------------------------//-------------------------------------------------------
        // Arithmetic Outputs            // Direction, Size & Description(s)
        //-------------------------------//-------------------------------------------------------
        .quotient   ( DIV_q           ), // [O][N] Quotient
        .remainder  ( DIV_r           )  // [O][N] Remainder
    );

endmodule : alu_multiply_divide
`default_nettype wire
