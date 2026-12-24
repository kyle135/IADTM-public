// Author: Kyle D. Gilsdorf




import math_common_pkg::clog2;
module alu_compare
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer   D = 32,             // Data Path width in bits.
    parameter integer   S = clog2(D),      // Shift amount width in bits.
    parameter integer   R = 32,             // Register Count
    parameter integer   O = clog2(D),      // Output width for count results
    parameter bit       FAST_ADD = 1'b0     // 1: compare with a prefix adder (alu_fast_add)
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
    //--------------------------------------//---------------------------------
    // Outputs from Registered Data Sources // Descriptions
    //--------------------------------------//---------------------------------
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


    //-------------------------------------------------------------------------
    // Local Net Declarations.
    //-------------------------------------------------------------------------
    reg  [D-1:0] a;                         // GPR a register data.
    reg  [D-1:0] b;                         // GPR b register data.
    reg          signed_unsigned;           // Signed/Unsigned flag
    wire [D-1:0] signed_extended_immediate; // Signed extended immediate value
    wire         lt;                        // Less Than flag
    wire         eq;                        // Equal flag
    wire         gt;                        // Greater Than flag

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign signed_extended_immediate =  {{16{instruction[ImmediateSiz-1]}}, instruction[ImmediateSiz-1:0]};
    
    always_comb
        if (instruction == {D{1'b0}}) begin
            a = {D{1'b0}};
            b = {D{1'b0}};
            signed_unsigned = 1'b0;
            {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
            {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
            {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
            {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
            {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
            {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
        end
        // Case Z definition
        // In the casez the don't-care value can represented by the question mark (?)
        // while the High-Impedence value is represented by the letter z (z).        
        else casez(instruction) // synthesis full_case
            //-----------------------------------------------------------------
            // Arithmetic
            //-----------------------------------------------------------------
            {SLT_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, SLT_FUNC}: begin : SET_ON_LESS_THAN_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 101010 | SLT
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|     |6|
                // [Name]        Set On Less Than
                // [Assembly]    SLT c, a, b
                // [Operation]   GPR[c] = (GPR[a] < GPR[b]) ? 1 : 0
                // [Description]
                // compare the contents of GPR rs and GPR rt as signed integers
                // and record the Boolean result of the comparison in GPR rd.
                // If GPR rs is less than GPR rt the result is 1 (true),
                // otherwise 0 (false).
                // The arithmetic comparison does not cause an Integer Overflow
                // exception.
                a = gpr_a;                              // Assign GPR a to a
                b = gpr_b;                              // Assign GPR b to b
                signed_unsigned = 1'b1;                 // Set signed flag
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a}; // No change
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b}; // No change
                {gpr_c_val, gpr_c_dat} = {1'b1, 31'd0, lt};
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h}; // No change
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l}; // No change
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(gpr_c_dat == {D{1'b0}})};
            end : SET_ON_LESS_THAN_INSTRUCTION
            // SLTI     Set on Less Than Immediate
            {SLTI_OP,   5'b?????, 5'b?????, 16'b????_????_????_????}: begin : SET_ON_LESS_THAN_IMMEDIATE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15               0
                //   .--------.-------.-------.------------------.
                // I | 001010 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTI
                //   '--------'-------'-------'------------------'
                //      |6|      |5|     |5|         |16|
                // [Name]        Set On Less Than Immediate
                // [Assembly]    SLTI b, a, immediate
                // [Operation]   GPR[b] <- (GPR[a] < immediate)
                // [Description]
                // compare the contents of GPR[a] and the 16-bit signed
                // immediate as signed integer and record the Boolean result of
                // the comparison in GPR[c]. If GPR[a] is less than immediate
                // the result is 1 (true), otherwise 0 (false).
                a = gpr_a;                                  // Assign GPR a to a
                b = signed_extended_immediate;              // Assign immediate value to b
                signed_unsigned = 1'b1;                     // Set signed flag
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};     // No change
                {gpr_b_val, gpr_b_dat} = {1'b1, 31'd0, lt}; // Results from comparison
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};     // No change
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};     // No change
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};     // No change
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(gpr_b_dat == 32'd0)};
            end : SET_ON_LESS_THAN_IMMEDIATE_INSTRUCTION
            {SLTIU_OP,   5'b?????, 5'b?????, 16'b????_????_????_????}: begin : SET_ON_LESS_THAN_IMMEDIATE_UNSIGNED_INSTRUCTION
                //-----------------------------------------------------------------------------
                //    31    26 25   21 20   16 15  0
                //   .--------.-------.-------.------------------.
                // I | 001011 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTI
                //   '--------'-------'-------'------------------'
                //      |6|      |5|     |5|           |16|
                // [Name]        Set On Less Than Immediate Unsigned
                // [Assembly]    SLTIU a, c, immediate
                // [Operation]   c = (a < i)
                // [Description] compare the contents of GPR[a] and the sign-
                // extended 16-bit immediate as unsigned integers and record 
                // the Boolean result of the comparison in GPR[b]. If GPR[a] is
                // less than immediate the result is 1 (true), otherwise 0 
                // (false). Because the 16-bit immediate is sign-extended 
                // before comparison, the instruction is able to represent the 
                // smallest or largest unsigned numbers. The representable 
                // values are at the minimum [0, 32767] or maximum 
                // [max_unsigned-32767, max_unsigned] end of the unsigned range.
                // The arithmetic comparison does not cause an Integer Overflow
                // exception.
                a = gpr_a;                                  // Assign GPR a to a
                b = signed_extended_immediate;              // Assign immediate value to b
                signed_unsigned = 1'b0;                     // Set signed flag
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};     // No change
                {gpr_b_val, gpr_b_dat} = {1'b1, 31'd0, lt}; // Results from comparison
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};     // No change
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};     // No change
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};     // No change
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(gpr_b_dat == 32'd0)};
            end : SET_ON_LESS_THAN_IMMEDIATE_UNSIGNED_INSTRUCTION
            {SLTU_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, SLTU_FUNC}: begin : SET_ON_LESS_THAN_UNSIGNED_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15    11 10    6 5           0
                //   .--------.-------.-------.--------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | cccccc | 00000 | 101011 | SLT
                //   '--------'-------'-------'--------'-------'--------'
                //      |6|     |5|      |5|      |5|     |5|     |6|
                // [Name]        Set On Less Than Unsigned
                // [Assembly]    SLTU c, a, b
                // [Operation]   c = a < b
                // [Description]
                // compare the contents of GPR rs and GPR rt as signed integers
                // and record the Boolean result of the comparison in GPR[c]. 
                // If GPR[a] is less than GPR[b] the result is 1 (true), 
                // otherwise 0 (false).
                // - The arithmetic comparison does not cause an Integer 
                // Overflow exception
                a = gpr_a;                              // Assign GPR a to a
                b = gpr_b;                              // Assign GPR b to b
                signed_unsigned = 1'b0;                 // Set unsigned flag
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a}; // No change
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b}; // No change
                {gpr_c_val, gpr_c_dat} = {1'b1, 31'd0, lt};
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h}; // No change
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l}; // No change
                {gpr_o_val, gpr_z_val} = {1'b0, 1'(gpr_c_dat == {D{1'b0}})};
            end : SET_ON_LESS_THAN_UNSIGNED_INSTRUCTION
            default: begin
                a = {D{1'b0}};
                b = {D{1'b0}};
                signed_unsigned = 1'b0;
                {gpr_a_val, gpr_a_dat} = {1'b0, gpr_a};
                {gpr_b_val, gpr_b_dat} = {1'b0, gpr_b};
                {gpr_c_val, gpr_c_dat} = {1'b0, gpr_c};
                {gpr_h_val, gpr_h_dat} = {1'b0, gpr_h};
                {gpr_l_val, gpr_l_dat} = {1'b0, gpr_l};
                {gpr_o_val, gpr_z_val} = {1'b0, 1'b0 };
            end
            endcase


    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    generate
        if (FAST_ADD) begin : g_fast_compare
            // a - b: no carry out when a < b, with the sign bits inverted for a signed compare.
            // Only lt is used here
            wire w_ge;
            alu_fast_add #(.D(D)) u_subtract
            (   .i_a({a[D-1] ^ signed_unsigned, a[D-2:0]}), .i_b(~{b[D-1] ^ signed_unsigned, b[D-2:0]}),
                .i_carry(1'b1), .o_sum(), .o_carry(w_ge));
            assign lt = !w_ge;
            assign eq = (a == b);
            assign gt = w_ge && !eq;
        end
        else begin : g_compare
            fixed_point_compare
            #(  //------------------------------------//-------------------------------
                // Parameters                         // Descriptions
                //------------------------------------//-------------------------------
                .D               ( D               )) // Input width in bits
            u_fixed_point_compare                       //-------------------------------
            (   //------------------------------------//-------------------------------
                // Inputs                             // Direction, Size & Descriptions
                //------------------------------------//-------------------------------
                .a               ( a               ), // [I][N] Input vector
                .b               ( b               ), // [I][N] Input vector
                .signed_unsigned ( signed_unsigned ), // [I][1] Signed comparison
                //------------------------------------//-------------------------------
                // Outputs                            // Direction, Size & Descriptions
                //------------------------------------//-------------------------------
                .gt              ( gt              ), // [O][1] Greater than
                .eq              ( eq              ), // [O][1] Equal
                .lt              ( lt              ));// [O][1] Less than
        end
    endgenerate

endmodule : alu_compare
`default_nettype wire
