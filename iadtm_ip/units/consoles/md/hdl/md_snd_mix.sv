//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_snd_mix.sv
//  Module:      md_snd_mix
//  Description:
//      The sound mix (Gate 8): the YM2612's stereo output plus the PSG, averaged to the
//      same rate, as one signed 16-bit stereo sample every 1,008 master clocks (53.3
//      kHz). For each side:
//
//        psg = (S x 4161) >> 22          S: i_psg summed over the last 1,008 clocks
//        out = clamp16(fm + psg)
//
//      4161 / 2^22 is 1 / 1,008 to 0.0004%, so psg is i_psg's average. The PSG changes
//      every 240 clocks and a tone can reach 112 kHz, so taking its level once a sample
//      would alias; the average does not depend on where the samples fall.
//
//      The sample counter is this module's own and never stops: the YM2612 stops while
//      the Z80's reset line is low, and the PSG must go on. An FM sample also takes 1,008
//      clocks, so each is used once, except around such a reset.
//
//      Both sources carry an offset (the FM +504 in silence, the PSG half of each tone's
//      swing), which the console's coupling capacitors remove. A DC block, and the
//      console's low-pass filter, belong to the board's audio output.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module md_snd_mix
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Sources                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  signed [16:0] i_fm_l,          // YM2612 left, held between samples
    input  wire  signed [16:0] i_fm_r,          // YM2612 right
    input  wire  [13:0]   i_psg,                // PSG level, unsigned
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [15:0] o_l,             // Left, held between samples
    output logic signed [15:0] o_r              // Right
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer      SAMPLE_MCLK = 1008; // Master clocks per sample
    localparam logic [12:0] PSG_K       = 13'd4161; // 1 / 1,008 in units of 2^-22
    localparam integer      PSG_SH      = 22;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 9:0]  r_cnt;                        // Clock within the sample
    logic [23:0]  r_acc;                        // PSG sum so far (at most 16,514,064)
    logic [13:0]  r_psg;                        // PSG average
    logic         r_end;                        // r_psg is new
    logic         r_tick;
    logic signed [15:0] r_l;
    logic signed [15:0] r_r;

    // Combinational signals
    logic         c_last;                       // Last clock of a sample
    logic [23:0]  c_acc;                        // r_acc with this clock's level
    /* verilator lint_off UNUSEDSIGNAL */
    logic [36:0]  c_prod;                       // Bits 21-0 are the fraction
    /* verilator lint_on UNUSEDSIGNAL */

    //-----------------------------------------------------------------------------------
    // Functions
    //-----------------------------------------------------------------------------------
    function automatic logic signed [15:0] mix(input logic signed [16:0] fm,
                                               input logic        [13:0] psg);
        logic signed [17:0] sum;
        sum = 18'(fm) + $signed({4'd0, psg});
        if (sum > 18'sd32767)       mix = 16'sh7FFF;
        else if (sum < -18'sd32768) mix = 16'sh8000;
        else                        mix = sum[15:0];
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign c_last = (r_cnt == 10'(SAMPLE_MCLK - 1));
    assign c_acc  = r_acc + 24'(i_psg);
    assign c_prod = 37'(c_acc) * 37'(PSG_K);
    assign o_tick = r_tick;
    assign o_l    = r_l;
    assign o_r    = r_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SAMPLE
        if (!i_rst_n) begin
            r_cnt  <= 10'd0;
            r_acc  <= 24'd0;
            r_psg  <= 14'd0;
            r_end  <= 1'b0;
            r_tick <= 1'b0;
            r_l    <= 16'sd0;
            r_r    <= 16'sd0;
        end
        else begin
            r_cnt  <= c_last ? 10'd0 : r_cnt + 10'd1;
            r_acc  <= c_last ? 24'd0 : c_acc;
            r_end  <= c_last;
            r_tick <= r_end;
            if (c_last)
                r_psg <= c_prod[PSG_SH +: 14];
            if (r_end) begin
                r_l <= mix(i_fm_l, r_psg);
                r_r <= mix(i_fm_r, r_psg);
            end
        end
    end : SAMPLE

endmodule : md_snd_mix
`default_nettype wire
