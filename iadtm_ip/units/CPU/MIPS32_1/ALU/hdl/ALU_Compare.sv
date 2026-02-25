



module ALU_Compare
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer   D = 32,             // Data Path width in bits.
    parameter integer   S = $clog2(D),      // Shift amount width in bits.
    parameter integer   R = 32,             // Register Count
    parameter integer   O = $clog2(D)       // Output width for count results
)  (//--------------------------------------//---------------------------------
    // Inputs from Registered Data Sources  // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] Instruction,        // Current Instruction Register
    input  wire [D-1:0] ProgramCounter,     // Current Program Counter
    input  wire [D-1:0] GPR_a,              // Current GPR a register read data.
    input  wire [D-1:0] GPR_b,              // Current GPR b register read data.
    input  wire [D-1:0] GPR_c,              // Current GPR c register read data.
    input  wire [D-1:0] GPR_h,              // Current Special Purpose Register Hi data.
    input  wire [D-1:0] GPR_l,              // Current Special Purpose Register Lo data.
    //--------------------------------------//---------------------------------
    // Outputs from Registered Data Sources // Descriptions
    //--------------------------------------//---------------------------------
    output reg  [D-1:0] GPR_a_dat,          // GPR a register data.
    output reg          GPR_a_val,          // GPR a register valid.
    output reg  [D-1:0] GPR_b_dat,          // GPR b register data.
    output reg          GPR_b_val,          // GPR b register valid.
    output reg  [D-1:0] GPR_c_dat,          // GPR c register data.
    output reg          GPR_c_val,          // GPR c register valid.
    output reg  [D-1:0] GPR_h_dat,          // GPR h register data.
    output reg          GPR_h_val,          // GPR h register valid.
    output reg  [D-1:0] GPR_l_dat,          // GPR l register data.
    output reg          GPR_l_val,          // GPR l register valid.
    output reg          GPR_o_val,          // OverFlow Flag
    output reg          GPR_z_val           // Zero Flag
);

    import MIPS32_1_hdl_pkg::*;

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
    assign signed_extended_immediate =  {{16{Instruction[15]}}, Instruction[`IMMEDIATE_LOC]};
    
    always_comb
        if (Instruction == {D{1'b0}}) begin
            a = {D{1'b0}};
            b = {D{1'b0}};
            {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};
            {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b};
            {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c};
            {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};
            {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};
            {GPR_o_val, GPR_z_val} = {1'b0, 1'b0 };
        end
        // Case Z definition
        // In the casez the don't-care value can represented by the question mark (?)
        // while the High-Impedence value is represented by the letter z (z).        
        else casez(Instruction)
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
                // Compare the contents of GPR rs and GPR rt as signed integers
                // and record the Boolean result of the comparison in GPR rd.
                // If GPR rs is less than GPR rt the result is 1 (true),
                // otherwise 0 (false).
                // The arithmetic comparison does not cause an Integer Overflow
                // exception.
                a = GPR_a;                              // Assign GPR a to a
                b = GPR_b;                              // Assign GPR b to b
                signed_unsigned = 1'b1;                 // Set signed flag
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a}; // No change
                {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b}; // No change
                {GPR_c_val, GPR_c_dat} = {1'b1, 31'd0, lt};
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h}; // No change
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l}; // No change
                {GPR_o_val, GPR_z_val} = {1'b0, 1'(GPR_c_dat == {D{1'b0}})};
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
                // Compare the contents of GPR[a] and the 16-bit signed
                // immediate as signed integer and record the Boolean result of
                // the comparison in GPR[c]. If GPR[a] is less than immediate
                // the result is 1 (true), otherwise 0 (false).
                a = GPR_a;                                  // Assign GPR a to a
                b = signed_extended_immediate;              // Assign immediate value to b
                signed_unsigned = 1'b1;                     // Set signed flag
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};     // No change
                {GPR_b_val, GPR_b_dat} = {1'b1, 31'd0, lt}; // Results from comparison
                {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c};     // No change
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};     // No change
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};     // No change
                {GPR_o_val, GPR_z_val} = {1'b0, 1'(GPR_b_dat == 32'd0)};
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
                // [Description] Compare the contents of GPR[a] and the sign-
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
                a = GPR_a;                                  // Assign GPR a to a
                b = signed_extended_immediate;              // Assign immediate value to b
                signed_unsigned = 1'b0;                     // Set signed flag
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};     // No change
                {GPR_b_val, GPR_b_dat} = {1'b1, 31'd0, lt}; // Results from comparison
                {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c};     // No change
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};     // No change
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};     // No change
                {GPR_o_val, GPR_z_val} = {1'b0, 1'(GPR_b_dat == 32'd0)};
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
                // Compare the contents of GPR rs and GPR rt as signed integers
                // and record the Boolean result of the comparison in GPR[c]. 
                // If GPR[a] is less than GPR[b] the result is 1 (true), 
                // otherwise 0 (false).
                // - The arithmetic comparison does not cause an Integer 
                // Overflow exception
                a = GPR_a;                              // Assign GPR a to a
                b = GPR_b;                              // Assign GPR b to b
                signed_unsigned = 1'b0;                 // Set unsigned flag
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a}; // No change
                {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b}; // No change
                {GPR_c_val, GPR_c_dat} = {1'b1, 31'd0, lt};
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h}; // No change
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l}; // No change
                {GPR_o_val, GPR_z_val} = {1'b0, 1'(GPR_c_dat == {D{1'b0}})};
            end : SET_ON_LESS_THAN_UNSIGNED_INSTRUCTION
            default: begin
                a = {D{1'b0}};
                b = {D{1'b0}};
                signed_unsigned = 1'b0;
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};
                {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b};
                {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c};
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};
                {GPR_o_val, GPR_z_val} = {1'b0, 1'b0 };
            end
            endcase


    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    FixedPointCompare
    #(  //------------------------------------//-------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//-------------------------------
        .D               ( D               )) // Input width in bits
    u_FixedPointCompare                       //-------------------------------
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

endmodule : ALU_Compare
`default_nettype wire
