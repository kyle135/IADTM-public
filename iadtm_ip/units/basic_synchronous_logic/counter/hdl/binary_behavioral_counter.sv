//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        binary_behavioral_counter.sv
// Module:      binary_behavioral_counter
// Description: Parameterizable synchronous up/down counter (pointer).
//              Increment has priority over decrement. Active-high synchronous reset.
//---------------------------------------------------------------------------------------
`default_nettype none
module binary_behavioral_counter
#(  //-----------------------------------------//----------------------------------------
    // Parameter(s)                            // Description(s)
    //-----------------------------------------//----------------------------------------
    parameter int WIDTH = 5                    // Address/pointer width in bits
)  (//-----------------------------------------//----------------------------------------
    // Clocks and resets                       // Description(s)
    //-----------------------------------------//----------------------------------------
    input  wire             i_clk,             // Core clock
    input  wire             i_rst,             // Synchronous reset (active-high)
    //-----------------------------------------//----------------------------------------
    // Control                                 // Description(s)
    //-----------------------------------------//----------------------------------------
    input  wire             i_decrement,       // Decrement pointer
    input  wire             i_increment,       // Increment pointer
    //-----------------------------------------//----------------------------------------
    // Output                                  // Description(s)
    //-----------------------------------------//----------------------------------------
    output reg  [WIDTH:0]   o_pointer          // Pointer value
);
    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : POINTER_REG
        if      (i_rst      ) o_pointer <= '0;
        else if (i_increment) o_pointer <= o_pointer + 1'b1;
        else if (i_decrement) o_pointer <= o_pointer - 1'b1;
    end : POINTER_REG

endmodule : binary_behavioral_counter
`default_nettype wire