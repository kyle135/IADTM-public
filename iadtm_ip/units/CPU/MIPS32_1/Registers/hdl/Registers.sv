//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     Registers
// Description:     Generaal Purpose Registers for MIPS 32-bit CPU (HDL)
//---------------------------------------------------------------------------------------
import MIPS32_1_hdl_pkg::*;
`default_nettype none
module Registers
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Description(s)
    //---------------------------------------//------------------------------------------
    parameter integer   D = 32,              // Data path width in bits
    parameter integer   A = 32,              // Address width in bits
    parameter integer   I = 16,              // Immediate field width in bits
    parameter integer   T = 26,              // Target field width in bits
    parameter integer   R = 32,              // Number of GPR Registers
    parameter integer   O = $clog2(R)        // GPR Address width in bits
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Description(s) 
    //---------------------------------------//------------------------------------------
    input  wire         clk,                 // Core Clock
    input  wire         rstn,                // Asynchronous Reset, Synchronous Set (Active-Low)
    //---------------------------------------//--------------------------------------
    // Pipeline Control                      // Direction, Size & Description(s)
    //---------------------------------------//----------------------------------------
    output wire         id_Stall,            // Stall the ID/RD Pipeline Register
    output wire         id_Flush,            // Flush the ID/RD Pipeline Register
    input  wire         rd_Stall,            // Stall the ID/RD Pipeline Register
    input  wire         rd_Flush,            // Flush the ID/RD Pipeline Register
    //---------------------------------------//------------------------------------------
    // Decoded Instruction Inputs            // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire [D-1:0] id_Instruction,      // The thing we are decoding.
    input  wire         id_InstructionValid, // Indicates that the instruction is valid.    
    input  wire [O-1:0] id_a_adr,            // GPR A Address
    input  wire [O-1:0] id_b_adr,            // GPR B Address
    input  wire [O-1:0] id_c_adr,            // GPR Write Address
    input  wire [I-1:0] id_Immediate,        // Immediate value
    input  wire [A-1:0] id_ProgramCounter,   // Program Counter
    input  wire         id_Zero,             // Instruction is zero
    input  wire         id_Jump,             // Jump instruction
    input  wire [T-1:0] id_Target,           // Target address for jumps
    input  wire         id_Branch,           // Branch instruction
    //---------------------------------------//------------------------------------------
    // Decoded Instruction Outputs           // Description(s)
    //---------------------------------------//------------------------------------------
    output reg  [D-1:0] rd_Instruction,      // The thing we are decoding.
    output reg          rd_InstructionValid, // Indicates that the instruction is valid.    
    output reg  [O-1:0] rd_a_adr,            // GPR A Address
    output reg  [O-1:0] rd_b_adr,            // GPR B Address
    output reg  [O-1:0] rd_c_adr,            // GPR Write Address
    output reg  [I-1:0] rd_Immediate,        // Immediate value
    output wire [A-1:0] rd_ProgramCounter,   // Program Counter
    output reg          rd_Zero,             // Instruction is zero
    output reg          rd_Jump,             // Jump instruction
    output reg  [T-1:0] rd_Target,           // Target address for jumps
    output reg          rd_Branch,           // Branch instruction   
    //---------------------------------------//------------------------------------------
    // Current                               // Description(s)
    //---------------------------------------//------------------------------------------
    output reg  [D-1:0] rd_a_dat,            // First ALU operand
    output reg  [D-1:0] rd_b_dat,            // Second ALU Operand
    output reg  [D-1:0] rd_c_dat,            // Third ALU Operand
    output reg  [D-1:0] rd_h_dat,            // Register Hi
    output reg  [D-1:0] rd_l_dat,            // Register L
    //---------------------------------------//------------------------------------------
    // Next                                  // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire [O-1:0] wb_c_adr,            // Next GPR C Register Address
    input  wire [D-1:0] wb_c_dat,            // Next GPR C Register Data
    input  wire         wb_c_val,            // Next GPR C Register Write Enable
    input  wire [  3:0] wb_c_sel,            // Byte Selects for register writes.
    input  wire [D-1:0] wb_h_dat,            // Special Purpose Register Hi Data
    input  wire         wb_h_val,            // Special Purpose Register Hi Valid
    input  wire [D-1:0] wb_l_dat,            // Special Purpose Register Lo Data
    input  wire         wb_l_val             // Special Purpose Register Lo Valid    
);   
   
    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------
    reg [D-1:0] registers [R-1:0];
    reg [D-1:0] h, l;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign id_Stall = rd_Stall;
    assign id_Flush = rd_Flush;

    //-----------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------    
    always@(posedge clk)
        if (~rstn) begin
            rd_Instruction <= {D{1'b0}};
            rd_InstructionValid <= 1'b0;
            rd_a_adr <= {O{1'b0}};
            rd_b_adr <= {O{1'b0}};
            rd_c_adr <= {O{1'b0}}; 
            rd_Immediate <= {I{1'b0}};
            rd_Zero <= 1'b0;
            rd_Jump <= 1'b0;
            rd_Target <= {T{1'b0}};
            rd_Branch <= 1'b0;
        end
        else if (~rd_Stall) begin
            rd_Instruction <= id_Instruction;
            rd_InstructionValid <= id_InstructionValid;
            rd_a_adr <= id_a_adr;
            rd_b_adr <= id_b_adr;
            rd_c_adr <= id_c_adr; 
            rd_Immediate <= id_Immediate;
            rd_Zero <= id_Zero;
            rd_Jump <= id_Jump;
            rd_Target <= id_Target;
            rd_Branch <= id_Branch;
        end

    always@(posedge clk, negedge rstn) begin : READ_BLOCK
        if (~rstn) begin
            rd_a_dat <= {D{1'b0}};
            rd_b_dat <= {D{1'b0}};
            rd_c_dat <= {D{1'b0}};
        end
        else if (~rd_Stall) begin
            rd_a_dat <= registers[id_a_adr];
            rd_b_dat <= registers[id_b_adr];
            rd_c_dat <= registers[id_c_adr];
        end
    end : READ_BLOCK
   
    always@(posedge clk, negedge rstn) begin : WRITE_BLOCK
        if (~rstn) begin
            for (int i = 0; i < R; i = i + 1)
                registers[i] <= {D{1'b0}};
            rd_h_dat <= {D{1'b0}};
            rd_l_dat <= {D{1'b0}};
        end
        else begin
            if (wb_c_val & ~rd_Stall & (wb_c_adr != {D{1'b0}})) begin
                if (wb_c_sel[0]) registers[wb_c_adr][ 7: 0] <= wb_c_dat[ 7: 0];
                if (wb_c_sel[1]) registers[wb_c_adr][15: 8] <= wb_c_dat[15: 8];
                if (wb_c_sel[2]) registers[wb_c_adr][23:16] <= wb_c_dat[23:16];
                if (wb_c_sel[3]) registers[wb_c_adr][31:24] <= wb_c_dat[31:24];
            end
            if (wb_h_val & ~rd_Stall) h <= wb_h_dat;
            if (wb_l_val & ~rd_Stall) l <= wb_l_dat;
        end
    end : WRITE_BLOCK


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    ProgramCounter
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//-----------------------------------------
        .A             ( A                 )) // Bit-Width CPU Instruction Address Bus
    u_ProgramCounter                          //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Global Signals                     // Direction, Size & Descriptions 
        //------------------------------------//-----------------------------------------
        .clk           ( clk               ), // [I][1] Core Clock
        .rstn          ( rstn              ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------//-----------------------------------------
        // Control Signals                    // Direction, Size & Descriptions
        //------------------------------------//-----------------------------------------
        .Instruction   ( rd_Instruction    ), // [I][D] Instruction
        .Zero          ( rd_Zero           ), // [I][1] Zero Flag
        .Jump          ( rd_Jump           ), // [I][1] Jump Flag
        .Branch        ( rd_Branch         ), // [I][1] Branch Flag
        //------------------------------------//-----------------------------------------
        // Outputs                            // Direction, Size & Descriptions
        //------------------------------------//-----------------------------------------
        .ProgramCounter( rd_ProgramCounter ));// [O][A] Program Counter

endmodule : Registers
`default_nettype wire
