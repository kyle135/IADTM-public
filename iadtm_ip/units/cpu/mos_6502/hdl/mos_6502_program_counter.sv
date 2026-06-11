//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_program_counter.sv
//  Module:      mos_6502_program_counter
//  Description:
//      Program counter for the MOS 6502 core skeleton. Supports increment and
//      explicit load, with reset to the 6502 reset vector address.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_program_counter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16                    // Address width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic         i_clk,                 // System clock
    input  logic         i_rstn,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic         i_inc,                 // Program counter increment enable
    input  logic         i_load,                // Program counter load enable
    //------------------------------------------//---------------------------------------
    // Inputs and outputs                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic [A-1:0] i_next_pc,             // Next PC value when load enabled
    output logic [A-1:0] o_pc                   // Current program counter
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : PC_REG
        if (!i_rstn) begin
            o_pc <= A'(16'hFFFC);
        end
        else if (i_load) begin
            o_pc <= i_next_pc;
        end
        else if (i_inc) begin
            o_pc <= o_pc + A'(16'd1);
        end
    end : PC_REG

endmodule : mos_6502_program_counter
`default_nettype wire
