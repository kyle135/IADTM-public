//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdor@asu.edu)
//  File:        counter.sv
//  Module:      counter
//  Description: Parameterizable synchronous counter. Counts down on each clock cycle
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
    input  wire         clk,            // Core clock
    input  wire         rstn,           // Reset (Active-Low)
    input  wire         inc,            // Increment counter
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [C-1:0] cnt             // counter value
);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn)
        if      (~rstn) cnt <= {C{1'b0}};
        else if (inc  ) cnt <= C'(cnt - 1);

endmodule : counter
`default_nettype none
