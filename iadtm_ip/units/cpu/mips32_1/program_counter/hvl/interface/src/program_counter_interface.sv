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
    // Global Signals                   // Description(s)
    //----------------------------------//-----------------------------------------
    input  wire       i_clk             // Core Clock
);
    //-------------------------------------------------------------------------
    // Signals
    //-------------------------------------------------------------------------
    logic         i_rst_n;              // Active-Low Reset
    logic [A-1:0] instruction;          // RD-stage instruction (offset / jump target)
    logic [A-1:0] branch_pc;            // Fetch PC that travels with the RD-stage instruction
    logic         jump;                 // RD-stage instruction is a jump
    logic         redirect_fire;        // Load redirect_target (overrides stall)
    logic [A-1:0] redirect_target;      // Taken branch/jump target
    logic [A-1:0] jump_target;          // Register jump target (JR/JALR)
    logic         stall;                // Hold the PC
    logic         exception_taken;      // Load exception_vector (overrides everything)
    logic [A-1:0] exception_vector;     // Exception entry or ERET target
    logic [A-1:0] branch_target;        // Target of the RD-stage branch/jump (combinational)
    logic [A-1:0] program_counter;      // Program counter

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic [A-1:0] i_instruction;
    input logic [A-1:0] i_branch_pc;
    input logic         i_jump;
    input logic         i_redirect_fire;
    input logic [A-1:0] i_redirect_target;
    input logic [A-1:0] i_jump_target;
    input logic         i_stall;
    input logic         i_exception_taken;
    input logic [A-1:0] i_exception_vector;
    begin
        // Called at a clock edge: nonblocking, so the program counter register samples
        // the previous values at this edge and these apply to the next one.
        instruction      <= i_instruction;
        branch_pc        <= i_branch_pc;
        jump             <= i_jump;
        redirect_fire    <= i_redirect_fire;
        redirect_target  <= i_redirect_target;
        jump_target      <= i_jump_target;
        stall            <= i_stall;
        exception_taken  <= i_exception_taken;
        exception_vector <= i_exception_vector;
    end
    endtask : drive_inputs

    // This cycle's inputs, with the branch target they produce (edge + 2 ns, after the
    // driver has applied them at the edge and capture_pc has run).
    task capture_inputs;
    output logic [A-1:0] o_instruction;
    output logic [A-1:0] o_branch_pc;
    output logic         o_jump;
    output logic         o_redirect_fire;
    output logic [A-1:0] o_redirect_target;
    output logic [A-1:0] o_jump_target;
    output logic         o_stall;
    output logic         o_exception_taken;
    output logic [A-1:0] o_exception_vector;
    output logic [A-1:0] o_branch_target;
    begin
        #1ns;
        o_instruction      = instruction;
        o_branch_pc        = branch_pc;
        o_jump             = jump;
        o_redirect_fire    = redirect_fire;
        o_redirect_target  = redirect_target;
        o_jump_target      = jump_target;
        o_stall            = stall;
        o_exception_taken  = exception_taken;
        o_exception_vector = exception_vector;
        o_branch_target    = branch_target;
    end
    endtask : capture_inputs

    // The program counter the last edge loaded (edge + 1 ns).
    task capture_pc;
    output logic [A-1:0] o_program_counter;
    begin
        #1ns;
        o_program_counter = program_counter;
    end
    endtask : capture_pc

endinterface : program_counter_interface
