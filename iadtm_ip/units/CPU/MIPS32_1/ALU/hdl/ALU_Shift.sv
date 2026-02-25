//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS I 32-bit ALU
// Module Name:  ALUShift
// Description:  All of the shift operations
// Dependencies: 
// · BitWiseShiftLeft.sv
// · BitWiseShiftRight.sv
//-----------------------------------------------------------------------------
`default_nettype none
module ALU_Shift
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-------------------------------------
    parameter integer   D = 32,         // Data Path width in bits.
    parameter integer   R = 32,         // Register Count
    parameter integer   O = $clog2(R)   // Address width for GPR registers.
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] Instruction,    // Current Instruction
    input  wire [D-1:0] ProgramCounter, // Current Program Counter
    input  wire [D-1:0] GPR_a,          // Current GPR a register read data.
    input  wire [D-1:0] GPR_b,          // Current GPR b register read data.
    input  wire [D-1:0] GPR_c,          // Current GPR c register read data.
    input  wire [D-1:0] GPR_h,          // Current GPR h register read data.
    input  wire [D-1:0] GPR_l,          // Current GPR l register read data.
    //----------------------------------//-------------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//-------------------------------------
    output  reg [D-1:0] GPR_a_dat,      // Next GPR a register write back data.
    output  reg         GPR_a_val,      // GPR a register write back enable.
    output  reg [D-1:0] GPR_b_dat,      // Next GPR b register write back data.
    output  reg         GPR_b_val,      // GPR b register write back enable.
    output  reg [D-1:0] GPR_c_dat,      // Next GPR c register write back data.
    output  reg         GPR_c_val,      // GPR c register write back enable.
    output  reg [D-1:0] GPR_h_dat,      // Next GPR hi register write back data.
    output  reg         GPR_h_val,      // GPR hi register write back enable.
    output  reg [D-1:0] GPR_l_dat,      // Next GPR low register write back data.
    output  reg         GPR_l_val,      // GPR low register write back enable.
    output  reg         GPR_o_val,      // GPR OverFlow flag.
    output  reg         GPR_z_val       // GPR Zero flag.
);

    import MIPS32_1_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter SHIFT_LEFT = 1'b0;
    parameter SHIFT_RIGHT = 1'b1;
    
    parameter SHIFT_LOGICAL = 2'b00;
    parameter SHIFT_ARITHMETIC = 2'b01;
    parameter SHIFT_CIRCULAR = 2'b10;

    //-------------------------------------------------------------------------
    // Local Net Declarations.
    //-------------------------------------------------------------------------
    reg  [D-1:0] a;
    wire [D-1:0] c;
    reg          shift_direction;
    reg  [  4:0] shift_amount;
    reg  [  1:0] shift_type;

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    // Case Z definition
    // In the casez the don't-care value can represented by the question mark (?)
    // while the High-Impedence value is represented by the letter z (z).
    always_comb begin
            a = {D{1'b0}};
            shift_direction = 1'b0;
            shift_amount = 5'd0;
            shift_type = 2'd0;
            {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};
            {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b};
            {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c};
            {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};
            {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};
            {GPR_o_val, GPR_z_val} = {1'b0, 1'b0 };
        casez(Instruction)
            {SLL_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, SLL_FUNC}: begin : SHIFT_LEFT_LOGICAL_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000000 | SLL
                //   '--------'-------'-------'-------'-------'--------'
                //       |6|     |5|     |5|     |5|     |5|     |6|
                // [Name]        Shift Left Logical
                // [Assembly]    SLL c, b, s
                // [Operation]
                // [Description] The contents of the low-order 32-bit word of 
                // GPR[b] are shifted left, inserting zeros into the emptied 
                // bits; the word result is placed in GPR[c]. The bit-shift 
                // amount is specified by sa.
                a = GPR_b;
                shift_direction = 1'b0;
                shift_amount = Instruction[`SHAMT_LOC];
                shift_type = SHIFT_LOGICAL;
                {GPR_c_val, GPR_c_dat} = {1'b1, c};
            end : SHIFT_LEFT_LOGICAL_INSTRUCTION
            {SLLV_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, SLLV_FUNC}: begin : SHIFT_LEFT_LOGICAL_VARIABLE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 000100 | SLLV
                //   '--------'-------'-------'-------'-------'--------'
                //       |6|     |5|     |5|     |5|     |5|     |6|
                // [Name]        Shift Word Left Logical Variable
                // [Assembly]    SLLV c, b, a
                // [Operation]   GPR[c] ← GPR[b] << GPR[a]
                // [Description] The contents of the low-order 32-bit word of 
                // GPR[b] are shifted left, inserting zeros into the emptied 
                // bits; the result word is placed in GPR[c]. The bit-shift 
                // amount is specified by the low-order 5 bits of GPR[a].
                a = GPR_b;
                shift_direction = SHIFT_LEFT;
                shift_amount = GPR_a[4:0];
                shift_type = SHIFT_LOGICAL;
                {GPR_c_val, GPR_c_dat} = {1'b1, c};
            end : SHIFT_LEFT_LOGICAL_VARIABLE_INSTRUCTION
            {SRA_OP,   5'b00000, 5'b?????, 5'b?????, 5'b?????, SRA_FUNC}: begin : SHIFT_RIGHT_ARITHMETIC_INSTRUCTION
                //--------------------------------------------------------------------------------
                //    31    26 25  21 20    16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000011 |
                //   '--------'-------'-------'-------'-------'--------'
                //       |6|     |5|     |5|     |5|     |5|     |6|
                // [Name]        Shift Word Right Arithmetic
                // [Assembly]    SRA c, a, s
                // [Operation]   GPR[c] = GPR[b] >> s
                // [Description] The contents of general register GPR[b] are shifted 
                // right by s bits, sign-extending the high order bit. The 32-bit result 
                // is placed in GPR[c].
                a = GPR_b;
                shift_direction = SHIFT_RIGHT;
                shift_amount = Instruction[`SHAMT_LOC];
                shift_type = SHIFT_ARITHMETIC;
                {GPR_c_val, GPR_c_dat} = {1'b1, c };
            end : SHIFT_RIGHT_ARITHMETIC_INSTRUCTION
            {SRAV_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, SRAV_FUNC}: begin : SHIFT_RIGHT_ARITHMETIC_VARIABLE_INSTRUCTION
                //-------------------------------------------------------------------------------------
                //    31         26 25       21 20       16 15       11 10       6  5           0
                //   .-------------.-----------.-----------.-----------.-----------.-------------.
                // R | 0 0 0 0 0 0 | a a a a a | b b b b b | c c c c c | 0 0 0 0 0 | 0 0 0 1 1 1 |
                //   '-------------'-----------'-----------'-----------'-----------'-------------'
                //         |6|          |5|         |5|         |5|         |5|          |6|
                // [Name]        Shift Word Right Arithmetic Variable
                // [Assembly]    SRAV c, a, b
                // [Operation]   GPR[c] = GPR[b] >> GPR[a]
                // [Description] The contents of the low-order 32-bit word of GPR[b] are shifted right,
                // duplicating the sign-bit (bit 31) in the emptied bits; the word result is placed in
                // GPR[c]. The bit-shift amount is specified by the low-order 5 bits of GPR[a].
                a = GPR_b;
                shift_direction = SHIFT_RIGHT;
                shift_amount = GPR_a[4:0];
                shift_type = SHIFT_ARITHMETIC;
                {GPR_c_val, GPR_c_dat} = {1'b1, c};
            end : SHIFT_RIGHT_ARITHMETIC_VARIABLE_INSTRUCTION
            {SRL_OP,   5'b?????, 5'b?????, 5'b?????, 5'b?????, SRL_FUNC}: begin : SHIFT_RIGHT_LOGICAL_INSTRUCTION
                //--------------------------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10    6 5      0
                //   .--------.-------.-------.-------.-------.--------.
                // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000010 | SRL
                //   '--------'-------'-------'-------'-------'--------'
                //      |6|      |5|     |5|     |5|     |5|      |6|
                // [Name]           Shift Word Right Logical
                // [Assembly]       SRL c, b, s
                // [Description]    rd <- rt >> sa (arithmetic)
                // The contents of the low-order 32-bit word of GPR rt are shifted right,
                // inserting zeros into the emptied bits; the word ALUOut is placed in GPR
                // rd. The bit shift count is specified by sa.
                a = GPR_b;
                shift_direction = SHIFT_RIGHT;
                shift_amount = Instruction[`SHAMT_LOC];
                shift_type = SHIFT_LOGICAL;
                {GPR_c_val, GPR_c_dat} = {1'b1, c};
            end : SHIFT_RIGHT_LOGICAL_INSTRUCTION
            {SRLV_OP,  5'b?????, 5'b?????, 5'b?????, 5'b00000, SRLV_FUNC}: begin : SHIFT_RIGHT_LOGICAL_VARIABLE_INSTRUCTION
                //-------------------------------------------------------------
                //    31    26 25   21 20   16 15   11 10   7 6 5      0
                //   .--------.-------.-------.-------.------.-.--------.
                // R | 000000 | aaaaa | bbbbb | ccccc | 0000 |0| 000110 | SRLV
                //   '--------'-------'-------'-------'------'-'--------'
                //         |6|   |5|     |5|     |5|     |5|      |6|
                // [Name]        Shift Word Right Logical
                // [Assembly]    SRLV c, b, a
                // [Operations]  GPR[c] = 
                // [Description] The contents of the low-order 32-bit word of 
                // GPR[b] are shifted right, inserting zeros into the emptied 
                // bits; the word result is placed in GPR[c]. The bit-shift 
                // amount is specified by the low-order 5 bits of GPR[a].
                a = GPR_b;
                shift_direction = SHIFT_RIGHT;
                shift_amount = GPR_a[4:0];
                shift_type = SHIFT_LOGICAL;
                {GPR_c_val, GPR_c_dat} = {1'b1, c };
            end : SHIFT_RIGHT_LOGICAL_VARIABLE_INSTRUCTION        
            default: begin
                a = {D{1'b0}};
                shift_direction = 1'b0;
                shift_amount = 5'd0;
                shift_type = 2'd0;
                {GPR_a_val, GPR_a_dat} = {1'b0, GPR_a};
                {GPR_b_val, GPR_b_dat} = {1'b0, GPR_b};
                {GPR_c_val, GPR_c_dat} = {1'b0, GPR_c };
                {GPR_h_val, GPR_h_dat} = {1'b0, GPR_h};
                {GPR_l_val, GPR_l_dat} = {1'b0, GPR_l};
                {GPR_o_val, GPR_z_val} = {1'b0, 1'b0 };
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    FixedPointShiftRotate
    #(  //-------------------------------------//----------------------------------------
        // Parameter(s)                        // Descriptions
        //-------------------------------------//----------------------------------------
        .D              ( D                 )) // Data path width in bits.
    u_FixedPointShiftRotate                    //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Inputs                              // Direction, Size & Description(s)
        //-------------------------------------//----------------------------------------
        .a              ( a                 ), // [I][N] Operand A
        .shift_direction( shift_direction   ), // [I][1] Shift direction (0 = left, 1 = right)
        .shift_amount   ( shift_amount      ), // [I][5] Shift amount
        .shift_type     ( shift_type        ), // [I][2] Shift type (0 = Logical, 1 = Arithmetic, 2 = Circular)
        //-------------------------------------//----------------------------------------
        // Outputs                             // Direction, Size & Description(s)
        //-------------------------------------//----------------------------------------
        .c              ( c                 ));// [O][C] Result output

endmodule : ALU_Shift
`default_nettype wire
