//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS I 32-bit alu
// Module Name:  alu
// Description:
// Dependencies:

// · count_leading_zeros.sv
// · count_leading_ones.sv
//-----------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module alu_count
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer   D = 32,             // Data Path width in bits.
    parameter integer   S = clog2(D),      // Shift amount width in bits.
    parameter integer   R = 32,             // Register Count
    parameter integer   O = clog2(D+1)     // Output width for count results (0..D)
)  (//--------------------------------------//---------------------------------
    // Inputs from Registered Data Sources  // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] instruction,        // Current instruction Register
    input  wire [D-1:0] program_counter,     // Current Program counter
    input  wire [D-1:0] gpr_a,              // Current GPR a register read data.
    input  wire [D-1:0] gpr_b,              // Current GPR b register read data.
    input  wire [D-1:0] gpr_c,              // Current GPR c register read data.
    input  wire [D-1:0] gpr_h,              // Current Special Purpose Register Hi data.
    input  wire [D-1:0] gpr_l,              // Current Special Purpose Register Lo data.
    //--------------------------------------//-----------------------------------------------------
    // Outputs from Registered Data Sources // Descriptions
    //--------------------------------------//-----------------------------------------------------
    output reg  [D-1:0] gpr_a_dat,          // GPR a register data.
    output reg          gpr_a_val,          // GPR a register valid.
    output reg  [D-1:0] gpr_b_dat,          // GPR b register data.
    output reg          gpr_b_val,          // GPR b register valid.
    output reg  [D-1:0] gpr_c_dat,          // GPR c register data.
    output reg          gpr_c_val,          // GPR c register valid.
    output reg  [D-1:0] gpr_h_dat,          // GPR h register data.
    output reg          gpr_h_val,          // GPR h register valid.
    output reg  [D-1:0] gpr_l_dat,          // GPR l register data.
    output reg          gpr_l_val,          // GPR l register valid.
    output reg          gpr_o_val,          // OverFlow Flag
    output reg          gpr_z_val           // zero Flag
);

    import mips32_1_hdl_pkg::*;



    //-----------------------------------------------------------------------------------
    // Local Net Declarations.
    //-----------------------------------------------------------------------------------
    reg  [D-1:0] CLO_a;
    wire [O-1:0] CLO_c;
    reg  [D-1:0] CLZ_a;
    wire [O-1:0] CLZ_c;


    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------

    // Case Z definition
    // In the casez the don't-care value can represented by the question mark (?)
    // while the High-Impedence value is represented by the letter z (z).
    always_comb begin
        if (instruction == {D{1'b0}}) begin
            CLO_a = {D{1'b0}};
            CLZ_a = {D{1'b0}};
            {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
            {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
            {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
            {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
            {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
            {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
        end
        else begin
            casez(instruction) // synthesis full_case
                {CLO_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, CLO_FUNC}: begin : COUNT_LEADING_ONES_INSTRUCTION
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100001 | CLO
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Assembly]    CLO  c, a
                    // [Operation]   GPR[c] = count_leading_ones(GPR[a])
                    // [Description] Bits 31..0 of GPR[a] are scanned from most
                    // significant to least significant bit. The number of
                    // leading ones is counted and the result is written to 
                    // GPR[c]. If all of bits 31..0 were set in GPR[a], the 
                    // result written to GPR[c] is 32.
                    // [Restrictions]
                    // To be compliant with the MIPS32 and MIPS64 Architecture,
                    // software must place the same GPR number in both the 
                    // GPR[b] and GPR[c] fields of the instruction. The 
                    // operation of the instruction is UNPREDICTABLE if the rt 
                    // and GPR[c] fields of the instruction contain different 
                    // values.
                    CLO_a = gpr_a;
                    CLZ_a = {D{1'b0}};
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                    {gpr_b_val, gpr_b_dat} = (&gpr_a) ? {1'b1, 32'd32} : {1'b1, 32'(CLO_c)};
                    {gpr_c_val, gpr_c_dat} = (&gpr_a) ? {1'b1, 32'd32} : {1'b1, 32'(CLO_c)};
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                    {gpr_o_val, gpr_z_val} = {1'b0, 1'(~&gpr_a) & (CLO_c == 0)};
                end : COUNT_LEADING_ONES_INSTRUCTION
                {CLZ_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, CLZ_FUNC}: begin : COUNT_LEADING_ZEROS_INSTRUCTION
                    //---------------------------------------------------------
                    //    31    26 25   21 20   16 15   11 10    6 5      0
                    //   .--------.-------.-------.-------.-------.--------.
                    // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100010 | CLZ
                    //   '--------'-------'-------'-------'-------'--------'
                    //      |6|      |5|     |5|     |5|     |5|     |6|
                    // [Assembly]    CLZ  c, a
                    // [Operation]   GPR[c] = count_leading_zeros(GPR[a])
                    // [Description] Bits 31..0 of GPR[a] are scanned from most
                    // significant to least significant bit. The number of 
                    // leading zeros is counted and the result is written to 
                    // GPR[c]. If no bits were set in GPR[a], the result 
                    // written to GPR[b] is 32.
                    CLO_a = {D{1'b0}};
                    CLZ_a = gpr_a;
                    {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                    {gpr_b_val, gpr_b_dat} = (~|gpr_a) ? {1'b1, 32'd32} : {1'b1, 32'(CLZ_c)};
                    {gpr_c_val, gpr_c_dat} = (~|gpr_a) ? {1'b1, 32'd32} : {1'b1, 32'(CLZ_c)};
                    {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                    {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                    {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
                end : COUNT_LEADING_ZEROS_INSTRUCTION
                default: begin
                    CLO_a = {D{1'b0}};
                    CLZ_a = {D{1'b0}};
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

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------
    fixed_point_count_leading_zeros
    #(  //--------------------------------//-----------------------------------
        // Parameters                     // Descriptions
        //--------------------------------//-----------------------------------
        .D        ( D                  )) // Width of operands A, B, C in bits.
    u_fixed_point_count_leading_zeros         //-----------------------------------
    (   //--------------------------------//-----------------------------------
        // Inputs                         // Descriptions
        //--------------------------------//-----------------------------------
        .a        ( CLZ_a              ), // [I][D] Operand A
        //--------------------------------//-----------------------------------
        // Outputs                        // Descriptions
        //--------------------------------//-----------------------------------
        .c        ( CLZ_c              ));// [O][O] Result C

    fixed_point_count_leading_ones
    #(  //--------------------------------//-----------------------------------
        // Parameters                     // Descriptions
        //--------------------------------//-----------------------------------
        .D        ( D                  )) // Datapath width in bits.
    u_fixed_point_count_leading_ones
    (   //--------------------------------//-----------------------------------
        // Inputs                         // Descriptions
        //--------------------------------//-----------------------------------
        .a        ( CLO_a              ), // [I][D] Operand A
        //--------------------------------//-----------------------------------
        // Outputs                        // Descriptions
        //--------------------------------//-----------------------------------
        .c        ( CLO_c              ));// [O][O] Result C

endmodule : alu_count
`default_nettype wire
