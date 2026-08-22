//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_interface
// Description:  UVM Interface for program_counter verification.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface program_counter_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer A  = 32           // Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       i_clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Local Variables
    //-------------------------------------------------------------------------
    logic         i_rst_n;                 // Active-Low Reset
    // Control Inputs                   //-------------------------------------
    logic [A-1:0] instruction;          // Current instruction Word
    logic         zero;                 // alu zero Flag
    logic         jump;                 // jump instruction Flag
    logic         branch;               // branch instruction Flag
    logic [A-1:0] jump_target;           // Register-based jump target (JR/JALR)
    // Outputs                          //-------------------------------------
    logic [A-1:0] program_counter;       // Program counter Value

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic [A-1:0] i_instruction;
    input logic         i_zero;
    input logic         i_jump;
    input logic         i_branch;
    input logic [A-1:0] i_jump_target;
    begin
        instruction = i_instruction;
        zero        = i_zero;
        jump        = i_jump;
        branch      = i_branch;
        jump_target  = i_jump_target;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [A-1:0] o_instruction;
    output logic         o_zero;
    output logic         o_jump;
    output logic         o_branch;
    output logic [A-1:0] o_jump_target;
    begin
        #1ns;
        o_instruction = instruction;
        o_zero        = zero;
        o_jump        = jump;
        o_branch      = branch;
        o_jump_target  = jump_target;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [A-1:0] o_program_counter;
    begin
        #1ns;
        o_program_counter = program_counter;
    end
    endtask : capture_outputs

endinterface : program_counter_interface
