//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        debounce.sv
//  Module:      debounce
//  Description:
//      Two-stage synchronizer + saturating-counter debounce filter for a single
//      asynchronous board input (push-button, switch, etc.). The input is first
//      synchronized into the local clock domain, then a counter must saturate at
//      DEBOUNCE_TICKS consecutive samples agreeing with the current output level
//      before the output is allowed to change. This rejects mechanical bounce and
//      metastability without any board-specific timing assumptions.
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module debounce
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer DEBOUNCE_TICKS = 50_000,     // Clocks the input must be stable before the output changes
    parameter bit     RST_VALUE      = 1'b0        // Output/synchronizer reset value
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_clk,                          // Sampling clock
    input  wire  i_rst_n,                         // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Raw / filtered I/O                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_raw,                           // Asynchronous input pin
    output reg   o_clean                          // Synchronized, debounced output
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg [1:0]  r_sync;                            // Two-stage synchronizer shift register
    reg [31:0] r_stable_count;                    // Consecutive-sample counter vs. o_clean

    wire w_sync_out = r_sync[1];                  // Synchronized (but not yet debounced) sample

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_sync         <= {2{RST_VALUE}};
            o_clean        <= RST_VALUE;
            r_stable_count <= 32'd0;
        end
        else begin
            r_sync <= {r_sync[0], i_raw};

            if (w_sync_out == o_clean) begin
                r_stable_count <= 32'd0;
            end
            else if (r_stable_count >= DEBOUNCE_TICKS - 1) begin
                o_clean        <= w_sync_out;
                r_stable_count <= 32'd0;
            end
            else begin
                r_stable_count <= r_stable_count + 32'd1;
            end
        end
    end

endmodule : debounce
`default_nettype wire
