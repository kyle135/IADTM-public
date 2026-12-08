//---------------------------------------------------------------------------------------
// Company       : It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer      : Kyle D. Gilsdorf
// Create Date   : 09/21/2013
// Design Name   : Toggle Flip-Flop (Behavioural)
// Module Name   : behavioural_toggle_flip_flop
// Project Name  : Basic Flip Flops
// Target Devices: Target Agnostic
// Tool versions : Tool Agnostic
// Description   : The following module
// Dependencies  : Hope. Magic. Love...
// Revision      :
//-----------------------------------------------------------------------------
`default_nettype none
module behavioural_toggle_flip_flop (
    //---------------------------------//--------------------------------------
    // Global Signal(s)                // Description(s)
    //---------------------------------//--------------------------------------
    input  wire clock,                 // Core Clock
    input  wire reset,                 // Core Logic Reset (Active-High)
    //---------------------------------//--------------------------------------
    // Input(s)                        // Description(s)
    //---------------------------------//--------------------------------------
    input  wire toggle,                // Operator
    //---------------------------------//--------------------------------------
    // Output(s)                       // Description(s)
    //---------------------------------//--------------------------------------
    output reg  dataOut                // Result
);

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------
    always @( posedge clock or posedge reset ) begin
        if ( reset ) begin
            dataOut <= 1'b0;
        end
        else if ( toggle ) begin
            dataOut <= ~dataOut;
        end
    end

endmodule : behavioural_toggle_flip_flop
`default_nettype wire