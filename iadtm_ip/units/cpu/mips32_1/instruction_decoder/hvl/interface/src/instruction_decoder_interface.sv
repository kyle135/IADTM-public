//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_interface
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface instruction_decoder_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D  = 32,          // Data path width in bits
    parameter integer A  = 32,          // Address width in bits
    parameter integer I  = 16,          // Immediate field width in bits
    parameter integer T  = 26,          // Target field width in bits
    parameter integer R  = 32,          // Number of GPR registers
    parameter integer O  = $clog2(R)    // GPR Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       i_clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Local Variables
    //-------------------------------------------------------------------------
    logic         i_rst_n;                 // Active-Low Reset
    // Pipeline Control                 //-------------------------------------
    logic         if_stall;             // Stall IF/ID Pipeline (DUT output)
    logic         if_flush;             // Flush IF/ID Pipeline (DUT output)
    logic         rd_stall;             // Stall ID/RD Pipeline (TB drives)
    logic         rd_flush;             // Flush ID/RD Pipeline (TB drives)
    // instruction Fetch Inputs         //-------------------------------------
    logic [D-1:0] if_instruction;       // instruction from IF stage
    logic         if_instruction_valid;  // instruction valid flag
    logic [A-1:0] if_program_counter;    // Program counter from IF stage
    // Decoded instruction Outputs      //-------------------------------------
    logic [D-1:0] id_instruction;       // Passed-through instruction
    logic         id_instruction_valid;  // instruction valid
    logic [O-1:0] id_a_adr;             // GPR A Address (rs)
    logic [O-1:0] id_b_adr;             // GPR B Address (rt)
    logic [O-1:0] id_c_adr;             // GPR Write Address (rd)
    logic [I-1:0] id_immediate;         // Immediate value
    logic [A-1:0] id_program_counter;    // Program counter
    logic         id_zero;              // instruction is zero
    logic         id_jump;              // jump instruction flag
    logic [T-1:0] id_target;            // jump target address
    logic         id_branch;            // branch instruction flag

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic [D-1:0] i_instruction;
    input logic         i_instructionValid;
    input logic [A-1:0] i_program_counter;
    input logic         i_rd_stall;
    input logic         i_rd_flush;
    begin
        if_instruction      = i_instruction;
        if_instruction_valid = i_instructionValid;
        if_program_counter   = i_program_counter;
        rd_stall            = i_rd_stall;
        rd_flush            = i_rd_flush;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [D-1:0] o_instruction;
    output logic         o_instructionValid;
    output logic [A-1:0] o_program_counter;
    output logic         o_rd_stall;
    output logic         o_rd_flush;
    output logic         o_valid;
    begin
        #1ns;
        o_instruction      = if_instruction;
        o_instructionValid = if_instruction_valid;
        o_program_counter   = if_program_counter;
        o_rd_stall         = rd_stall;
        o_rd_flush         = rd_flush;
        if (if_instruction !== {D{1'bx}} && if_instruction_valid === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [D-1:0] o_instruction;
    output logic         o_instructionValid;
    output logic [O-1:0] o_a_adr;
    output logic [O-1:0] o_b_adr;
    output logic [O-1:0] o_c_adr;
    output logic [I-1:0] o_Immediate;
    output logic [A-1:0] o_program_counter;
    output logic         o_zero;
    output logic         o_jump;
    output logic [T-1:0] o_Target;
    output logic         o_branch;
    output logic         o_if_stall;
    output logic         o_if_flush;
    output logic         o_valid;
    begin
        #1ns;
        o_instruction      = id_instruction;
        o_instructionValid = id_instruction_valid;
        o_a_adr            = id_a_adr;
        o_b_adr            = id_b_adr;
        o_c_adr            = id_c_adr;
        o_Immediate        = id_immediate;
        o_program_counter   = id_program_counter;
        o_zero             = id_zero;
        o_jump             = id_jump;
        o_Target           = id_target;
        o_branch           = id_branch;
        o_if_stall         = if_stall;
        o_if_flush         = if_flush;
        // Valid when instruction valid is asserted and not in reset/flush
        if (id_instruction_valid === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_outputs

endinterface : instruction_decoder_interface
