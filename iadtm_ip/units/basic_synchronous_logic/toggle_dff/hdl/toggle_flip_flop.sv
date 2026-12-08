//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        toggle_flip_flop.sv
// Module:      toggle_flip_flop
// Description: Toggle flip-flop (T-FF) top-level wrapper.
//              Passes through to behavioural_toggle_flip_flop.
//---------------------------------------------------------------------------------------
`default_nettype none
module toggle_flip_flop (
    //---------------------------------//--------------------------------------
    // Global Signal(s)                // Description(s)
    //---------------------------------//--------------------------------------
    input  wire clock,                 // Core Clock
    input  wire reset,                 // Core Logic Reset (Active-High)
    //---------------------------------//--------------------------------------
    // Input(s)                        // Description(s)
    //---------------------------------//--------------------------------------
    input  wire toggle,                // Toggle enable
    //---------------------------------//--------------------------------------
    // Output(s)                       // Description(s)
    //---------------------------------//--------------------------------------
    output wire dataOut                // Registered output
);

    behavioural_toggle_flip_flop u_behavioural_toggle_flip_flop (
        .clock  (clock  ),
        .reset  (reset  ),
        .toggle (toggle ),
        .dataOut(dataOut)
    );

endmodule : toggle_flip_flop
`default_nettype wire
