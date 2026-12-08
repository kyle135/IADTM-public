//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_instruction_register.sv
//  Module:      mos_6502_instruction_register
//  Description:
//      Instruction register that captures the current opcode and tracks whether
//      the opcode output is valid after reset.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_instruction_register
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_load,                // Latch enable for opcode
    input  wire  [D-1:0] i_data,                // Opcode byte from bus
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_opcode,              // Latched opcode
    output logic         o_ir_valid             // High after first successful load
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : IR_REG
        if (!i_rst_n) begin
            o_opcode   <= '0;
            o_ir_valid <= 1'b0;
        end
        else if (i_load) begin
            o_opcode   <= i_data;
            o_ir_valid <= 1'b1;
        end
    end : IR_REG

endmodule : mos_6502_instruction_register
`default_nettype wire
