//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_register_file.sv
//  Module:      mos_6502_register_file
//  Description:
//      Register storage for A, X, Y, stack-pointer, and processor-status state
//      used by the MOS 6502 skeleton.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_register_file
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Register width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic         i_clk,                 // System clock
    input  logic         i_rstn,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic         i_we_a,                // Write enable for accumulator
    input  logic         i_we_x,                // Write enable for X register
    input  logic         i_we_y,                // Write enable for Y register
    input  logic         i_we_sp,               // Write enable for stack pointer
    input  logic         i_we_p,                // Write enable for processor status
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic [D-1:0] i_a,                   // Next accumulator value
    input  logic [D-1:0] i_x,                   // Next X value
    input  logic [D-1:0] i_y,                   // Next Y value
    input  logic [D-1:0] i_sp,                  // Next SP value
    input  logic [D-1:0] i_p,                   // Next P value
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_a,                   // Accumulator register output
    output logic [D-1:0] o_x,                   // X register output
    output logic [D-1:0] o_y,                   // Y register output
    output logic [D-1:0] o_sp,                  // Stack pointer register output
    output logic [D-1:0] o_p                    // Processor status register output
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : REG_FILE
        if (!i_rstn) begin
            o_a  <= '0;
            o_x  <= '0;
            o_y  <= '0;
            o_sp <= 8'hFD;
            o_p  <= 8'h24;
        end
        else begin
            if (i_we_a) begin
                o_a <= i_a;
            end
            if (i_we_x) begin
                o_x <= i_x;
            end
            if (i_we_y) begin
                o_y <= i_y;
            end
            if (i_we_sp) begin
                o_sp <= i_sp;
            end
            if (i_we_p) begin
                o_p <= i_p;
            end
        end
    end : REG_FILE

endmodule : mos_6502_register_file
`default_nettype wire
