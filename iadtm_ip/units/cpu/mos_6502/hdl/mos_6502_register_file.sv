//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_we_a,                // Write enable for accumulator
    input  wire          i_we_x,                // Write enable for X register
    input  wire          i_we_y,                // Write enable for Y register
    input  wire          i_we_sp,               // Write enable for stack pointer
    input  wire          i_we_p,                // Write enable for processor status
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_a,                   // Next accumulator value
    input  wire  [D-1:0] i_x,                   // Next X value
    input  wire  [D-1:0] i_y,                   // Next Y value
    input  wire  [D-1:0] i_sp,                  // Next SP value
    input  wire  [D-1:0] i_p,                   // Next P value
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
    always_ff @(posedge i_clk, negedge i_rst_n) begin : REG_FILE
        if (!i_rst_n) begin
            o_a  <= '0;                             // On reset, initialize A to 0
            o_x  <= '0;                             // On reset, initialize X to 0
            o_y  <= '0;                             // On reset, initialize Y to 0
            o_sp <= 8'h00;                          // Reset sequence decrements S three times, to 0xFD
            o_p  <= 8'h24;                          // On reset, initialize P to 0x24 (IRQ disabled, bit 5 set, other bits clear)
        end
        else begin
            if (i_we_a ) o_a <= i_a;                // Only update A if write-enable is asserted
            if (i_we_x ) o_x <= i_x;                // Only update X if write-enable is asserted
            if (i_we_y ) o_y <= i_y;                // Only update Y if write-enable is asserted
            if (i_we_sp) o_sp <= i_sp;              // Only update SP if write-enable is asserted
            if (i_we_p ) o_p <= i_p;                // Only update P if write-enable is asserted
        end
    end : REG_FILE

endmodule : mos_6502_register_file
`default_nettype wire
