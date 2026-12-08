//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_instruction_register.sv
//  Module:      mot_68000_instruction_register
//  Description:
//      Latches the 16-bit operation word fetched from the bus for the decoder to read.
//      The load strobe is driven by the fetch sequencer added with the bus-fidelity
//      work (Gate 9); until then it is tied off at the top level.
//
//  Date:        2026-08-29
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_instruction_register
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low synchronous reset
    input  wire          i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Load port                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_wr,                  // Load enable (opcode fetch complete)
    input  wire  [ 15:0] i_data,                 // Fetched operation word
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 15:0] o_opcode                // Latched operation word
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : IR_REG
        if      (!i_rst_n) o_opcode <= 16'h0000;
        else if (i_ce) begin
            if (i_wr    ) o_opcode <= i_data;
        end
    end : IR_REG

endmodule : mot_68000_instruction_register
`default_nettype wire
