//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_snd.sv
//  Module:      s32x_snd
//  Description:
//      The sound mix: the Mega Drive's samples and the 32X's PWM, for each side:
//
//        pwm = (S x 5721) >> 22          S: i_pwm summed over 1,008 clocks from i_tick on
//        out = clamp16(md + pwm)
//
//      5721 / 2^22 is 1.375 / 1,008: the average over md's sample (53.3 kHz), so that PWM
//      cycles of any length do not alias, times 1.375. With that the PWM reaches +-22,528,
//      as much as 4.2 of the YM2612's channels. The manual gives no ratio: PicoDrive has 4
//      and MAME 4.8 at the longest cycle (it does not scale the width by the cycle, so it
//      is quieter at the usual ones). To be compared with hardware.
//
//      o_tick comes 3 clocks after i_tick. While the Mega Drive's reset button is held there
//      is no i_tick: S stays what it was after 1,008 clocks, and the output holds.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_snd
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Sources                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_tick,               // Pulse: new md samples, every 1,008 clocks
    input  wire  signed [15:0] i_md_l,          // md's, held between samples
    input  wire  signed [15:0] i_md_r,
    input  wire  signed [15:0] i_pwm_l,         // s32x_pwm's, -16,384 to 16,384
    input  wire  signed [15:0] i_pwm_r,
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [15:0] o_l,             // Left, held between samples
    output logic signed [15:0] o_r              // Right
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic signed [13:0] GAIN = 14'sd5721; // 1.375 / 1,008 in units of 2^-22
    localparam int                 SH   = 22;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic signed [25:0] r_acc [2];              // This sample so far
    logic signed [25:0] r_sum [2];              // The last one
    logic [ 9:0]        r_n;                    // Clocks in it, to 1,008
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [39:0] r_prod [2];             // Bits 21-0 are the fraction
    /* verilator lint_on UNUSEDSIGNAL */
    logic [ 1:0]        r_tick;
    logic signed [15:0] c_pwm [2];

    assign c_pwm[0] = i_pwm_l;
    assign c_pwm[1] = i_pwm_r;

    function automatic logic signed [15:0] mix(input logic signed [15:0] md, input logic signed [17:0] pwm);
        logic signed [18:0] sum;
        sum = 19'(md) + 19'(pwm);
        if (sum > 19'sd32767)       mix = 16'sh7FFF;
        else if (sum < -19'sd32768) mix = 16'sh8000;
        else                        mix = sum[15:0];
    endfunction

    always_ff @(posedge i_clk) begin : AVERAGE
        for (int k = 0; k < 2; k++) begin
            if (i_tick) begin
                r_sum[k] <= r_acc[k];
                r_acc[k] <= 26'(c_pwm[k]);
            end
            else if (r_n[9:4] != 6'h3F) r_acc[k] <= r_acc[k] + 26'(c_pwm[k]);
            r_prod[k] <= r_sum[k] * GAIN;
        end
        if (i_tick)                 r_n <= 10'd1;
        else if (r_n[9:4] != 6'h3F) r_n <= r_n + 10'd1;
        if (!i_rst_n) begin
            r_n <= 10'd0;
            for (int k = 0; k < 2; k++) begin
                r_acc[k] <= 26'sd0;
                r_sum[k] <= 26'sd0;
            end
        end
    end : AVERAGE

    always_ff @(posedge i_clk) begin : OUT
        if (!i_rst_n) begin
            r_tick <= 2'b00;
            o_tick <= 1'b0;
            o_l    <= 16'sd0;
            o_r    <= 16'sd0;
        end
        else begin
            r_tick <= {r_tick[0], i_tick};
            o_tick <= r_tick[1];
            if (r_tick[1]) begin
                o_l <= mix(i_md_l, r_prod[0][SH +: 18]);
                o_r <= mix(i_md_r, r_prod[1][SH +: 18]);
            end
        end
    end : OUT

endmodule : s32x_snd
`default_nettype wire
