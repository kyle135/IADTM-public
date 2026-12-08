//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        binary_counter.sv
// Module:      binary_counter
// Description: Parameterizable synchronous binary up-counter.
//              Supports synchronous parallel load, count enable, and active-low
//              asynchronous reset.
//---------------------------------------------------------------------------------------
`default_nettype none
module binary_counter
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int WIDTH = 8             // Counter width in bits
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire             clk,        // Core clock
    input  wire             rst_n,       // Asynchronous reset (Active-Low)
    //----------------------------------//-----------------------------------------------
    // Control                          // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire             enable,     // Count enable (counts up when asserted)
    input  wire             load,       // Synchronous parallel load
    input  wire [WIDTH-1:0] load_val,   // Value to load
    //----------------------------------//-----------------------------------------------
    // Output                           // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [WIDTH-1:0] count       // Current counter value
);

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk, negedge rst_n) begin : COUNTER_BLOCK
        if      (!rst_n ) count <= {WIDTH{1'b0}};
        else if (load  ) count <= load_val;
        else if (enable) count <= count + 1'b1;
    end : COUNTER_BLOCK

endmodule : binary_counter
`default_nettype wire
