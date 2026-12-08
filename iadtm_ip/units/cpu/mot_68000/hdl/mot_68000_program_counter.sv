//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_program_counter.sv
//  Module:      mot_68000_program_counter
//  Description:
//      32-bit program counter for the Motorola 68000 (internally 32 bits; only A1-A23
//      reach the external bus). A single load port is provided; the increment-on-fetch
//      behaviour is added by the fetch/decode front end in Gate 2.
//
//  Date:        2026-08-29
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_program_counter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Program-counter width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low synchronous reset
    input  wire          i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Load port                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_wr,                  // Load enable
    input  wire  [D-1:0] i_wdat,                // Load value
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_pc                    // Current program counter
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Resets to 0 as a placeholder: the datasheet-defined reset value (PC loaded from
    // vector 1) requires the fetch front end (Gate 2) and bus sequencing (Gate 9).
    always_ff @(posedge i_clk or negedge i_rst_n) begin : PC_REG
        if      (!i_rst_n) o_pc <= '0;
        else if (i_ce) begin
            if (i_wr    ) o_pc <= i_wdat;
        end
    end : PC_REG

endmodule : mot_68000_program_counter
`default_nettype wire
