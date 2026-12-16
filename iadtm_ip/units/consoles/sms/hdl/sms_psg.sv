//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_psg.sv
//  Module:      sms_psg
//  Description: PROGRAMMABLE SOUND GENERATOR (PSG)
//               ----------------------------------
//
// The PSG contains four sound channels, consisting of three tone generators and a noise 
// generator. Each of the four channels has an independent volume control (attenuator).  
// The PSG is controlled through output port $7F.
//
// Implements the SN76489 latch/data write protocol:
//     LATCH byte (bit7=1):  bits[6:5]=ch, bit4=type, bits[3:0]=data
//     DATA  byte (bit7=0):  bits[5:0]=upper freq bits for latched channel
//
// Three tone channels (square wave) and one noise channel (LFSR).
// Each channel has a 4-bit attenuation register (0=max, 15=mute, ~2dB/step).
//
// Output: volume-weighted 6-bit sum of all channels driven through a
// free-running 6-bit PWM counter → 1-bit audio output for the buzzer pin.
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_psg
(//--------------------------------------------//----------------------------------------
    // Clocks and resets                       // Descriptions
    //-----------------------------------------//----------------------------------------
    input  wire        i_clk,                  // CPU clock (~3.58 MHz)
    input  wire        i_rst_n,                 // Active-low asynchronous reset
    //-----------------------------------------//----------------------------------------
    // CPU write interface                     // Descriptions
    //-----------------------------------------//----------------------------------------
    input  wire        i_wr,                   // Write strobe (one-cycle pulse)
    input  wire [7:0]  i_data,                 // Write data byte
    //-----------------------------------------//----------------------------------------
    // Audio output                            // Descriptions
    //-----------------------------------------//----------------------------------------
    output wire        o_audio,                // PWM audio output (to buzzer)
    output wire [5:0]  o_level                 // The mix the PWM encodes, 0-60 (for a board DAC or codec)
);

    //-----------------------------------------------------------------------------------
    // Register file
    //-----------------------------------------------------------------------------------
    // Datasheet channel numbers are 1-based: Tone #1/#2/#3 map to array indices
    // [0]/[1]/[2]; the noise channel is the separate r_noise_* registers below.
    logic [ 9:0] r_freq  [0:2];                 // Tone channel frequency divisors (10-bit)
    logic [ 3:0] r_att   [0:2];                 // Tone channel attenuation (0=max, 15=mute)
    logic [ 1:0] r_noise_rate;                  // Noise shift rate
    logic        r_noise_type;                  // 0=periodic, 1=white (tapped LFSR)
    logic [ 3:0] r_noise_att;                   // Noise attenuation
    // Write latch state                        //---------------------------------------
    logic [1:0] r_latch_ch;                     // Last latched channel
    logic       r_latch_type;                   // 0=frequency, 1=attenuation
    // Tone counters and output states          //---------------------------------------
    logic [ 9:0] r_cnt [0:2];                   // Per-tone down-counters (reload from r_freq)
    logic        r_out [0:2];                   // Per-tone square-wave level (toggles at count 0)
    // Noise LFSR                               //---------------------------------------
    logic [ 6:0] r_noise_cnt;                   // Noise prescale down-counter (reload 15/31/63)
    logic [15:0] r_noise_lfsr;                  // 16-bit noise shift register (seed 0x8000)
    logic        r_noise_out;                   // Noise output level = LFSR bit 0
    // PWM counter                              //---------------------------------------
    logic [5:0] r_pwm_cnt;                      // Free-running 6-bit PWM ramp counter

    //-----------------------------------------------------------------------------------
    // Write decode
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WRITE_DECODE
        if (!i_rst_n) begin
            for (int ii = 0; ii < 3; ii++) begin
                r_freq[ii] <= 10'd0;
                r_att[ii]  <= 4'hF;
            end
            r_noise_rate <= 2'b00;
            r_noise_type <= 1'b0;
            r_noise_att  <= 4'hF;
            r_latch_ch   <= 2'b00;
            r_latch_type <= 1'b0;
        end
        else if (i_wr) begin
            if (i_data[7]) begin
                // LATCH byte: captures channel, type, and low nibble
                r_latch_ch   <= i_data[6:5];            // Capture the latched channel from the LATCH byte
                r_latch_type <= i_data[4];              // Capture the latched type from the LATCH byte
                if (i_data[6:5] == 2'b11) begin         // Noise channel selected
                    if (i_data[4]) begin                // Noise attenuation selected
                        r_noise_att  <= i_data[3:0];    // Capture the noise attenuation value from the LATCH byte
                    end else begin                      // Noise rate/type selected
                        r_noise_rate <= i_data[1:0];    // Capture the noise rate value from the LATCH byte
                        r_noise_type <= i_data[2];      // Capture the noise type from the LATCH byte
                    end
                end
                else begin                              // Tone channel selected
                    if (i_data[4]) r_att[i_data[6:5]]       <= i_data[3:0]; // Capture the attenuation value for the selected tone channel
                    else           r_freq[i_data[6:5]][3:0] <= i_data[3:0]; // Capture the lower 4 bits of the frequency for the selected tone channel
                end
            end
            else begin                                  // DATA byte for the last-latched tone channel
                // DATA byte: upper 6 bits of frequency for last-latched tone channel
                if ((r_latch_ch != 2'b11) && !r_latch_type)
                    r_freq[r_latch_ch][9:4] <= i_data[5:0];
            end
        end
    end : WRITE_DECODE

    //-----------------------------------------------------------------------------------
    // Tone channel generators
    //-----------------------------------------------------------------------------------
    // The frequency (pitch) of a tone generator is set by a 10-bit 
    // value.  This value is counted down until it reaches zero, at 
    // which time the tone output toggles and the 10-bit value is 
    // reloaded into the counter.  Thus, higher 10-bit numbers produce 
    // lower frequencies.
    //
    // As in the SN76489, the down-counter steps once every 16 clocks (w_tick) and value
    // N gives a half-period of N steps, so f = i_clk / (32 * N): N = 254 is 440 Hz at
    // 3.58 MHz. r_freq == 0 holds the output (no toggle).
    //
    // To load a new frequency value into one of the tone generators, 
    // you write a pair of bytes to I/O locations $7F according to the 
    // following format:
    //               +---+----+----+----+----+----+----+----+
    // First Byte:   | 1 | R2 | R1 | R0 | d3 | d2 | d1 | d0 |
    //               +---+----+----+----+----+----+----+----+
    // Second Byte:  | 0 | 0  | d9 | d8 | d7 | d6 | d5 | d4 |
    //               +---+----+----+----+----+----+----+----+
    // The R2:R1:R0 field selects the tone channel as follows:
    // R2 R1 R0     Tone Channel
    // -------------------------
    //  0  0  0     #1
    //  0  1  0     #2
    //  1  0  0     #3

    // 10-bit data is (msb) d9 d8 d7 d6 d5 d4 d3 d2 d1 d0 (lsb)

    // The SN76489's /16 prescaler: the tone and noise counters step on w_tick
    logic [3:0] r_pre;
    wire        w_tick = (r_pre == 4'hF);
    always_ff @(posedge i_clk, negedge i_rst_n) begin : PRESCALER
        if (!i_rst_n) r_pre <= 4'h0;
        else          r_pre <= r_pre + 4'h1;
    end : PRESCALER

    integer tone_idx;
    // The reset test is the outer if, around the loop, so synthesis sees the usual
    // asynchronous-reset flip-flop pattern
    always_ff @(posedge i_clk, negedge i_rst_n) begin : TONE_GEN
        if (!i_rst_n) begin
            for (tone_idx = 0; tone_idx < 3; tone_idx = tone_idx + 1) begin
                r_cnt[tone_idx] <= 10'd0;
                r_out[tone_idx] <= 1'b0;
            end
        end
        else if (w_tick) begin
            for (tone_idx = 0; tone_idx < 3; tone_idx = tone_idx + 1) begin
                if (r_cnt[tone_idx] == 10'd0) begin         // Counter has reached zero, reload and toggle output if frequency is non-zero
                    r_cnt[tone_idx] <= r_freq[tone_idx] - 10'(r_freq[tone_idx] != 10'd0); // N steps a half period
                    if (r_freq[tone_idx] != 10'd0)          // Toggle the output only if the frequency is non-zero
                        r_out[tone_idx] <= ~r_out[tone_idx];// Toggle the output to generate the square wave for the tone channel
                end
                else begin
                    r_cnt[tone_idx] <= r_cnt[tone_idx] - 10'd1;// Decrement the counter for the tone channel
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Noise channel generator (16-bit LFSR)
    //-----------------------------------------------------------------------------------
    // The noise generator uses three control bits to select the "character" of the noise
    // sound.  A bit called "FB" (Feedback) produces periodic noise or "white" noise:
    //
    // FB    Noise Type
    //  0    Periodic (like low-frequency tone)
    //  1    White (hiss)
    // To load these noise generator control bits, write the following 
    // byte to I/O port $7F:
    //              +---+---+---+---+---+----+-----+-----+
    // Out ($7F):   | 1 | 1 | 1 | 0 | 0 | FB | NF1 | NF0 |
    //              +---+---+---+---+---+----+-----+-----+
    always_ff @(posedge i_clk, negedge i_rst_n) begin : NOISE_GEN
        if (!i_rst_n) begin
            r_noise_cnt  <= 7'd0;
            r_noise_lfsr <= 16'h8000;
            r_noise_out  <= 1'b0;
        end
        else if (w_tick) begin
            if (r_noise_cnt == 7'd0) begin
                // The frequency of the noise is selected by two bits NF1:NF0 
                // according to the following table:
                case (r_noise_rate)
                    // Note:  "Clock" is fixed in frequency.  It is a crystal controlled
                    // oscillator signal connected to the PSG.      
                    //
                    // NF1 NF0   Noise Generator Clock Source
                    //  0   0    Clock/2  [Higher pitch, "less coarse"]
                    //  0   1    Clock/4
                    //  1   0    Clock/8  [Lower pitch, "more coarse"]
                    //  1   1    Tone Generator #3
                    // As in the SN76489, the noise counter (N = 16, 32 or 64 steps of
                    // w_tick) toggles a flip-flop and the LFSR shifts on its rising edge,
                    // so it shifts every 2N steps: i_clk / 512, / 1024, / 2048.
                    2'b00:   r_noise_cnt <= 7'd31;    // rate 0: N = 16
                    2'b01:   r_noise_cnt <= 7'd63;    // rate 1: N = 32
                    2'b10:   r_noise_cnt <= 7'd127;   // rate 2: N = 64
                    // When NF1:NF0 is 11, Tone Generator #3 supplies the noise clock 
                    // source.  This allows the noise to be "swept" in frequency. This
                    // effect might be used for a jet engine runup, for example.                    
                    default: r_noise_cnt <= 7'd63;    // rate 3 (NF=11): chip clocks noise from Tone Gen #3; approximated here as rate 1
                endcase
                // 16-bit LFSR: shifts right (feedback -> bit 15), output = bit 0.
                // White noise feeds back bit0 ^ bit3 (the SMS taps); periodic
                // noise just rotates (period 16). Seeded to 0x8000 at reset.
                r_noise_out <= r_noise_lfsr[0];
                if (r_noise_type)
                    r_noise_lfsr <= {r_noise_lfsr[0] ^ r_noise_lfsr[3],
                                     r_noise_lfsr[15:1]};  // tapped (white)
                else
                    r_noise_lfsr <= {r_noise_lfsr[0],
                                     r_noise_lfsr[15:1]};  // rotate (periodic)
            end
            else begin
                r_noise_cnt <= r_noise_cnt - 7'd1;
            end
        end
    end : NOISE_GEN

    //-----------------------------------------------------------------------------------
    // PWM output: volume-weighted mix
    //-----------------------------------------------------------------------------------
    // ATTENUATORS
    // The attenuators are set for the four channels by writing the 
    // following bytes to I/O location $7F:
    //
    //                    +---+---+---+---+----+----+----+----+
    // Tone Generator #1: | 1 | 0 | 0 | 1 | A3 | A2 | A1 | A0 |
    //                    +---+---+---+---+----+----+----+----+
    // Tone Generator #2: | 1 | 0 | 1 | 1 | A3 | A2 | A1 | A0 |
    //                    +---+---+---+---+----+----+----+----+
    // Tone Generator #3: | 1 | 1 | 0 | 1 | A3 | A2 | A1 | A0 |
    //                    +---+---+---+---+----+----+----+----+
    // Noise Generator:   | 1 | 1 | 1 | 1 | A3 | A2 | A1 | A0 |
    //                    +---+---+---+---+----+----+----+----+
    //
    // EXAMPLE
    // When the Mk3 is powered on, the following code is executed:
    //        LD    HL,CLRTB    ; clear table
    //        LD    C,PSG_PRT   ; psg port is $7F
    //        LD    B,4         ; load four bytes
    //        OTIR              ; write them
    //        (etc.)
    //
    // CLRTB  defb $9F,$BF,$DF,$FF
    // This code turns the four sound channels off.  It's a good idea to 
    // also execute this code when the PAUSE button is pressed, so that 
    // the sound does not stay on continuously for the pause interval.    
    // Four attenuators adjust the volume of the three tone generators 
    // and the noise channel.  Four bits A3:A2:A1:A0 control the 
    // attenuation as follows:
    //
    // A3 A2 A1 A0  Attenuation
    // ------------------------
    // 0  0  0  0    0 db  (maximum volume)
    // 0  0  0  1    2 db  NOTE: a higher attenuation results in a quieter sound.
    // 0  0  1  0    4 db        
    // 0  0  1  1    6 db 
    // 0  1  0  0    8 db
    // 0  1  0  1   10 db
    // 0  1  1  0   12 db
    // 0  1  1  1   14 db
    // 1  0  0  0   16 db
    // 1  0  0  1   18 db
    // 1  0  1  0   20 db
    // 1  0  1  1   22 db
    // 1  1  0  0   24 db
    // 1  1  0  1   26 db
    // 1  1  1  0   28 db
    // 1  1  1  1   -Off-    
    // Each channel contributes (15 - att) when its output is high (0 when muted)
    // NOTE: the real chip attenuates logarithmically (the 2 dB/step table above);
    // this shell approximates volume as a LINEAR level, (15 - att) per channel.
    wire [3:0] w_v0 = r_out[0]     ? (4'hF - r_att[0])   : 4'h0; // Volume for tone channel 0
    wire [3:0] w_v1 = r_out[1]     ? (4'hF - r_att[1])   : 4'h0; // Volume for tone channel 1
    wire [3:0] w_v2 = r_out[2]     ? (4'hF - r_att[2])   : 4'h0; // Volume for tone channel 2
    wire [3:0] w_vn = r_noise_out  ? (4'hF - r_noise_att): 4'h0; // Volume for the noise channel

    // 6-bit sum: max = 4 × 15 = 60
    wire [5:0] w_mix = {2'b0, w_v0} + {2'b0, w_v1} + {2'b0, w_v2} + {2'b0, w_vn};

    always_ff @(posedge i_clk, negedge i_rst_n) begin : PWM_CTR
        if (!i_rst_n) r_pwm_cnt <= 6'd0;
        else         r_pwm_cnt <= r_pwm_cnt + 6'd1;
    end : PWM_CTR

    // 1-bit PWM DAC: o_audio is high while the ramp counter is below the mix,
    // so duty cycle = w_mix/64; an external RC low-pass reconstructs the level.
    assign o_audio = (r_pwm_cnt < w_mix);
    assign o_level = w_mix;

endmodule : sms_psg
`default_nettype wire
