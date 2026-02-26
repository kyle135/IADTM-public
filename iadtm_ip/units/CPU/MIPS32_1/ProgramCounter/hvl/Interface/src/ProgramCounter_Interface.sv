//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Interface
// Description:  UVM Interface for ProgramCounter verification.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface ProgramCounter_Interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer A  = 32           // Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Local Variables
    //-------------------------------------------------------------------------
    logic         rstn;                 // Active-Low Reset
    // Control Inputs                   //-------------------------------------
    logic [A-1:0] Instruction;          // Current Instruction Word
    logic         Zero;                 // ALU Zero Flag
    logic         Jump;                 // Jump Instruction Flag
    logic         Branch;               // Branch Instruction Flag
    logic [A-1:0] JumpTarget;           // Register-based jump target (JR/JALR)
    // Outputs                          //-------------------------------------
    logic [A-1:0] ProgramCounter;       // Program Counter Value

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic [A-1:0] i_Instruction;
    input logic         i_Zero;
    input logic         i_Jump;
    input logic         i_Branch;
    input logic [A-1:0] i_JumpTarget;
    begin
        Instruction = i_Instruction;
        Zero        = i_Zero;
        Jump        = i_Jump;
        Branch      = i_Branch;
        JumpTarget  = i_JumpTarget;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [A-1:0] o_Instruction;
    output logic         o_Zero;
    output logic         o_Jump;
    output logic         o_Branch;
    output logic [A-1:0] o_JumpTarget;
    begin
        #1ns;
        o_Instruction = Instruction;
        o_Zero        = Zero;
        o_Jump        = Jump;
        o_Branch      = Branch;
        o_JumpTarget  = JumpTarget;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [A-1:0] o_ProgramCounter;
    begin
        #1ns;
        o_ProgramCounter = ProgramCounter;
    end
    endtask : capture_outputs

endinterface : ProgramCounter_Interface
