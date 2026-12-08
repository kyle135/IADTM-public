//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_instruction_register.sv
//  Module:      ricoh_5a22_instruction_register
//  Description:
//      Gate 2 instruction register: captures the fetched opcode byte and flags
//      when it is valid after reset. The decoder (ricoh_5a22_decoder) consumes
//      o_opcode combinationally.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_instruction_register
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_load,                // Latch enable for opcode
    input  wire  [7:0]   i_data,                // Opcode byte from bus
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_opcode,              // Latched opcode
    output logic         o_ir_valid             // High after first successful load
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : IR_REG
        if (!i_rst_n) begin
            o_opcode   <= 8'hEA;                // NOP: harmless decode before the first fetch
            o_ir_valid <= 1'b0;
        end
        else if (i_load) begin
            o_opcode   <= i_data;
            o_ir_valid <= 1'b1;
        end
    end : IR_REG

endmodule : ricoh_5a22_instruction_register
`default_nettype wire
