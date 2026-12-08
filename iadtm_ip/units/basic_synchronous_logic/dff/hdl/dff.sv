//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        DFF.sv
// Module:      dff
// Description: Parameterizable D flip-flop top-level wrapper.
//              Instantiates behavioral_dff with configurable reset mode.
//              Not usable under Quartus, which treats the name `dff` as its DFF
//              primitive: instantiate behavioral_dff or structural_dff there.
//---------------------------------------------------------------------------------------
`default_nettype none
module dff
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter  ENABLE_RESET      = 1'b1,  // 1 = reset present, 0 = no reset
    parameter  SYNCHRONOUS_RESET = 1'b1,  // 1 = sync, 0 = async
    parameter  ACTIVE_LOW_RESET  = 1'b1,  // 1 = active-low, 0 = active-high
    parameter  RESET_VALUE       = 1'b0   // Value to apply on reset
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire clk,                    // Core clock
    input  wire rst,                    // Reset (polarity set by ACTIVE_LOW_RESET)
    //----------------------------------//-----------------------------------------------
    // Data                             // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire d,                      // Data in
    output wire q,                      // Data out
    output wire q_b                     // Data out (complemented)
);

    behavioral_dff #(
        .ENABLE_RESET      (ENABLE_RESET     ),
        .SYNCHRONOUS_RESET (SYNCHRONOUS_RESET),
        .ACTIVE_LOW_RESET  (ACTIVE_LOW_RESET ),
        .RESET_VALUE       (RESET_VALUE      )
    ) u_behavioral_dff (
        .clk (clk),
        .rst (rst),
        .d   (d  ),
        .q   (q  ),
        .q_b (q_b)
    );

endmodule : dff
`default_nettype wire
