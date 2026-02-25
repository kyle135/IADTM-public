//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS I 32-bit ALU
// Module Name:  ALU
// Description:  Top-Level ALU for MIPS 32-bit CPU (v1)
// The ALU computes the arithmetic and logic operations and performs rotation
// and shift operations. Moreover, it computes addresses for memory accesses of
// the memory access unit following next in the pipeline.
// Dependencies:
// · ALUAddSubtract.sv
// · ALUAddLogical.sv
// · ALUMultiplyDivide.sv
// · ALUShift.sv
//---------------------------------------------------------------------------------------
import MIPS32_1_hdl_pkg::*;
`default_nettype none
module ALU
#(  //--------------------------------------//--------------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//--------------------------------------------
    parameter integer D = 32,               // Data path width in bits
    parameter integer A = 32,               // Address width in bits
    parameter integer I = 16,               // Immediate field width in bits
    parameter integer T = 26,               // Target field width in bits
    parameter integer R = 32,               // Number of GPR Registers
    parameter integer O = $clog2(R)         // GPR Address width in bits
)  (//--------------------------------------//--------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//--------------------------------------------
    input  wire         clk,                // Core Clock
    input  wire         rstn,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//--------------------------------------------
    // Instruction Decode                   // Description(s)
    //--------------------------------------//--------------------------------------------
    input  wire [D-1:0] rd_Instruction,     // The thing we are decoding.
    input  wire         rd_InstructionValid,// Indicates that the instruction is valid.    
    input  wire [O-1:0] rd_a_adr,           // GPR A Address
    input  wire [O-1:0] rd_b_adr,           // GPR B Address
    input  wire [O-1:0] rd_c_adr,           // GPR Write Address
    input  wire [I-1:0] rd_Immediate,       // Immediate value
    input  wire [A-1:0] rd_ProgramCounter,  // Program Counter
    input  wire         rd_Zero,            // Instruction is zero
    input  wire         rd_Jump,            // Jump instruction
    input  wire [T-1:0] rd_Target,          // Target address for jumps
    input  wire         rd_Branch,          // Branch instruction
    // input  Op_t         rd_Op,              // Operation code
    // input  Func_t       rd_Func,            // Function code    
    //--------------------------------------//-------------------------------------------
    // Registers                            // Description(s)
    //--------------------------------------//-------------------------------------------
    input  wire [D-1:0] rd_a_dat,           // GPR a register read data.
    input  wire [D-1:0] rd_b_dat,           // GPR b register read data.
    input  wire [D-1:0] rd_c_dat,           // GPR c register read data.
    input  wire [D-1:0] rd_h_dat,           // GPR h register read data.
    input  wire [D-1:0] rd_l_dat,           // GPR l register read data.
    //--------------------------------------//-------------------------------------------
    //                                      // Description(s)
    //--------------------------------------//-------------------------------------------
    output reg  [O-1:0] ex_c_adr,           // GPR b register write back address.
    output reg  [D-1:0] ex_c_dat,           // GPR c register write back data.
    output reg          ex_c_val,           // GPR c register write back enable.
    output reg  [D-1:0] ex_h_dat,           // GPR h register write back data.
    output reg          ex_h_val,           // GPR h register write back enable.
    output reg  [D-1:0] ex_l_dat,           // GPR l register write back data
    output reg          ex_l_val,           // GPR l register write back enable
    output reg          ex_o_val,           // GPR OverFlow flag
    output reg          ex_z_val            // GPR Zero flag
);

    //-----------------------------------------------------------------------------------
    // Wire and register declarations
    //-----------------------------------------------------------------------------------
    wire [D-1:0] MulDiv_GPR_a_dat, AddSub_GPR_a_dat, Logical_GPR_a_dat, Shift_GPR_a_dat, Count_GPR_a_dat, Compare_GPR_a_dat;
    wire         MulDiv_GPR_a_val, AddSub_GPR_a_val, Logical_GPR_a_val, Shift_GPR_a_val, Count_GPR_a_val, Compare_GPR_a_val;
    wire [D-1:0] MulDiv_GPR_b_dat, AddSub_GPR_b_dat, Logical_GPR_b_dat, Shift_GPR_b_dat, Count_GPR_b_dat, Compare_GPR_b_dat;
    wire         MulDiv_GPR_b_val, AddSub_GPR_b_val, Logical_GPR_b_val, Shift_GPR_b_val, Count_GPR_b_val, Compare_GPR_b_val;
    wire [D-1:0] MulDiv_GPR_c_dat, AddSub_GPR_c_dat, Logical_GPR_c_dat, Shift_GPR_c_dat, Count_GPR_c_dat, Compare_GPR_c_dat;
    wire         MulDiv_GPR_c_val, AddSub_GPR_c_val, Logical_GPR_c_val, Shift_GPR_c_val, Count_GPR_c_val, Compare_GPR_c_val;
    wire [D-1:0] MulDiv_GPR_h_dat, AddSub_GPR_h_dat, Logical_GPR_h_dat, Shift_GPR_h_dat, Count_GPR_h_dat, Compare_GPR_h_dat;
    wire         MulDiv_GPR_h_val, AddSub_GPR_h_val, Logical_GPR_h_val, Shift_GPR_h_val, Count_GPR_h_val, Compare_GPR_h_val;
    wire [D-1:0] MulDiv_GPR_l_dat, AddSub_GPR_l_dat, Logical_GPR_l_dat, Shift_GPR_l_dat, Count_GPR_l_dat, Compare_GPR_l_dat;
    wire         MulDiv_GPR_l_val, AddSub_GPR_l_val, Logical_GPR_l_val, Shift_GPR_l_val, Count_GPR_l_val, Compare_GPR_l_val;
    wire         MulDiv_GPR_o_val, AddSub_GPR_o_val, Logical_GPR_o_val, Shift_GPR_o_val, Count_GPR_o_val, Compare_GPR_o_val;
    wire         MulDiv_GPR_z_val, AddSub_GPR_z_val, Logical_GPR_z_val, Shift_GPR_z_val, Count_GPR_z_val, Compare_GPR_z_val;
    wire [  5:0] block_GPR_a_val;
    wire [  5:0] block_GPR_b_val;
    wire [  5:0] block_GPR_c_val;
    wire [  5:0] block_GPR_h_val;
    wire [  5:0] block_GPR_l_val;
    wire [  5:0] block_GPR_o_val;
    wire [  5:0] block_GPR_z_val;

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------
    assign block_GPR_a_val = {MulDiv_GPR_a_val, AddSub_GPR_a_val, Logical_GPR_a_val, Shift_GPR_a_val, Count_GPR_a_val, Compare_GPR_a_val};
    assign block_GPR_b_val = {MulDiv_GPR_b_val, AddSub_GPR_b_val, Logical_GPR_b_val, Shift_GPR_b_val, Count_GPR_b_val, Compare_GPR_b_val};
    assign block_GPR_c_val = {MulDiv_GPR_c_val, AddSub_GPR_c_val, Logical_GPR_c_val, Shift_GPR_c_val, Count_GPR_c_val, Compare_GPR_c_val};
    assign block_GPR_h_val = {MulDiv_GPR_h_val, AddSub_GPR_h_val, Logical_GPR_h_val, Shift_GPR_h_val, Count_GPR_h_val, Compare_GPR_h_val};
    assign block_GPR_l_val = {MulDiv_GPR_l_val, AddSub_GPR_l_val, Logical_GPR_l_val, Shift_GPR_l_val, Count_GPR_l_val, Compare_GPR_l_val};
    assign block_GPR_o_val = {MulDiv_GPR_o_val, AddSub_GPR_o_val, Logical_GPR_o_val, Shift_GPR_o_val, Count_GPR_o_val, Compare_GPR_o_val};
    assign block_GPR_z_val = {MulDiv_GPR_z_val, AddSub_GPR_z_val, Logical_GPR_z_val, Shift_GPR_z_val, Count_GPR_z_val, Compare_GPR_z_val};
    
    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------

    always @(posedge clk) begin : GPR_C_BLOCK
        if (!rstn) begin
            ex_c_adr <= {O{1'b0}};
            ex_c_val <= 1'b0;
            ex_c_dat <= {D{1'b0}};
        end
        else begin
            case(block_GPR_c_val)
                6'b100000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, MulDiv_GPR_c_dat,  rd_c_adr};
                6'b010000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, AddSub_GPR_c_dat,  rd_c_adr};
                6'b001000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, Logical_GPR_c_dat, rd_c_adr};
                6'b000100: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, Shift_GPR_c_dat,   rd_c_adr};
                6'b000010: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, Count_GPR_c_dat,   rd_c_adr};
                6'b000001: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b1, Compare_GPR_c_dat, rd_c_adr};
                6'b000000: {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b0, rd_c_dat,          {O{1'b0}}};
                default:   {ex_c_val, ex_c_dat, ex_c_adr} <= {1'b0, {D{1'bx}},         {O{1'b0}}};
            endcase
        end
    end : GPR_C_BLOCK

    always @(posedge clk) begin : GPR_H_BLOCK
        if (!rstn) begin
            ex_h_val <= 1'b0;
            ex_h_dat <= {D{1'b0}};
        end
        else begin
            case(block_GPR_h_val)
                6'b100000: {ex_h_val, ex_h_dat} <= {1'b1, MulDiv_GPR_h_dat};
                6'b010000: {ex_h_val, ex_h_dat} <= {1'b1, AddSub_GPR_h_dat};
                6'b001000: {ex_h_val, ex_h_dat} <= {1'b1, Logical_GPR_h_dat};
                6'b000100: {ex_h_val, ex_h_dat} <= {1'b1, Shift_GPR_h_dat};
                6'b000010: {ex_h_val, ex_h_dat} <= {1'b1, Count_GPR_h_dat};
                6'b000001: {ex_h_val, ex_h_dat} <= {1'b1, Compare_GPR_h_dat};
                6'b000000: {ex_h_val, ex_h_dat} <= {1'b0, rd_h_dat};
                default:   {ex_h_val, ex_h_dat} <= {1'b0, {D{1'bx}}};
            endcase
        end
    end : GPR_H_BLOCK

    always @(posedge clk) begin : GPR_L_BLOCK
        if (!rstn) begin
            ex_l_val <= 1'b0;
            ex_l_dat <= {D{1'b0}};
        end
        else begin
            case(block_GPR_l_val)
                6'b100000: {ex_l_val, ex_l_dat} <= {1'b1, MulDiv_GPR_l_dat};
                6'b010000: {ex_l_val, ex_l_dat} <= {1'b1, AddSub_GPR_l_dat};
                6'b001000: {ex_l_val, ex_l_dat} <= {1'b1, Logical_GPR_l_dat};
                6'b000100: {ex_l_val, ex_l_dat} <= {1'b1, Shift_GPR_l_dat};
                6'b000010: {ex_l_val, ex_l_dat} <= {1'b1, Count_GPR_l_dat};
                6'b000001: {ex_l_val, ex_l_dat} <= {1'b1, Compare_GPR_l_dat};
                6'b000000: {ex_l_val, ex_l_dat} <= {1'b0, rd_l_dat};
                default:   {ex_l_val, ex_l_dat} <= {1'b0, {D{1'bx}}};
            endcase
        end
    end : GPR_L_BLOCK

    always @(posedge clk) begin
        if (!rstn) begin
            ex_o_val <= 1'b0;
            ex_z_val <= 1'b0;
        end
        else begin
            ex_o_val <= AddSub_GPR_o_val | MulDiv_GPR_o_val | Logical_GPR_o_val | Shift_GPR_o_val | Count_GPR_o_val | Compare_GPR_o_val;
            ex_z_val <= AddSub_GPR_z_val | MulDiv_GPR_z_val | Logical_GPR_z_val | Shift_GPR_z_val | Count_GPR_z_val | Compare_GPR_z_val;
        end
    end


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    ALU_AddSubtract
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D               ))  // Data Path width in bits.
    u_ALU_AddSubtract                         //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( AddSub_GPR_a_dat ), // [O][D] GPR a register write back data.
        .GPR_a_val      ( AddSub_GPR_a_val ), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( AddSub_GPR_b_dat ), // [O][D] GPR b register write back data.
        .GPR_b_val      ( AddSub_GPR_b_val ), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( AddSub_GPR_c_dat ), // [O][D] GPR c register write back data.
        .GPR_c_val      ( AddSub_GPR_c_val ), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( AddSub_GPR_h_dat ), // [O][D] GPR h register write back data.
        .GPR_h_val      ( AddSub_GPR_h_val ), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( AddSub_GPR_l_dat ), // [O][D] GPR l register write back data
        .GPR_l_val      ( AddSub_GPR_l_val ), // [O][1] GPR l register write back enable.
        .GPR_o_val      ( AddSub_GPR_o_val ), // [O][1] GPR OverFlow flag.
        .GPR_z_val      ( AddSub_GPR_z_val ));// [O][1] GPR Zero flag.

    ALU_MultiplyDivide
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                )) // Data Path width in bits.
    u_ALU_MultiplyDivide                      //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( MulDiv_GPR_a_dat ), // [O][D] GPR a register write back data.
        .GPR_a_val      ( MulDiv_GPR_a_val ), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( MulDiv_GPR_b_dat ), // [O][D] GPR b register write back data.
        .GPR_b_val      ( MulDiv_GPR_b_val ), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( MulDiv_GPR_c_dat ), // [O][D] GPR c register write back data.
        .GPR_c_val      ( MulDiv_GPR_c_val ), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( MulDiv_GPR_h_dat ), // [O][D] GPR h register write back data.
        .GPR_h_val      ( MulDiv_GPR_h_val ), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( MulDiv_GPR_l_dat ), // [O][D] GPR l register write back data
        .GPR_l_val      ( MulDiv_GPR_l_val ), // [O][1] GPR l register write back enable
        .GPR_o_val      ( MulDiv_GPR_o_val ), // [O][1] GPR OverFlow flag
        .GPR_z_val      ( MulDiv_GPR_z_val ));// [O][1] GPR Zero flag

    ALU_Shift
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                )) // Data Path width in bits.
    u_ALU_Shift                               //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( Shift_GPR_a_dat  ), // [O][D] GPR a register write back data.
        .GPR_a_val      ( Shift_GPR_a_val  ), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( Shift_GPR_b_dat  ), // [O][D] GPR b register write back data.
        .GPR_b_val      ( Shift_GPR_b_val  ), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( Shift_GPR_c_dat  ), // [O][D] GPR c register write back data.
        .GPR_c_val      ( Shift_GPR_c_val  ), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( Shift_GPR_h_dat  ), // [O][D] GPR h register write back data.
        .GPR_h_val      ( Shift_GPR_h_val  ), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( Shift_GPR_l_dat  ), // [O][D] GPR l register write back data
        .GPR_l_val      ( Shift_GPR_l_val  ), // [O][1] GPR l register write back enable
        .GPR_o_val      ( Shift_GPR_o_val  ), // [O][1] GPR OverFlow flag
        .GPR_z_val      ( Shift_GPR_z_val  ));// [O][1] GPR Zero flag

    ALU_Logical
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              (  D               )) // Data Path width in bits.
    u_ALU_Logical                             //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( Logical_GPR_a_dat), // [O][D] GPR a register write back data.
        .GPR_a_val      ( Logical_GPR_a_val), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( Logical_GPR_b_dat), // [O][D] GPR b register write back data.
        .GPR_b_val      ( Logical_GPR_b_val), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( Logical_GPR_c_dat), // [O][D] GPR c register write back data.
        .GPR_c_val      ( Logical_GPR_c_val), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( Logical_GPR_h_dat), // [O][D] GPR h register write back data.
        .GPR_h_val      ( Logical_GPR_h_val), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( Logical_GPR_l_dat), // [O][D] GPR l register write back data.
        .GPR_l_val      ( Logical_GPR_l_val), // [O][1] GPR l register write back enable.
        .GPR_o_val      ( Logical_GPR_o_val), // [O][1] GPR OverFlow flag.
        .GPR_z_val      ( Logical_GPR_z_val));// [O][1] GPR Zero flag.

    ALU_Count
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              (  D               )) // Data Path width in bits.
    u_ALU_Count                               //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( Count_GPR_a_dat  ), // [O][D] GPR a register write back data.
        .GPR_a_val      ( Count_GPR_a_val  ), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( Count_GPR_b_dat  ), // [O][D] GPR b register write back data.
        .GPR_b_val      ( Count_GPR_b_val  ), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( Count_GPR_c_dat  ), // [O][D] GPR c register write back data.
        .GPR_c_val      ( Count_GPR_c_val  ), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( Count_GPR_h_dat  ), // [O][D] GPR h register write back data.
        .GPR_h_val      ( Count_GPR_h_val  ), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( Count_GPR_l_dat  ), // [O][D] GPR l register write back data.
        .GPR_l_val      ( Count_GPR_l_val  ), // [O][1] GPR l register write back enable.
        .GPR_o_val      ( Count_GPR_o_val  ), // [O][1] GPR OverFlow flag.
        .GPR_z_val      ( Count_GPR_z_val  ));// [O][1] GPR Zero flag.

    ALU_Compare
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D              ( D                )) // Data Path width in bits.
    u_ALU_Compare                             //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Inputs                             // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .Instruction    ( rd_Instruction   ), // [I][D] Encoded ALU Operation Commands from ALU Decoder
        .ProgramCounter ( rd_ProgramCounter), // [I][A] Current Program Counter
        .GPR_a          ( rd_a_dat     ), // [I][D] General Purpose Register index A's data.
        .GPR_b          ( rd_b_dat     ), // [I][D] General Purpose Register index B's data.
        .GPR_c          ( rd_c_dat     ), // [I][D] General Purpose Register index C's data.
        .GPR_h          ( rd_h_dat     ), // [I][D] Special Purpose Register Hi data.
        .GPR_l          ( rd_l_dat     ), // [I][D] Special Purpose Register Lo data.
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .GPR_a_dat      ( Compare_GPR_a_dat), // [O][D] GPR a register write back data.
        .GPR_a_val      ( Compare_GPR_a_val), // [O][1] GPR a register write back enable.
        .GPR_b_dat      ( Compare_GPR_b_dat), // [O][D] GPR b register write back data.
        .GPR_b_val      ( Compare_GPR_b_val), // [O][1] GPR b register write back enable.
        .GPR_c_dat      ( Compare_GPR_c_dat), // [O][D] GPR c register write back data.
        .GPR_c_val      ( Compare_GPR_c_val), // [O][1] GPR c register write back enable.
        .GPR_h_dat      ( Compare_GPR_h_dat), // [O][D] GPR h register write back data.
        .GPR_h_val      ( Compare_GPR_h_val), // [O][1] GPR h register write back enable.
        .GPR_l_dat      ( Compare_GPR_l_dat), // [O][D] GPR l register write back data.
        .GPR_l_val      ( Compare_GPR_l_val), // [O][1] GPR l register write back enable.
        .GPR_o_val      ( Compare_GPR_o_val), // [O][1] GPR OverFlow flag.
        .GPR_z_val      ( Compare_GPR_z_val));// [O][1] GPR Zero flag.

endmodule : ALU
`default_nettype wire
