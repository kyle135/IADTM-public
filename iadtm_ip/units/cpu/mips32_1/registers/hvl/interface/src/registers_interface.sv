//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_interface
// Description:  UVM Interface for registers (MIPS32 GPR) verification.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface registers_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D = 32,           // Data path width in bits
    parameter integer A = 32,           // Address width in bits
    parameter integer I = 16,           // Immediate field width in bits
    parameter integer T = 26,           // Target field width in bits
    parameter integer R = 32,           // Number of GPR registers
    parameter integer O = $clog2(R)     // GPR address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       i_clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Global
    //-------------------------------------------------------------------------
    logic         i_rst_n;

    //-------------------------------------------------------------------------
    // Pipeline Control
    //-------------------------------------------------------------------------
    logic         id_stall;             // OUTPUT
    logic         id_flush;             // OUTPUT
    logic         rd_stall;             // INPUT
    logic         rd_flush;             // INPUT

    //-------------------------------------------------------------------------
    // Decoded instruction Inputs
    //-------------------------------------------------------------------------
    logic [D-1:0] id_instruction;
    logic         id_instruction_valid;
    logic [O-1:0] id_a_adr;
    logic [O-1:0] id_b_adr;
    logic [O-1:0] id_c_adr;
    logic [I-1:0] id_immediate;
    logic [A-1:0] id_program_counter;
    logic         id_zero;
    logic         id_jump;
    logic [T-1:0] id_target;
    logic         id_branch;

    //-------------------------------------------------------------------------
    // Decoded instruction Outputs (pipeline register)
    //-------------------------------------------------------------------------
    logic [D-1:0] rd_instruction;
    logic         rd_instruction_valid;
    logic [O-1:0] rd_a_adr;
    logic [O-1:0] rd_b_adr;
    logic [O-1:0] rd_c_adr;
    logic [I-1:0] rd_immediate;
    logic [A-1:0] rd_program_counter;
    logic         rd_zero;
    logic         rd_jump;
    logic [T-1:0] rd_target;
    logic         rd_branch;

    //-------------------------------------------------------------------------
    // Register Read Outputs
    //-------------------------------------------------------------------------
    logic [D-1:0] rd_a_dat;
    logic [D-1:0] rd_b_dat;
    logic [D-1:0] rd_c_dat;
    logic [D-1:0] rd_h_dat;
    logic [D-1:0] rd_l_dat;

    //-------------------------------------------------------------------------
    // Write-Back Inputs
    //-------------------------------------------------------------------------
    logic [O-1:0] wb_c_adr;
    logic [D-1:0] wb_c_dat;
    logic         wb_c_val;
    logic [  3:0] wb_c_sel;
    logic [D-1:0] wb_h_dat;
    logic         wb_h_val;
    logic [D-1:0] wb_l_dat;
    logic         wb_l_val;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic         i_rd_stall;
    input logic         i_rd_flush;
    input logic [D-1:0] i_id_instruction;
    input logic         i_id_instruction_valid;
    input logic [O-1:0] i_id_a_adr;
    input logic [O-1:0] i_id_b_adr;
    input logic [O-1:0] i_id_c_adr;
    input logic [I-1:0] i_id_immediate;
    input logic [A-1:0] i_id_program_counter;
    input logic         i_id_zero;
    input logic         i_id_jump;
    input logic [T-1:0] i_id_target;
    input logic         i_id_branch;
    input logic [O-1:0] i_wb_c_adr;
    input logic [D-1:0] i_wb_c_dat;
    input logic         i_wb_c_val;
    input logic [  3:0] i_wb_c_sel;
    input logic [D-1:0] i_wb_h_dat;
    input logic         i_wb_h_val;
    input logic [D-1:0] i_wb_l_dat;
    input logic         i_wb_l_val;
    begin
        rd_stall            = i_rd_stall;
        rd_flush            = i_rd_flush;
        id_instruction      = i_id_instruction;
        id_instruction_valid = i_id_instruction_valid;
        id_a_adr            = i_id_a_adr;
        id_b_adr            = i_id_b_adr;
        id_c_adr            = i_id_c_adr;
        id_immediate        = i_id_immediate;
        id_program_counter   = i_id_program_counter;
        id_zero             = i_id_zero;
        id_jump             = i_id_jump;
        id_target           = i_id_target;
        id_branch           = i_id_branch;
        wb_c_adr            = i_wb_c_adr;
        wb_c_dat            = i_wb_c_dat;
        wb_c_val            = i_wb_c_val;
        wb_c_sel            = i_wb_c_sel;
        wb_h_dat            = i_wb_h_dat;
        wb_h_val            = i_wb_h_val;
        wb_l_dat            = i_wb_l_dat;
        wb_l_val            = i_wb_l_val;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic         o_rd_stall;
    output logic         o_rd_flush;
    output logic [D-1:0] o_id_instruction;
    output logic         o_id_instruction_valid;
    output logic [O-1:0] o_id_a_adr;
    output logic [O-1:0] o_id_b_adr;
    output logic [O-1:0] o_id_c_adr;
    output logic [I-1:0] o_id_immediate;
    output logic [A-1:0] o_id_program_counter;
    output logic         o_id_zero;
    output logic         o_id_jump;
    output logic [T-1:0] o_id_target;
    output logic         o_id_branch;
    output logic [O-1:0] o_wb_c_adr;
    output logic [D-1:0] o_wb_c_dat;
    output logic         o_wb_c_val;
    output logic [  3:0] o_wb_c_sel;
    output logic [D-1:0] o_wb_h_dat;
    output logic         o_wb_h_val;
    output logic [D-1:0] o_wb_l_dat;
    output logic         o_wb_l_val;
    begin
        #1ns;
        o_rd_stall            = rd_stall;
        o_rd_flush            = rd_flush;
        o_id_instruction      = id_instruction;
        o_id_instruction_valid = id_instruction_valid;
        o_id_a_adr            = id_a_adr;
        o_id_b_adr            = id_b_adr;
        o_id_c_adr            = id_c_adr;
        o_id_immediate        = id_immediate;
        o_id_program_counter   = id_program_counter;
        o_id_zero             = id_zero;
        o_id_jump             = id_jump;
        o_id_target           = id_target;
        o_id_branch           = id_branch;
        o_wb_c_adr            = wb_c_adr;
        o_wb_c_dat            = wb_c_dat;
        o_wb_c_val            = wb_c_val;
        o_wb_c_sel            = wb_c_sel;
        o_wb_h_dat            = wb_h_dat;
        o_wb_h_val            = wb_h_val;
        o_wb_l_dat            = wb_l_dat;
        o_wb_l_val            = wb_l_val;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic         o_id_stall;
    output logic         o_id_flush;
    output logic [D-1:0] o_rd_instruction;
    output logic         o_rd_instruction_valid;
    output logic [O-1:0] o_rd_a_adr;
    output logic [O-1:0] o_rd_b_adr;
    output logic [O-1:0] o_rd_c_adr;
    output logic [I-1:0] o_rd_immediate;
    output logic [A-1:0] o_rd_program_counter;
    output logic         o_rd_zero;
    output logic         o_rd_jump;
    output logic [T-1:0] o_rd_target;
    output logic         o_rd_branch;
    output logic [D-1:0] o_rd_a_dat;
    output logic [D-1:0] o_rd_b_dat;
    output logic [D-1:0] o_rd_c_dat;
    output logic [D-1:0] o_rd_h_dat;
    output logic [D-1:0] o_rd_l_dat;
    begin
        #1ns;
        o_id_stall            = id_stall;
        o_id_flush            = id_flush;
        o_rd_instruction      = rd_instruction;
        o_rd_instruction_valid = rd_instruction_valid;
        o_rd_a_adr            = rd_a_adr;
        o_rd_b_adr            = rd_b_adr;
        o_rd_c_adr            = rd_c_adr;
        o_rd_immediate        = rd_immediate;
        o_rd_program_counter   = rd_program_counter;
        o_rd_zero             = rd_zero;
        o_rd_jump             = rd_jump;
        o_rd_target           = rd_target;
        o_rd_branch           = rd_branch;
        o_rd_a_dat            = rd_a_dat;
        o_rd_b_dat            = rd_b_dat;
        o_rd_c_dat            = rd_c_dat;
        o_rd_h_dat            = rd_h_dat;
        o_rd_l_dat            = rd_l_dat;
    end
    endtask : capture_outputs

endinterface : registers_interface
