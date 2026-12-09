//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  alu_interface
//-------------------------------------------------------------------------------------------------
`timescale 1ns/1ns
interface  alu_interface
#(  //----------------------------------//---------------------------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//---------------------------------------------------------
    parameter integer D = 32,           // Data path width in bits
    parameter integer A = 32,           // Address width in bits
    parameter integer I = 16,           // Immediate field width in bits
    parameter integer T = 26,           // Target field width in bits
    parameter integer R = 32,           // Number of GPR registers
    parameter integer O = $clog2(R)     // GPR Address width in bits
)  (//----------------------------------//---------------------------------------------------------
    //                                  // Description(s)
    //----------------------------------//---------------------------------------------------------
    input  wire       i_clk               // Core Clock
);


    //-----------------------------------------------------------------------------------
    // Local Variables
    //-----------------------------------------------------------------------------------
    logic         i_rst_n;                 // Active-Low Reset
    // instruction Decode Inputs        //-----------------------------------------------
    logic [D-1:0] rd_instruction;       // The instruction being decoded
    logic         rd_instruction_valid;  // Indicates that the instruction is valid
    logic [O-1:0] rd_a_adr;             // GPR A Address
    logic [O-1:0] rd_b_adr;             // GPR B Address
    logic [O-1:0] rd_c_adr;             // GPR Write Address
    logic [I-1:0] rd_immediate;         // Immediate value
    logic [A-1:0] rd_program_counter;    // Program counter
    logic         rd_zero;              // instruction is zero
    logic         rd_jump;              // jump instruction
    logic [T-1:0] rd_target;            // Target address for jumps
    logic         rd_branch;            // branch instruction
    // Register Data Inputs             //-----------------------------------------------
    logic [D-1:0] rd_a_dat;             // GPR a register read data
    logic [D-1:0] rd_b_dat;             // GPR b register read data
    logic [D-1:0] rd_c_dat;             // GPR c register read data
    logic [D-1:0] rd_h_dat;             // SPR h register read data
    logic [D-1:0] rd_l_dat;             // SPR l register read data
    // alu Outputs                      //-----------------------------------------------
    logic [O-1:0] ex_c_adr;             // GPR c register write back address
    logic [D-1:0] ex_c_dat;             // GPR c register write back data
    logic         ex_c_val;             // GPR c register write back enable
    logic [D-1:0] ex_h_dat;             // SPR h register write back data
    logic         ex_h_val;             // SPR h register write back enable
    logic [D-1:0] ex_l_dat;             // SPR l register write back data
    logic         ex_l_val;             // SPR l register write back enable
    logic         ex_o_val;             // Overflow flag
    logic         ex_z_val;             // zero flag

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------    
    task drive_inputs;
    input logic [D-1:0] i_instruction;      // The instruction being decoded
    input logic [A-1:0] i_program_counter;   // Program counter
    input logic [D-1:0] i_gpr_a;            // GPR a register read data
    input logic [D-1:0] i_gpr_b;            // GPR b register read data
    input logic [D-1:0] i_gpr_c;            // GPR c register read data
    input logic [D-1:0] i_SPR_h;            // SPR h register read data
    input logic [D-1:0] i_SPR_l;            // SPR l register read data
    begin
        rd_instruction      = i_instruction;
        rd_instruction_valid = 1'b1;
        rd_a_adr            = i_instruction[25:21];
        rd_b_adr            = i_instruction[20:16];
        // The write address as instruction_decoder gives it: rd for SPECIAL and
        // SPECIAL2 instructions, rt for I-type ones.
        rd_c_adr            = ((i_instruction[31:26] inside {6'h00, 6'h1C})  // SPECIAL, SPECIAL2
                               || ((i_instruction[31:26] == 6'h1F) && (i_instruction[5:0] == 6'h20))) // BSHFL
                              ? i_instruction[15:11] : i_instruction[20:16];
        rd_immediate        = i_instruction[15:0];
        rd_program_counter   = i_program_counter;
        rd_zero             = (i_instruction == {D{1'b0}});
        rd_jump             = 1'b0;
        rd_target           = i_instruction[25:0];
        rd_branch           = 1'b0;
        rd_a_dat            = i_gpr_a;
        rd_b_dat            = i_gpr_b;
        rd_c_dat            = i_gpr_c;
        rd_h_dat            = i_SPR_h;
        rd_l_dat            = i_SPR_l;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [D-1:0] i_instruction;     // The instruction being decoded
    output logic [A-1:0] i_program_counter;  // Program counter
    output logic [D-1:0] i_gpr_a;           // GPR a register read data
    output logic [D-1:0] i_gpr_b;           // GPR b register read data
    output logic [D-1:0] i_gpr_c;           // GPR c register read data
    output logic [D-1:0] i_SPR_h;           // SPR h register read data
    output logic [D-1:0] i_SPR_l;           // SPR l register read data
    output logic         o_valid;           // Input valid flag
    begin
        #1ns;
        i_instruction    = rd_instruction;
        i_program_counter = rd_program_counter;
        i_gpr_a          = rd_a_dat;
        i_gpr_b          = rd_b_dat;
        i_gpr_c          = rd_c_dat;
        i_SPR_h          = rd_h_dat;
        i_SPR_l          = rd_l_dat;
        if (rd_instruction !== {D{1'b0}} &&
            rd_instruction !== {D{1'bx}} &&
            rd_instruction_valid === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_inputs

    task capture_outputs;   
    output logic [O-1:0] o_c_adr;   // GPR c write back address
    output logic [D-1:0] o_c_dat;   // GPR c write back data
    output logic         o_c_val;   // GPR c write back enable
    output logic [D-1:0] o_h_dat;   // SPR h write back data
    output logic         o_h_val;   // SPR h write back enable
    output logic [D-1:0] o_l_dat;   // SPR l write back data
    output logic         o_l_val;   // SPR l write back enable
    output logic         o_o_val;   // Overflow flag
    output logic         o_z_val;   // zero flag
    output logic         o_valid;   // Output valid flag
    begin
        #1ns;
        o_c_adr = ex_c_adr;
        o_c_dat = ex_c_dat;
        o_c_val = ex_c_val;
        o_h_dat = ex_h_dat;
        o_h_val = ex_h_val;
        o_l_dat = ex_l_dat;
        o_l_val = ex_l_val;
        o_o_val = ex_o_val;
        o_z_val = ex_z_val;
        // Valid if any output register is being written
        if (ex_c_val === 1'b1 | ex_h_val === 1'b1 | ex_l_val === 1'b1) begin
            o_valid = 1'b1;
        end else begin
            o_valid = 1'b0;
        end
    end
    endtask : capture_outputs

endinterface :  alu_interface

