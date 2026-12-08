//-----------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company       : It's All Digital To Me
// Engineer      : Kyle D. Gilsdorf
// File:           structural_positive_edge_detect_dff.sv
// Module:         structural_positive_edge_detect
// Description   : Structural positive (rising) edge detector.
//                 Instantiates a D flip-flop to delay the signal one cycle;
//                 pulse = signal & ~delayed_signal.
//                 Active-high synchronous reset.
//-----------------------------------------------------------------------------
`default_nettype none
module structural_positive_edge_detect (
    //---------------------------------//--------------------------------------
    // Global Signal(s)                // Description(s)
    //---------------------------------//--------------------------------------
    input  wire clock,                 // Core Clock
    input  wire reset,                 // Core Logic Reset (Active-High)
    //---------------------------------//--------------------------------------
    // Input(s)                        // Description(s)
    //---------------------------------//--------------------------------------
    input  wire signal,                // Incoming signal to edge detect
    //---------------------------------//--------------------------------------
    // Output(s)                       // Description(s)
    //---------------------------------//--------------------------------------
    output wire pulse                  // One-clock-wide pulse on rising edge
);

    wire q_del;   // Delayed signal (one clock behind)
    wire q_del_b; // Complement of delayed signal

    // Instantiate a D flip-flop: active-high synchronous reset
    behavioral_dff #(
        .ENABLE_RESET      (1'b1),
        .SYNCHRONOUS_RESET (1'b1),
        .ACTIVE_LOW_RESET  (1'b0),
        .RESET_VALUE       (1'b0)
    ) u_delay_dff (
        .clk (clock ),
        .rst (reset ),
        .d   (signal),
        .q   (q_del ),
        .q_b (q_del_b)
    );

    // Pulse when current signal is high and delayed is low (rising edge)
    assign pulse = signal & q_del_b;

endmodule : structural_positive_edge_detect
`default_nettype wire
