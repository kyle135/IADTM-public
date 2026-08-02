//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc_6280_psg.sv
//  Module:      huc_6280_psg
//  Description: HuC6280 six-channel wavetable/DDA register engine.
//---------------------------------------------------------------------------------------
`default_nettype none
module huc_6280_psg (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_cs,
    input  wire        i_write,
    input  wire [3:0]  i_addr,
    input  wire [7:0]  i_wdata,
    output logic [7:0] o_rdata,
    output logic [9:0] o_audio
);
    logic [2:0]  r_channel;
    logic [7:0]  r_main_balance;
    logic [11:0] r_frequency [0:5];
    logic [7:0]  r_control [0:5];
    logic [7:0]  r_balance [0:5];
    logic [4:0]  r_waveform [0:5][0:31];
    logic [4:0]  r_wave_write_addr [0:5];
    logic [4:0]  r_wave_read_addr [0:5];
    logic [4:0]  r_dda [0:5];
    logic [11:0] r_counter [0:5];
    logic [7:0]  r_noise [0:1];
    logic [7:0]  r_lfo_frequency;
    logic [7:0]  r_lfo_control;
    integer channel_index;
    integer mix_index;
    integer wave_index;

    always_comb begin
        o_rdata = i_cs ? 8'hFF : 8'h00;
        o_audio = 10'd0;
        for (mix_index = 0; mix_index < 6; mix_index = mix_index + 1) begin
            if (r_control[mix_index][7]) begin
                if (r_control[mix_index][6])
                    o_audio = o_audio + {5'd0, r_dda[mix_index]};
                else
                    o_audio = o_audio + {5'd0,
                        r_waveform[mix_index][r_wave_read_addr[mix_index]]};
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rstn) begin
            r_channel <= 3'd0;
            r_main_balance <= 8'd0;
            r_lfo_frequency <= 8'd0;
            r_lfo_control <= 8'd0;
            for (channel_index = 0; channel_index < 6; channel_index = channel_index + 1) begin
                r_frequency[channel_index] <= 12'd0;
                r_control[channel_index] <= 8'd0;
                r_balance[channel_index] <= 8'd0;
                r_wave_write_addr[channel_index] <= 5'd0;
                r_wave_read_addr[channel_index] <= 5'd0;
                r_dda[channel_index] <= 5'd0;
                r_counter[channel_index] <= 12'd0;
                for (wave_index = 0; wave_index < 32; wave_index = wave_index + 1)
                    r_waveform[channel_index][wave_index] <= 5'd0;
            end
            for (channel_index = 0; channel_index < 2; channel_index = channel_index + 1)
                r_noise[channel_index] <= 8'd0;
        end
        else begin
            for (channel_index = 0; channel_index < 6; channel_index = channel_index + 1) begin
                if (r_control[channel_index][7] && !r_control[channel_index][6]) begin
                    if (r_counter[channel_index] == 12'd0) begin
                        r_counter[channel_index] <= r_frequency[channel_index];
                        r_wave_read_addr[channel_index] <=
                            r_wave_read_addr[channel_index] + 5'd1;
                    end
                    else begin
                        r_counter[channel_index] <= r_counter[channel_index] - 12'd1;
                    end
                end
            end

            if (i_cs && i_write) begin
                case (i_addr)
                    4'h0: begin
                        if (i_wdata[2:0] < 3'd6)
                            r_channel <= i_wdata[2:0];
                    end
                    4'h1: r_main_balance <= i_wdata;
                    4'h2: r_frequency[r_channel][7:0] <= i_wdata;
                    4'h3: r_frequency[r_channel][11:8] <= i_wdata[3:0];
                    4'h4: begin
                        r_control[r_channel] <= i_wdata;
                        if (!i_wdata[7]) begin
                            r_wave_write_addr[r_channel] <= 5'd0;
                            r_wave_read_addr[r_channel] <= 5'd0;
                        end
                    end
                    4'h5: r_balance[r_channel] <= i_wdata;
                    4'h6: begin
                        if (r_control[r_channel][6])
                            r_dda[r_channel] <= i_wdata[4:0];
                        else begin
                            r_waveform[r_channel][r_wave_write_addr[r_channel]] <= i_wdata[4:0];
                            r_wave_write_addr[r_channel] <= r_wave_write_addr[r_channel] + 5'd1;
                        end
                    end
                    4'h7: begin
                        if (r_channel == 3'd4)
                            r_noise[0] <= i_wdata;
                        else if (r_channel == 3'd5)
                            r_noise[1] <= i_wdata;
                    end
                    4'h8: r_lfo_frequency <= i_wdata;
                    4'h9: r_lfo_control <= i_wdata;
                    default: begin end
                endcase
            end
        end
    end
endmodule : huc_6280_psg
`default_nettype wire
