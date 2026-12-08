//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc_6280_psg.sv
//  Module:      huc_6280_psg
//  Description: HuC6280 six-channel wavetable/DDA register engine.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module huc_6280_psg (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_cs,
    input  wire        i_write,
    input  wire [3:0]  i_addr,
    input  wire [7:0]  i_wdata,
    output logic [7:0] o_rdata,
    output logic [9:0] o_audio,
    output logic signed [15:0] o_audio_left,
    output logic signed [15:0] o_audio_right
);
    logic [2:0]  r_channel;
    logic [7:0]  r_main_balance;
    logic [11:0] r_frequency [0:5];
    logic [7:0]  r_control [0:5];
    logic [7:0]  r_balance [0:5];
    logic [4:0]  r_waveform [0:5][0:31];
    logic [4:0]  r_wave_addr [0:5];
    logic [4:0]  r_dda [0:5];
    logic [19:0] r_counter [0:5];
    logic [7:0]  r_noise_control [0:1];
    logic [19:0] r_noise_counter [0:1];
    logic [17:0] r_noise_lfsr [0:1];
    logic [7:0]  r_lfo_frequency;
    logic        r_lfo_reset;
    logic [1:0]  r_lfo_depth;
    logic [2:0]  r_psg_phase;
    logic [19:0] w_period [0:5];
    logic [4:0]  w_channel_sample [0:5];
    integer channel_index;
    integer mix_index;
    integer noise_index;
    integer period_index;
    integer wave_index;
    integer lfo_sample;
    integer lfo_delta;
    integer effective_frequency;
    logic [4:0] sample_code;
    integer sample_value;
    integer left_accum;
    integer right_accum;

    function automatic integer level_scale(input logic [3:0] level);
        case (level)
            4'd0: level_scale = 0;
            4'd1: level_scale = 3;
            4'd2: level_scale = 5;
            4'd3: level_scale = 7;
            4'd4: level_scale = 9;
            4'd5: level_scale = 11;
            4'd6: level_scale = 13;
            4'd7: level_scale = 15;
            4'd8: level_scale = 16;
            4'd9: level_scale = 19;
            4'd10: level_scale = 21;
            4'd11: level_scale = 23;
            4'd12: level_scale = 25;
            4'd13: level_scale = 27;
            4'd14: level_scale = 29;
            default: level_scale = 31;
        endcase
    endfunction

    function automatic [4:0] attenuation(
        input logic [3:0] main_level,
        input logic [4:0] amplitude,
        input logic [3:0] channel_level
    );
        integer amount;
        begin
            amount = (31 - level_scale(main_level)) +
                     (31 - integer'(amplitude)) +
                     (31 - level_scale(channel_level));
            attenuation = (amount > 31) ? 5'd31 : amount[4:0];
        end
    endfunction

    function automatic [15:0] gain_lut(input logic [4:0] amount);
        case (amount)
            5'd0: gain_lut = 16'd32767;
            5'd1: gain_lut = 16'd27570;
            5'd2: gain_lut = 16'd23197;
            5'd3: gain_lut = 16'd19518;
            5'd4: gain_lut = 16'd16422;
            5'd5: gain_lut = 16'd13818;
            5'd6: gain_lut = 16'd11626;
            5'd7: gain_lut = 16'd9782;
            5'd8: gain_lut = 16'd8231;
            5'd9: gain_lut = 16'd6925;
            5'd10: gain_lut = 16'd5827;
            5'd11: gain_lut = 16'd4903;
            5'd12: gain_lut = 16'd4125;
            5'd13: gain_lut = 16'd3471;
            5'd14: gain_lut = 16'd2920;
            5'd15: gain_lut = 16'd2457;
            5'd16: gain_lut = 16'd2067;
            5'd17: gain_lut = 16'd1740;
            5'd18: gain_lut = 16'd1464;
            5'd19: gain_lut = 16'd1232;
            5'd20: gain_lut = 16'd1036;
            5'd21: gain_lut = 16'd872;
            5'd22: gain_lut = 16'd734;
            5'd23: gain_lut = 16'd617;
            5'd24: gain_lut = 16'd519;
            5'd25: gain_lut = 16'd437;
            5'd26: gain_lut = 16'd368;
            5'd27: gain_lut = 16'd309;
            5'd28: gain_lut = 16'd260;
            5'd29: gain_lut = 16'd219;
            default: gain_lut = 16'd0;
        endcase
    endfunction

    always_comb begin
        // The LFO temporaries are only read where they are assigned below; the
        // defaults keep them from inferring latches.
        lfo_sample          = 0;
        lfo_delta           = 0;
        effective_frequency = 0;
        for (period_index = 0; period_index < 6; period_index = period_index + 1)
            w_period[period_index] = (r_frequency[period_index] == 12'd0) ?
                                     20'd4096 : {8'd0, r_frequency[period_index]};

        if ((r_lfo_depth != 2'b00) && !r_lfo_reset) begin
            lfo_sample = integer'(r_waveform[1][r_wave_addr[1]]) - 16;
            case (r_lfo_depth)
                2'b01: lfo_delta = lfo_sample;
                2'b10: lfo_delta = lfo_sample <<< 2;
                default: lfo_delta = lfo_sample <<< 4;
            endcase
            effective_frequency =
                (integer'(r_frequency[0]) + lfo_delta) & 32'h00000FFF;
            w_period[0] = (effective_frequency == 0) ?
                          20'd4096 : effective_frequency[19:0];
            w_period[1] = w_period[1] *
                          ((r_lfo_frequency == 8'd0) ?
                           20'd1 : {12'd0, r_lfo_frequency});
        end
    end

    always_comb begin
        o_rdata = i_cs ? 8'hFF : 8'h00;
        o_audio = 10'd0;
        sample_code = 5'd0;
        sample_value = 0;
        left_accum = 0;
        right_accum = 0;
        for (mix_index = 0; mix_index < 6; mix_index = mix_index + 1) begin
            w_channel_sample[mix_index] = r_control[mix_index][6] ?
                                          r_dda[mix_index] :
                                          r_waveform[mix_index][r_wave_addr[mix_index]];
        end
        if (r_noise_control[0][7])
            w_channel_sample[4] = r_noise_lfsr[0][0] ? 5'd31 : 5'd0;
        if (r_noise_control[1][7])
            w_channel_sample[5] = r_noise_lfsr[1][0] ? 5'd31 : 5'd0;

        for (mix_index = 0; mix_index < 6; mix_index = mix_index + 1) begin
            if (r_control[mix_index][7]) begin
                sample_code = w_channel_sample[mix_index];
                o_audio = o_audio + {5'd0, sample_code};
                sample_value = integer'(sample_code) - 16;
                left_accum = left_accum +
                    sample_value * gain_lut(attenuation(
                        r_main_balance[7:4], r_control[mix_index][4:0],
                        r_balance[mix_index][7:4]));
                right_accum = right_accum +
                    sample_value * gain_lut(attenuation(
                        r_main_balance[3:0], r_control[mix_index][4:0],
                        r_balance[mix_index][3:0]));
            end
        end
        // Six channels of (code - 16) x gain stay within +/-3,145,632 (23 bits signed):
        // bits 22:7 use the whole 16-bit range (+/-24,575 at full volume).
        o_audio_left = left_accum[22:7];
        o_audio_right = right_accum[22:7];
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_channel <= 3'd0;
            r_main_balance <= 8'd0;
            r_lfo_frequency <= 8'd0;
            r_lfo_reset <= 1'b0;
            r_lfo_depth <= 2'b00;
            r_psg_phase <= 3'd0;
            for (channel_index = 0; channel_index < 6; channel_index = channel_index + 1) begin
                r_frequency[channel_index] <= 12'd0;
                r_control[channel_index] <= 8'd0;
                r_balance[channel_index] <= 8'd0;
                r_wave_addr[channel_index] <= 5'd0;
                r_dda[channel_index] <= 5'd0;
                r_counter[channel_index] <= 20'd0;
                for (wave_index = 0; wave_index < 32; wave_index = wave_index + 1)
                    r_waveform[channel_index][wave_index] <= 5'd0;
            end
            for (channel_index = 0; channel_index < 2; channel_index = channel_index + 1) begin
                r_noise_control[channel_index] <= 8'd0;
                r_noise_counter[channel_index] <= 20'd0;
                r_noise_lfsr[channel_index] <= 18'd1;
            end
        end
        else begin
            if (r_psg_phase == 3'd5) begin
                r_psg_phase <= 3'd0;
                for (channel_index = 0; channel_index < 6; channel_index = channel_index + 1) begin
                    if (r_control[channel_index][7] && !r_control[channel_index][6]) begin
                        if (r_counter[channel_index] <= 20'd1) begin
                            r_counter[channel_index] <= w_period[channel_index];
                            if (!((channel_index == 1) && r_lfo_reset))
                                r_wave_addr[channel_index] <=
                                    r_wave_addr[channel_index] + 5'd1;
                        end
                        else begin
                            r_counter[channel_index] <= r_counter[channel_index] - 1'b1;
                        end
                    end

                end

                for (noise_index = 0; noise_index < 2; noise_index = noise_index + 1) begin
                    if (r_control[noise_index + 4][7] &&
                        !r_control[noise_index + 4][6] &&
                        r_noise_control[noise_index][7] &&
                        (((~r_noise_control[noise_index][4:0]) & 5'h1F) != 5'd0)) begin
                        if (r_noise_counter[noise_index] <= 20'd1) begin
                            r_noise_counter[noise_index] <=
                                {9'd0, ((~r_noise_control[noise_index][4:0]) & 5'h1F), 6'd0};
                            r_noise_lfsr[noise_index] <= {
                                r_noise_lfsr[noise_index][0] ^
                                r_noise_lfsr[noise_index][1] ^
                                r_noise_lfsr[noise_index][11] ^
                                r_noise_lfsr[noise_index][12] ^
                                r_noise_lfsr[noise_index][17],
                                r_noise_lfsr[noise_index][17:1]};
                        end
                        else begin
                            r_noise_counter[noise_index] <=
                                r_noise_counter[noise_index] - 1'b1;
                        end
                    end
                end
            end
            else begin
                r_psg_phase <= r_psg_phase + 1'b1;
            end

            if (i_cs && i_write) begin
                case (i_addr)
                    4'h0: begin
                        if (i_wdata[2:0] < 3'd6)
                            r_channel <= i_wdata[2:0];
                    end
                    4'h1: r_main_balance <= i_wdata;
                    4'h2: begin
                        r_frequency[r_channel][7:0] <= i_wdata;
                        r_counter[r_channel] <= 20'd0;
                    end
                    4'h3: begin
                        r_frequency[r_channel][11:8] <= i_wdata[3:0];
                        r_counter[r_channel] <= 20'd0;
                    end
                    4'h4: begin
                        r_control[r_channel] <= i_wdata;
                        r_counter[r_channel] <= 20'd0;
                        if (i_wdata[6])
                            r_wave_addr[r_channel] <= 5'd0;
                    end
                    4'h5: r_balance[r_channel] <= i_wdata;
                    4'h6: begin
                        if (r_control[r_channel][7:6] == 2'b11)
                            r_dda[r_channel] <= i_wdata[4:0];
                        else if (r_control[r_channel][7:6] == 2'b00) begin
                            r_waveform[r_channel][r_wave_addr[r_channel]] <= i_wdata[4:0];
                            r_wave_addr[r_channel] <= r_wave_addr[r_channel] + 5'd1;
                        end
                    end
                    4'h7: begin
                        if (r_channel == 3'd4)
                            r_noise_control[0] <= i_wdata;
                        else if (r_channel == 3'd5)
                            r_noise_control[1] <= i_wdata;
                    end
                    4'h8: r_lfo_frequency <= i_wdata;
                    4'h9: begin
                        r_lfo_reset <= i_wdata[7];
                        r_lfo_depth <= i_wdata[1:0];
                        if (i_wdata[7])
                            r_wave_addr[1] <= 5'd0;
                    end
                    default: begin end
                endcase
            end
        end
    end
endmodule : huc_6280_psg
`default_nettype wire
