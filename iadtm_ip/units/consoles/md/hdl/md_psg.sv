//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_psg.sv
//  Module:      md_psg
//  Description:
//      The PSG inside the VDP (Gate 8): an SN76489 as Sega integrated it, with three
//      square-wave tones and a noise channel, mono. sms_psg does not fit here: it has no
//      clock enable, its noise cannot follow tone 3, and its output is one PWM bit.
//
//      Writes (i_wr, one clock):
//        1 c c t d d d d   select channel cc's register t, and write its low 4 bits
//        0 - d d d d d d   write the selected register again
//      Registers: t = 1 is the attenuation (4 bits, 2 dB a step, 15 off). t = 0 is a
//      tone's 10-bit period (the first form writes bits 3-0, the second bits 9-4), or,
//      for channel 3, the noise control: D2 white, D1-D0 rate.
//
//      The generators step every 16 i_ce (240 master clocks, 223.7 kHz):
//        - Tone: the output toggles every N steps, a period of 0 counting as 1. A new N
//          takes effect at the next toggle.
//        - Noise: a 16-bit shift register moves at each rising edge of its clock, which
//          toggles every 16, 32 or 64 steps, or is tone 3's output at rate 3. Its bit 0
//          is the output. The bit shifted in is bit 0 (periodic) or bit 0 ^ bit 3
//          (white). Any write to the noise control sets the register to $8000.
//
//      o_level is the sum of the channels whose output is high, 2,800 for each at
//      attenuation 0: at most 11,200, unsigned, so a tone carries an offset of half its
//      swing. Reset leaves every channel off and tone 2's attenuation selected, as a
//      console powers on.
//
//      The rules and the level are Genesis Plus GX's (psg.c): its 2,800 x 1.5 against an
//      FM channel of +-8,192, which its author matched to a model 1 (VA4), is 2,800
//      against md_fm's channel of about +-5,460.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module md_psg
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // PSG clock enable, MCLK / 15
    //------------------------------------------//---------------------------------------
    // Register port                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse
    input  wire  [ 7:0]   i_dat,                // Write data
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [13:0]   o_level               // Sum of the four channels, 0-11,200
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [ 2:0] SEL_NOISE = 3'b110; // Noise control
    localparam logic [ 2:0] SEL_RESET = 3'b011; // Tone 2's attenuation
    localparam logic [15:0] LFSR_INIT = 16'h8000;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 2:0]  r_sel;                        // Selected register {channel, t}
    logic [ 9:0]  r_per [3];                    // Tone periods
    logic [ 2:0]  r_noise;                      // {white, rate}
    logic [ 3:0]  r_att [4];                    // Attenuations
    logic [ 3:0]  r_pre;                        // Prescaler
    logic [ 9:0]  r_cnt [3];                    // Steps to the next toggle, less 1
    logic [ 5:0]  r_ncnt;
    logic [ 2:0]  r_tone;                       // Tone outputs
    logic         r_nclk;                       // Noise clock at rates 0-2
    logic         r_nclk_q;                     // The selected noise clock, a step ago
    logic [15:0]  r_lfsr;
    logic [13:0]  r_level;

    // Combinational signals
    logic [ 2:0]  c_sel;                        // Register this write goes to
    logic         c_step;                       // The generators step
    logic         c_nclk;                       // Selected noise clock
    logic [13:0]  c_level;

    //-----------------------------------------------------------------------------------
    // Functions
    //-----------------------------------------------------------------------------------
    // 2,800 x 10^(-att / 10), rounded down; 15 is off.
    function automatic logic [11:0] volume(input logic [3:0] att);
        case (att)
            4'd0:  volume = 12'd2800;  4'd1:  volume = 12'd2224;
            4'd2:  volume = 12'd1766;  4'd3:  volume = 12'd1403;
            4'd4:  volume = 12'd1114;  4'd5:  volume = 12'd885;
            4'd6:  volume = 12'd703;   4'd7:  volume = 12'd558;
            4'd8:  volume = 12'd443;   4'd9:  volume = 12'd352;
            4'd10: volume = 12'd280;   4'd11: volume = 12'd222;
            4'd12: volume = 12'd176;   4'd13: volume = 12'd140;
            4'd14: volume = 12'd111;   default: volume = 12'd0;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_sel   = i_dat[7] ? i_dat[6:4] : r_sel;
    assign c_step  = i_ce && (r_pre == 4'd15);
    assign c_nclk  = (r_noise[1:0] == 2'd3) ? r_tone[2] : r_nclk;
    assign o_level = r_level;

    always_comb begin : LEVEL
        c_level = r_lfsr[0] ? 14'(volume(r_att[3])) : 14'd0;
        for (int c = 0; c < 3; c++)
            if (r_tone[c]) c_level = c_level + 14'(volume(r_att[c]));
    end : LEVEL

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_sel   <= SEL_RESET;
            r_noise <= 3'd0;
            for (int c = 0; c < 3; c++) r_per[c] <= 10'd0;
            for (int c = 0; c < 4; c++) r_att[c] <= 4'd15;
        end
        else if (i_wr) begin
            r_sel <= c_sel;
            if (c_sel[0])
                r_att[c_sel[2:1]] <= i_dat[3:0];
            else if (c_sel == SEL_NOISE)
                r_noise <= i_dat[2:0];
            else if (i_dat[7])
                r_per[c_sel[2:1]][3:0] <= i_dat[3:0];
            else
                r_per[c_sel[2:1]][9:4] <= i_dat[5:0];
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : GENERATORS
        if (!i_rst_n) begin
            r_pre    <= 4'd0;
            for (int c = 0; c < 3; c++) r_cnt[c] <= 10'd0;
            r_ncnt   <= 6'd0;
            r_tone   <= 3'd0;
            r_nclk   <= 1'b0;
            r_nclk_q <= 1'b0;
            r_lfsr   <= LFSR_INIT;
            r_level  <= 14'd0;
        end
        else begin
            r_level <= c_level;
            if (i_ce) r_pre <= r_pre + 4'd1;
            if (c_step) begin
                for (int c = 0; c < 3; c++) begin
                    if (r_cnt[c] == 10'd0) begin
                        r_tone[c] <= !r_tone[c];
                        r_cnt[c]  <= (r_per[c] == 10'd0) ? 10'd0 : r_per[c] - 10'd1;
                    end
                    else
                        r_cnt[c] <= r_cnt[c] - 10'd1;
                end
                if (r_ncnt == 6'd0) begin
                    r_nclk <= !r_nclk;
                    case (r_noise[1:0])
                        2'd0:    r_ncnt <= 6'd15;
                        2'd1:    r_ncnt <= 6'd31;
                        default: r_ncnt <= 6'd63;
                    endcase
                end
                else
                    r_ncnt <= r_ncnt - 6'd1;
                r_nclk_q <= c_nclk;
                if (c_nclk && !r_nclk_q)
                    r_lfsr <= {r_lfsr[0] ^ (r_noise[2] & r_lfsr[3]), r_lfsr[15:1]};
            end
            if (i_wr && (c_sel == SEL_NOISE))
                r_lfsr <= LFSR_INIT;
        end
    end : GENERATORS

endmodule : md_psg
`default_nettype wire
