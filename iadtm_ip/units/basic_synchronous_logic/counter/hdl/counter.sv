//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  File:        counter.sv
//  Module:      counter
//  Description: Parameterizable synchronous counter. Counts up on each clock cycle
//               when 'inc' is asserted. Supports asynchronous active-low reset.
//  Date:        2025-07-24
//---------------------------------------------------------------------------------------
module counter
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       C = 10          //
)  (//----------------------------------//-----------------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // Core clock
    input  wire         i_rst_n,        // Reset (active-low, asynchronous)
    input  wire         i_inc,          // Increment counter (note: increments per cycle when asserted)
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [C-1:0] o_cnt           // Counter value
);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk, negedge i_rst_n)
        if      (~i_rst_n) o_cnt <= {C{1'b0}};
        else if (i_inc   ) o_cnt <= o_cnt + {{(C-1){1'b0}}, 1'b1};

endmodule : counter
`default_nettype none
