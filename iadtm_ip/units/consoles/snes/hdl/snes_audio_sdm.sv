//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_audio_sdm.sv
//  Module:      snes_audio_sdm
//  Description:
//      Second-order delta-sigma modulator for one audio channel: a signed 16-bit sample in, one
//      bit out at the master clock, for a pin with an RC low-pass filter. The sample holds
//      between i_valid pulses. The input range is cut to a quarter below full scale, within
//      which a second-order loop is stable.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_audio_sdm
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Audio                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_sample,             // Signed sample
    input  wire           i_valid,              // Load the sample
    output logic          o_bit                 // 1-bit output
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int                 ACC = 24;    // Integrators: room for the loop's swing
    localparam logic signed [ACC-1:0] FEEDBACK = 24'sd32768;    // Output step, at full scale

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic signed [ACC-1:0] r_input;             // Held sample, scaled by 3/4
    logic signed [ACC-1:0] r_int1;              // First integrator
    logic signed [ACC-1:0] r_int2;              // Second integrator

    // Wire / connectivity signals
    wire  signed [ACC-1:0] w_sample;            // Sample, sign-extended
    wire  signed [ACC-1:0] w_fb;                // Feedback for the present output
    wire  signed [ACC-1:0] w_int1_next;
    wire  signed [ACC-1:0] w_int2_next;

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_sample    = {{(ACC-16){i_sample[15]}}, i_sample};
    assign w_fb        = o_bit ? FEEDBACK : -FEEDBACK;
    assign w_int1_next = r_int1 + r_input - w_fb;
    assign w_int2_next = r_int2 + w_int1_next - w_fb;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MODULATOR
        if (!i_rst_n) begin
            r_input <= '0;
            r_int1  <= '0;
            r_int2  <= '0;
            o_bit   <= 1'b0;
        end
        else begin
            if (i_valid) r_input <= (w_sample >>> 1) + (w_sample >>> 2);
            r_int1 <= w_int1_next;
            r_int2 <= w_int2_next;
            o_bit  <= !w_int2_next[ACC-1];
        end
    end : MODULATOR

endmodule : snes_audio_sdm
`default_nettype wire
