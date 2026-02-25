//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Interface
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface InstructionDecoder_Interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D  = 32,          // Data path width in bits
    parameter integer A  = 32,          // Address width in bits
    parameter integer I  = 16,          // Immediate field width in bits
    parameter integer T  = 26,          // Target field width in bits
    parameter integer R  = 32,          // Number of GPR Registers
    parameter integer O  = $clog2(R)    // GPR Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Local Variables
    //-------------------------------------------------------------------------
    logic         rstn;                 // Active-Low Reset
    // Pipeline Control                 //-------------------------------------
    logic         if_Stall;             // Stall IF/ID Pipeline (DUT output)
    logic         if_Flush;             // Flush IF/ID Pipeline (DUT output)
    logic         rd_Stall;             // Stall ID/RD Pipeline (TB drives)
    logic         rd_Flush;             // Flush ID/RD Pipeline (TB drives)
    // Instruction Fetch Inputs         //-------------------------------------
    logic [D-1:0] if_Instruction;       // Instruction from IF stage
    logic         if_InstructionValid;  // Instruction valid flag
    logic [A-1:0] if_ProgramCounter;    // Program Counter from IF stage
    // Decoded Instruction Outputs      //-------------------------------------
    logic [D-1:0] id_Instruction;       // Passed-through instruction
    logic         id_InstructionValid;  // Instruction valid
    logic [O-1:0] id_a_adr;             // GPR A Address (rs)
    logic [O-1:0] id_b_adr;             // GPR B Address (rt)
    logic [O-1:0] id_c_adr;             // GPR Write Address (rd)
    logic [I-1:0] id_Immediate;         // Immediate value
    logic [A-1:0] id_ProgramCounter;    // Program Counter
    logic         id_Zero;              // Instruction is zero
    logic         id_Jump;              // Jump instruction flag
    logic [T-1:0] id_Target;            // Jump target address
    logic         id_Branch;            // Branch instruction flag

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic [D-1:0] i_Instruction;
    input logic         i_InstructionValid;
    input logic [A-1:0] i_ProgramCounter;
    input logic         i_rd_Stall;
    input logic         i_rd_Flush;
    begin
        if_Instruction      = i_Instruction;
        if_InstructionValid = i_InstructionValid;
        if_ProgramCounter   = i_ProgramCounter;
        rd_Stall            = i_rd_Stall;
        rd_Flush            = i_rd_Flush;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [D-1:0] o_Instruction;
    output logic         o_InstructionValid;
    output logic [A-1:0] o_ProgramCounter;
    output logic         o_rd_Stall;
    output logic         o_rd_Flush;
    output logic         o_valid;
    begin
        #1ns;
        o_Instruction      = if_Instruction;
        o_InstructionValid = if_InstructionValid;
        o_ProgramCounter   = if_ProgramCounter;
        o_rd_Stall         = rd_Stall;
        o_rd_Flush         = rd_Flush;
        if (if_Instruction !== {D{1'bx}} && if_InstructionValid === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [D-1:0] o_Instruction;
    output logic         o_InstructionValid;
    output logic [O-1:0] o_a_adr;
    output logic [O-1:0] o_b_adr;
    output logic [O-1:0] o_c_adr;
    output logic [I-1:0] o_Immediate;
    output logic [A-1:0] o_ProgramCounter;
    output logic         o_Zero;
    output logic         o_Jump;
    output logic [T-1:0] o_Target;
    output logic         o_Branch;
    output logic         o_if_Stall;
    output logic         o_if_Flush;
    output logic         o_valid;
    begin
        #1ns;
        o_Instruction      = id_Instruction;
        o_InstructionValid = id_InstructionValid;
        o_a_adr            = id_a_adr;
        o_b_adr            = id_b_adr;
        o_c_adr            = id_c_adr;
        o_Immediate        = id_Immediate;
        o_ProgramCounter   = id_ProgramCounter;
        o_Zero             = id_Zero;
        o_Jump             = id_Jump;
        o_Target           = id_Target;
        o_Branch           = id_Branch;
        o_if_Stall         = if_Stall;
        o_if_Flush         = if_Flush;
        // Valid when instruction valid is asserted and not in reset/flush
        if (id_InstructionValid === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_outputs

endinterface : InstructionDecoder_Interface
