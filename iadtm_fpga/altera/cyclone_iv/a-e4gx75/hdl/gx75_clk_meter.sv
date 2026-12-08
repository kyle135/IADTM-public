//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_clk_meter.sv
//  Module:      gx75_clk_meter
//  Description:
//      Measures a clock against a reference clock. A counter runs on i_clk_meas;
//      its value divided by 16 crosses into i_clk_ref as Gray code (one bit
//      changes per 16 measured edges, so the crossing is safe while the measured
//      clock is below 16x the reference). At each i_window pulse (reference
//      domain) o_count takes the number of measured edges since the previous
//      pulse, rounded down to a multiple of 16. A stopped clock reads 0.
//
//      o_heartbeat is bit HB of the measured-domain counter, for an LED.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_clk_meter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer HB = 24                   // Heartbeat bit of the measured counter
)  (//------------------------------------------//---------------------------------------
    // Clocks                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk_meas,              // Clock being measured
    input  wire        i_clk_ref,               // Reference clock
    //------------------------------------------//---------------------------------------
    // Control and results                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_window,                // One i_clk_ref cycle: close a window
    output reg  [31:0] o_count = 32'd0,         // Measured edges in the last window
    output wire        o_heartbeat              // Measured-domain counter bit HB
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [31:0] r_cnt  = 32'd0;                 // Measured-domain counter
    reg  [27:0] r_gray = 28'd0;                 // Gray code of r_cnt[31:4] (measured domain)
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg  [27:0] r_s1   = 28'd0;                 // First synchronizer stage (reference domain)
    reg  [27:0] r_s2   = 28'd0;                 // Second synchronizer stage
    reg  [27:0] r_last = 28'd0;                 // Binary value at the previous window
    reg  [27:0] w_bin;                          // r_s2 decoded to binary

    //-----------------------------------------------------------------------------------
    // Combinational logic
    //-----------------------------------------------------------------------------------
    assign o_heartbeat = r_cnt[HB];

    always @(*) begin
        w_bin[27] = r_s2[27];
        for (int i = 26; i >= 0; i--)
            w_bin[i] = w_bin[i+1] ^ r_s2[i];
    end

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk_meas) begin
        r_cnt  <= r_cnt + 32'd1;
        r_gray <= r_cnt[31:4] ^ (r_cnt[31:4] >> 1);
    end

    always @(posedge i_clk_ref) begin
        r_s1 <= r_gray;
        r_s2 <= r_s1;
        if (i_window) begin
            o_count <= {w_bin - r_last, 4'd0};
            r_last  <= w_bin;
        end
    end

endmodule : gx75_clk_meter
`default_nettype wire
