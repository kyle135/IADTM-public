//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Interface
// Description:  UVM Interface for Registers (MIPS32 GPR) verification.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface Registers_Interface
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
    input  wire       clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Global
    //-------------------------------------------------------------------------
    logic         rstn;

    //-------------------------------------------------------------------------
    // Pipeline Control
    //-------------------------------------------------------------------------
    logic         id_Stall;             // OUTPUT
    logic         id_Flush;             // OUTPUT
    logic         rd_Stall;             // INPUT
    logic         rd_Flush;             // INPUT

    //-------------------------------------------------------------------------
    // Decoded Instruction Inputs
    //-------------------------------------------------------------------------
    logic [D-1:0] id_Instruction;
    logic         id_InstructionValid;
    logic [O-1:0] id_a_adr;
    logic [O-1:0] id_b_adr;
    logic [O-1:0] id_c_adr;
    logic [I-1:0] id_Immediate;
    logic [A-1:0] id_ProgramCounter;
    logic         id_Zero;
    logic         id_Jump;
    logic [T-1:0] id_Target;
    logic         id_Branch;

    //-------------------------------------------------------------------------
    // Decoded Instruction Outputs (pipeline register)
    //-------------------------------------------------------------------------
    logic [D-1:0] rd_Instruction;
    logic         rd_InstructionValid;
    logic [O-1:0] rd_a_adr;
    logic [O-1:0] rd_b_adr;
    logic [O-1:0] rd_c_adr;
    logic [I-1:0] rd_Immediate;
    logic [A-1:0] rd_ProgramCounter;
    logic         rd_Zero;
    logic         rd_Jump;
    logic [T-1:0] rd_Target;
    logic         rd_Branch;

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
    input logic         i_rd_Stall;
    input logic         i_rd_Flush;
    input logic [D-1:0] i_id_Instruction;
    input logic         i_id_InstructionValid;
    input logic [O-1:0] i_id_a_adr;
    input logic [O-1:0] i_id_b_adr;
    input logic [O-1:0] i_id_c_adr;
    input logic [I-1:0] i_id_Immediate;
    input logic [A-1:0] i_id_ProgramCounter;
    input logic         i_id_Zero;
    input logic         i_id_Jump;
    input logic [T-1:0] i_id_Target;
    input logic         i_id_Branch;
    input logic [O-1:0] i_wb_c_adr;
    input logic [D-1:0] i_wb_c_dat;
    input logic         i_wb_c_val;
    input logic [  3:0] i_wb_c_sel;
    input logic [D-1:0] i_wb_h_dat;
    input logic         i_wb_h_val;
    input logic [D-1:0] i_wb_l_dat;
    input logic         i_wb_l_val;
    begin
        rd_Stall            = i_rd_Stall;
        rd_Flush            = i_rd_Flush;
        id_Instruction      = i_id_Instruction;
        id_InstructionValid = i_id_InstructionValid;
        id_a_adr            = i_id_a_adr;
        id_b_adr            = i_id_b_adr;
        id_c_adr            = i_id_c_adr;
        id_Immediate        = i_id_Immediate;
        id_ProgramCounter   = i_id_ProgramCounter;
        id_Zero             = i_id_Zero;
        id_Jump             = i_id_Jump;
        id_Target           = i_id_Target;
        id_Branch           = i_id_Branch;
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
    output logic         o_rd_Stall;
    output logic         o_rd_Flush;
    output logic [D-1:0] o_id_Instruction;
    output logic         o_id_InstructionValid;
    output logic [O-1:0] o_id_a_adr;
    output logic [O-1:0] o_id_b_adr;
    output logic [O-1:0] o_id_c_adr;
    output logic [I-1:0] o_id_Immediate;
    output logic [A-1:0] o_id_ProgramCounter;
    output logic         o_id_Zero;
    output logic         o_id_Jump;
    output logic [T-1:0] o_id_Target;
    output logic         o_id_Branch;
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
        o_rd_Stall            = rd_Stall;
        o_rd_Flush            = rd_Flush;
        o_id_Instruction      = id_Instruction;
        o_id_InstructionValid = id_InstructionValid;
        o_id_a_adr            = id_a_adr;
        o_id_b_adr            = id_b_adr;
        o_id_c_adr            = id_c_adr;
        o_id_Immediate        = id_Immediate;
        o_id_ProgramCounter   = id_ProgramCounter;
        o_id_Zero             = id_Zero;
        o_id_Jump             = id_Jump;
        o_id_Target           = id_Target;
        o_id_Branch           = id_Branch;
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
    output logic         o_id_Stall;
    output logic         o_id_Flush;
    output logic [D-1:0] o_rd_Instruction;
    output logic         o_rd_InstructionValid;
    output logic [O-1:0] o_rd_a_adr;
    output logic [O-1:0] o_rd_b_adr;
    output logic [O-1:0] o_rd_c_adr;
    output logic [I-1:0] o_rd_Immediate;
    output logic [A-1:0] o_rd_ProgramCounter;
    output logic         o_rd_Zero;
    output logic         o_rd_Jump;
    output logic [T-1:0] o_rd_Target;
    output logic         o_rd_Branch;
    output logic [D-1:0] o_rd_a_dat;
    output logic [D-1:0] o_rd_b_dat;
    output logic [D-1:0] o_rd_c_dat;
    output logic [D-1:0] o_rd_h_dat;
    output logic [D-1:0] o_rd_l_dat;
    begin
        #1ns;
        o_id_Stall            = id_Stall;
        o_id_Flush            = id_Flush;
        o_rd_Instruction      = rd_Instruction;
        o_rd_InstructionValid = rd_InstructionValid;
        o_rd_a_adr            = rd_a_adr;
        o_rd_b_adr            = rd_b_adr;
        o_rd_c_adr            = rd_c_adr;
        o_rd_Immediate        = rd_Immediate;
        o_rd_ProgramCounter   = rd_ProgramCounter;
        o_rd_Zero             = rd_Zero;
        o_rd_Jump             = rd_Jump;
        o_rd_Target           = rd_Target;
        o_rd_Branch           = rd_Branch;
        o_rd_a_dat            = rd_a_dat;
        o_rd_b_dat            = rd_b_dat;
        o_rd_c_dat            = rd_c_dat;
        o_rd_h_dat            = rd_h_dat;
        o_rd_l_dat            = rd_l_dat;
    end
    endtask : capture_outputs

endinterface : Registers_Interface
