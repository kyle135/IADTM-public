//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_snd_mix.sv
//  Module:      ng_snd_mix
//  Description:
//      The sound mix (Gate 8): the YM2610's FM, ADPCM-A and ADPCM-B, and its SSG
//      averaged to the FM rate, to one signed 16-bit stereo sample at each FM sample
//      (144 YM2610 clocks, 55.5 kHz at 8 MHz).
//
//      At each i_fm_tick, for each side:
//
//        chip = clamp16(fm[3] + (adpcma >>> 1) + (adpcmb[1] >>> 1))
//        ssg  = (S[3] x 4161) >> 17
//        out  = clamp16(chip + ssg)
//
//      where x[n] is x at the n-th FM tick before this one (0 until there is one). The
//      delays line the sources up as ymfm has them, all from the same sample:
//      ng_adpcma's sum comes 3 FM samples after its sample starts, and ng_adpcmb's
//      output is 2 samples behind ymfm's. So FM and SSG come out 54 us later than they
//      could. ymfm's alignment has not been measured on a chip.
//
//      S is the sum of i_ssg at every i_ssg_tick since the previous i_fm_tick,
//      a tick in the same clock as this i_fm_tick included (it ends the window), and
//      clamp16 limits to -32768..32767. S saturates at 2^24 - 1. o_l and o_r follow
//      one clock after i_fm_tick, with o_tick, and hold until the next.
//
//      The levels follow ymfm's ym2610 and MAME's neogeo_stereo:
//        - ymfm adds the ADPCM to the FM and clamps to 16 bits (chip above); its FM
//          scale is ng_fm's, its ADPCM-A and ADPCM-B scales are exactly half of
//          ng_adpcma's and ng_adpcmb's, hence the >>> 1.
//        - ymfm averages the SSG to the FM rate and gives it as a third, mono output,
//          2/3 of its three channels' sum on a 16,382-per-channel scale: 4/3 of
//          ng_ssg's sum, whose channels reach 8191. MAME routes that output at 0.84
//          and FM at 0.98, so the SSG is 6/7 of FM's gain: 4/3 x 6/7 = 8/7 of i_ssg.
//          In ng, a window holds 36 SSG ticks (144 / 4), so ssg = 8/7 x S / 36 =
//          2 S / 63, which 4161 / 2^17 gives to 0.0004%.
//      MAME's overall 0.98 is left out: out is 1/0.98 of MAME's level. The SSG is
//      unsigned, so a tone adds a DC offset, as it does before the board's coupling
//      capacitors; a DC block belongs to Gate 10's audio output.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_snd_mix
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Sources (ng_ym2610)                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_ssg_tick,           // Pulse: an SSG sample on i_ssg
    input  wire  [15:0]   i_ssg,                // SSG, the sum of its 3 channels
    input  wire  signed [18:0] i_adpcma_l,      // ADPCM-A left, held between samples
    input  wire  signed [18:0] i_adpcma_r,      // ADPCM-A right
    input  wire  signed [15:0] i_adpcmb_l,      // ADPCM-B left, held between samples
    input  wire  signed [15:0] i_adpcmb_r,      // ADPCM-B right
    input  wire           i_fm_tick,            // Pulse: an FM sample on i_fm_l/_r
    input  wire  signed [17:0] i_fm_l,          // FM left
    input  wire  signed [17:0] i_fm_r,          // FM right
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [15:0] o_l,             // Left
    output logic signed [15:0] o_r              // Right
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [12:0] SSG_K  = 13'd4161;  // 2/63 in units of 2^-17
    localparam int          SSG_SH = 17;
    localparam int          FM_DLY = 3;         // FM and SSG delay, FM samples

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [23:0]  r_acc;                        // SSG sum of this window
    logic signed [17:0] r_fm_l [0:FM_DLY-1];    // FM of the last samples, [0] the latest
    logic signed [17:0] r_fm_r [0:FM_DLY-1];
    logic [19:0]  r_ssg [0:FM_DLY-1];           // SSG contributions, likewise
    logic signed [15:0] r_b_l;                  // ADPCM-B of the last sample
    logic signed [15:0] r_b_r;
    logic         r_tick;
    logic signed [15:0] r_l;
    logic signed [15:0] r_r;

    // Combinational signals
    logic [23:0]  c_acc;                        // r_acc with this clock's SSG sample
    logic [19:0]  c_ssg;                        // SSG contribution
    logic signed [15:0] c_l;                    // Mixed outputs
    logic signed [15:0] c_r;

    //-----------------------------------------------------------------------------------
    // Functions
    //-----------------------------------------------------------------------------------
    function automatic logic signed [15:0] clamp16(input logic signed [20:0] v);
        if (v > 21'sd32767)       return 16'sh7FFF;
        else if (v < -21'sd32768) return 16'sh8000;
        else                      return v[15:0];
    endfunction

    // One side: the chip's 16-bit sum, then the SSG.
    function automatic logic signed [15:0] mix(input logic signed [17:0] fm,
                                               input logic signed [18:0] a,
                                               input logic signed [15:0] b,
                                               input logic        [19:0] ssg);
        logic signed [18:0] ah;
        logic signed [15:0] bh;
        logic signed [20:0] chip;
        ah   = a >>> 1;
        bh   = b >>> 1;
        chip = 21'(fm) + 21'(ah) + 21'(bh);
        return clamp16(21'(clamp16(chip)) + $signed({1'b0, ssg}));
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : SSG_AVERAGE
        logic [24:0] sum;
        /* verilator lint_off UNUSEDSIGNAL */
        logic [36:0] prod;                      // Bits 16-0 are the fraction
        /* verilator lint_on UNUSEDSIGNAL */
        sum   = {1'b0, r_acc} + (i_ssg_tick ? 25'(i_ssg) : 25'd0);
        c_acc = sum[24] ? 24'hFF_FFFF : sum[23:0];
        prod  = 37'(c_acc) * 37'(SSG_K);
        c_ssg = prod[SSG_SH +: 20];
    end : SSG_AVERAGE

    assign c_l    = mix(r_fm_l[FM_DLY-1], i_adpcma_l, r_b_l, r_ssg[FM_DLY-1]);
    assign c_r    = mix(r_fm_r[FM_DLY-1], i_adpcma_r, r_b_r, r_ssg[FM_DLY-1]);
    assign o_tick = r_tick;
    assign o_l    = r_l;
    assign o_r    = r_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SAMPLE
        if (!i_rst_n) begin
            r_acc  <= 24'd0;
            r_tick <= 1'b0;
            r_l    <= 16'sd0;
            r_r    <= 16'sd0;
            r_b_l  <= 16'sd0;
            r_b_r  <= 16'sd0;
            for (int i = 0; i < FM_DLY; i++) begin
                r_fm_l[i] <= 18'sd0; r_fm_r[i] <= 18'sd0; r_ssg[i] <= 20'd0;
            end
        end
        else begin
            r_tick <= i_fm_tick;
            if (i_fm_tick) begin
                r_acc <= 24'd0;
                r_l   <= c_l;
                r_r   <= c_r;
                r_b_l <= i_adpcmb_l;
                r_b_r <= i_adpcmb_r;
                r_fm_l[0] <= i_fm_l;
                r_fm_r[0] <= i_fm_r;
                r_ssg[0]  <= c_ssg;
                for (int i = 1; i < FM_DLY; i++) begin
                    r_fm_l[i] <= r_fm_l[i-1]; r_fm_r[i] <= r_fm_r[i-1]; r_ssg[i] <= r_ssg[i-1];
                end
            end
            else begin
                r_acc <= c_acc;
            end
        end
    end : SAMPLE

endmodule : ng_snd_mix
`default_nettype wire
