//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_psg.sv
//  Module:      sms_psg
//  Description:
//      SN76489-compatible PSG for SMS (P3 bring-up).
//
//      Implements the full write-protocol:
//        LATCH byte (bit7=1):  bits[6:5]=ch, bit4=type, bits[3:0]=data
//        DATA  byte (bit7=0):  bits[5:0]=upper freq bits for latched channel
//
//      Three tone channels (square wave) and one noise channel (LFSR).
//      Each channel has a 4-bit attenuation register (0=max, 15=mute, ~2dB/step).
//
//      Output: volume-weighted 6-bit sum of all channels driven through a
//      free-running 6-bit PWM counter → 1-bit audio output for the buzzer pin.
//
//  Date:        2026-07-02
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_psg
(//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                  // CPU clock (~3.58 MHz)
    input  wire        i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // CPU write interface                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_wr,                   // Write strobe (one-cycle pulse)
    input  wire [7:0]  i_data,                 // Write data byte
    //------------------------------------------//---------------------------------------
    // Audio output                             // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_audio                 // PWM audio output (to buzzer)
);

    //-----------------------------------------------------------------------------------
    // Register file
    //-----------------------------------------------------------------------------------
    logic [9:0] r_freq  [0:2];   // Tone channel frequency divisors (10-bit)
    logic [3:0] r_att   [0:2];   // Tone channel attenuation (0=max, 15=mute)
    logic [1:0] r_noise_rate;    // Noise shift rate
    logic       r_noise_type;    // 0=periodic, 1=white (tapped LFSR)
    logic [3:0] r_noise_att;                    // Noise attenuation
    // Write latch state                        //---------------------------------------
    logic [1:0] r_latch_ch;                     // Last latched channel
    logic       r_latch_type;                   // 0=frequency, 1=attenuation
    // Tone counters and output states          //---------------------------------------
    logic [9:0] r_cnt [0:2];                    // 
    logic       r_out [0:2];                    // 
    // Noise LFSR                               //---------------------------------------
    logic [6:0]  r_noise_cnt;                   // 
    logic [15:0] r_noise_lfsr;
    logic        r_noise_out;

    // PWM counter
    logic [5:0] r_pwm_cnt;

    //-----------------------------------------------------------------------------------
    // Write decode
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : WRITE_DECODE
        if (!i_rstn) begin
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
                r_latch_ch   <= i_data[6:5];
                r_latch_type <= i_data[4];
                if (i_data[6:5] == 2'b11) begin
                    // Noise channel
                    if (i_data[4]) r_noise_att  <= i_data[3:0];
                    else begin
                        r_noise_rate <= i_data[1:0];
                        r_noise_type <= i_data[2];
                    end
                end
                else begin
                    // Tone channel
                    if (i_data[4]) r_att[i_data[6:5]]      <= i_data[3:0];
                    else           r_freq[i_data[6:5]][3:0] <= i_data[3:0];
                end
            end
            else begin
                // DATA byte: upper 6 bits of frequency for last-latched tone channel
                if ((r_latch_ch != 2'b11) && !r_latch_type)
                    r_freq[r_latch_ch][9:4] <= i_data[5:0];
            end
        end
    end : WRITE_DECODE

    //-----------------------------------------------------------------------------------
    // Tone channel generators
    //-----------------------------------------------------------------------------------
    genvar g;
    generate
        for (g = 0; g < 3; g++) begin : TONE_GEN
            always_ff @(posedge i_clk, negedge i_rstn) begin
                if (!i_rstn) begin
                    r_cnt[g] <= 10'd0;
                    r_out[g] <= 1'b0;
                end
                else begin
                    if (r_cnt[g] == 10'd0) begin
                        r_cnt[g] <= r_freq[g];
                        if (r_freq[g] != 10'd0)
                            r_out[g] <= ~r_out[g];
                    end
                    else begin
                        r_cnt[g] <= r_cnt[g] - 10'd1;
                    end
                end
            end
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Noise channel generator (16-bit LFSR)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : NOISE_GEN
        if (!i_rstn) begin
            r_noise_cnt  <= 7'd0;
            r_noise_lfsr <= 16'h8000;
            r_noise_out  <= 1'b0;
        end
        else begin
            if (r_noise_cnt == 7'd0) begin
                case (r_noise_rate)
                    2'b00:   r_noise_cnt <= 7'd15;    // rate 0: ÷16
                    2'b01:   r_noise_cnt <= 7'd31;    // rate 1: ÷32
                    2'b10:   r_noise_cnt <= 7'd63;    // rate 2: ÷64
                    default: r_noise_cnt <= 7'd31;    // rate 3: use tone2 (approx)
                endcase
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
    // Each channel contributes (15 - att) when its output is high (0 when muted)
    wire [3:0] w_v0 = r_out[0]     ? (4'hF - r_att[0])   : 4'h0;
    wire [3:0] w_v1 = r_out[1]     ? (4'hF - r_att[1])   : 4'h0;
    wire [3:0] w_v2 = r_out[2]     ? (4'hF - r_att[2])   : 4'h0;
    wire [3:0] w_vn = r_noise_out  ? (4'hF - r_noise_att): 4'h0;

    // 6-bit sum: max = 4 × 15 = 60
    wire [5:0] w_mix = {2'b0, w_v0} + {2'b0, w_v1} + {2'b0, w_v2} + {2'b0, w_vn};

    always_ff @(posedge i_clk, negedge i_rstn) begin : PWM_CTR
        if (!i_rstn) r_pwm_cnt <= 6'd0;
        else         r_pwm_cnt <= r_pwm_cnt + 6'd1;
    end : PWM_CTR

    assign o_audio = (r_pwm_cnt < w_mix);

endmodule : sms_psg
`default_nettype wire
