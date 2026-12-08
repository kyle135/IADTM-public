//---------------------------------------------------------------------------------------
// Company       : It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer      : Kyle D. Gilsdorf
// Create Date   : 09/21/2013
// Design Name   : Toggle Flip-Flop (Structural)
// Module Name   : behavioural_toggle_flip_flop
// Project Name  : Basic Flip Flops
// Target Devices: Target Agnostic
// Tool versions : Tool Agnostic
// Description   : The following module
// Dependencies  : Hope. Magic. Love...
// Revision      :
//-----------------------------------------------------------------------------
//---------------------------------------------------------------------------------------
// Company       : It's All Digital To Me
// Engineer      : Kyle D. Gilsdorf
// Create Date   : 09/21/2013
// Design Name   : Toggle Flip-Flop (Structural)
// Module Name   : behavioural_toggle_flip_flop
// Project Name  : Basic Flip Flops
// Target Devices: Target Agnostic
// Tool versions : Tool Agnostic
// Description   : The following module
// Dependencies  : Hope. Magic. Love...
// Revision      :
//-----------------------------------------------------------------------------
`default_nettype none
module structural_toggle_flip_flop (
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

    //---------------------------------------------------------------------------
    // T-FF structural principle: D = T XOR Q
    // A D-FF with feedback through XOR on the D input implements a T-FF.
    //   When toggle=1: D = 1 XOR Q = ~Q  → flip
    //   When toggle=0: D = 0 XOR Q =  Q  → hold
    //---------------------------------------------------------------------------
    wire d_in;
    assign d_in = toggle ^ dataOut;

    // Instantiate a D flip-flop with active-high asynchronous reset
    behavioral_dff #(
        .ENABLE_RESET      (1'b1),
        .SYNCHRONOUS_RESET (1'b0),  // asynchronous
        .ACTIVE_LOW_RESET  (1'b0),  // active-high
        .RESET_VALUE       (1'b0)
    ) u_dff (
        .clk (clock  ),
        .rst (reset  ),
        .d   (d_in   ),
        .q   (dataOut),
        .q_b (       )
    );

endmodule : structural_toggle_flip_flop
`default_nettype wire

