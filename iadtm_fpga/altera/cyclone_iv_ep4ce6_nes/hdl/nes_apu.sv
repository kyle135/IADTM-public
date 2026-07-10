//---------------------------------------------------------------------------------------
//  File:        nes_apu.sv
//  Module:      nes_apu
//  Description:
//      Compact NES APU bring-up model for CPU-visible register validation and
//      a simple audible output path on EP4CE6.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_apu (
    input  wire       i_clk,
    input  wire       i_rstn,
    input  wire       i_cpu_rd,
    input  wire       i_cpu_wr,
    input  wire [4:0] i_cpu_reg_addr,
    input  wire [7:0] i_cpu_wdata,
    output logic [7:0] o_cpu_rdata,
    output logic       o_audio_beep,
    output logic [7:0] o_audio_level
);

    localparam logic [8:0] AUDIO_DIV = 9'd256;

    logic [8:0]  r_audio_div;
    logic [7:0]  r_pulse0_ctrl;
    logic [7:0]  r_pulse0_sweep;
    logic [7:0]  r_pulse0_timer_lo;
    logic [7:0]  r_pulse0_timer_hi;
    logic [10:0] r_pulse0_period;
    logic [10:0] r_pulse0_counter;
    logic        r_pulse0_phase;
    logic [4:0]  r_pulse0_length;

    logic [7:0]  r_pulse1_ctrl;
    logic [7:0]  r_pulse1_sweep;
    logic [7:0]  r_pulse1_timer_lo;
    logic [7:0]  r_pulse1_timer_hi;
    logic [10:0] r_pulse1_period;
    logic [10:0] r_pulse1_counter;
    logic        r_pulse1_phase;
    logic [4:0]  r_pulse1_length;

    logic [7:0]  r_triangle_ctrl;
    logic [7:0]  r_triangle_timer_lo;
    logic [7:0]  r_triangle_timer_hi;
    logic [10:0] r_triangle_period;
    logic [10:0] r_triangle_counter;
    logic [3:0]  r_triangle_step;
    logic        r_triangle_up;
    logic [4:0]  r_triangle_length;

    logic [7:0]  r_noise_ctrl;
    logic [7:0]  r_noise_timer_lo;
    logic [7:0]  r_noise_timer_hi;
    logic [10:0] r_noise_period;
    logic [10:0] r_noise_counter;
    logic [14:0] r_noise_lfsr;
    logic [4:0]  r_noise_length;

    logic [7:0]  r_dmc_ctrl;
    logic [7:0]  r_dmc_timer_lo;
    logic [7:0]  r_dmc_timer_hi;
    logic [10:0] r_dmc_period;
    logic [10:0] r_dmc_counter;
    logic [6:0]  r_dmc_level;
    logic [4:0]  r_dmc_length;

    logic [7:0]  r_status_enable;
    logic [7:0]  r_frame_ctrl;

    function automatic [10:0] f_period_from_bytes(input logic [7:0] i_hi, input logic [7:0] i_lo);
        begin
            f_period_from_bytes = {i_hi[2:0], i_lo} + 11'd1;
        end
    endfunction

    function automatic [4:0] f_length_from_byte(input logic [7:0] i_value);
        begin
            f_length_from_byte = (i_value[7:3] == 5'd0) ? 5'd1 : i_value[7:3];
        end
    endfunction

    always_comb begin
        unique case (i_cpu_reg_addr)
            5'h15: begin
                o_cpu_rdata = {
                    3'b000,
                    (r_dmc_length != 5'd0) && r_status_enable[4],
                    (r_noise_length != 5'd0) && r_status_enable[3],
                    (r_triangle_length != 5'd0) && r_status_enable[2],
                    (r_pulse1_length != 5'd0) && r_status_enable[1],
                    (r_pulse0_length != 5'd0) && r_status_enable[0]
                };
            end
            5'h17: o_cpu_rdata = r_frame_ctrl;
            default: o_cpu_rdata = 8'h00;
        endcase
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_audio_div         <= 9'd0;
            r_pulse0_ctrl       <= 8'h00;
            r_pulse0_sweep      <= 8'h00;
            r_pulse0_timer_lo   <= 8'h00;
            r_pulse0_timer_hi   <= 8'h00;
            r_pulse0_period     <= 11'd1;
            r_pulse0_counter    <= 11'd1;
            r_pulse0_phase      <= 1'b0;
            r_pulse0_length     <= 5'd0;
            r_pulse1_ctrl       <= 8'h00;
            r_pulse1_sweep      <= 8'h00;
            r_pulse1_timer_lo   <= 8'h00;
            r_pulse1_timer_hi   <= 8'h00;
            r_pulse1_period     <= 11'd1;
            r_pulse1_counter    <= 11'd1;
            r_pulse1_phase      <= 1'b0;
            r_pulse1_length     <= 5'd0;
            r_triangle_ctrl     <= 8'h00;
            r_triangle_timer_lo <= 8'h00;
            r_triangle_timer_hi <= 8'h00;
            r_triangle_period   <= 11'd1;
            r_triangle_counter  <= 11'd1;
            r_triangle_step     <= 4'd0;
            r_triangle_up       <= 1'b1;
            r_triangle_length   <= 5'd0;
            r_noise_ctrl        <= 8'h00;
            r_noise_timer_lo    <= 8'h00;
            r_noise_timer_hi    <= 8'h00;
            r_noise_period      <= 11'd1;
            r_noise_counter     <= 11'd1;
            r_noise_lfsr        <= 15'h4000;
            r_noise_length      <= 5'd0;
            r_dmc_ctrl          <= 8'h00;
            r_dmc_timer_lo      <= 8'h00;
            r_dmc_timer_hi      <= 8'h00;
            r_dmc_period        <= 11'd1;
            r_dmc_counter       <= 11'd1;
            r_dmc_level         <= 7'd0;
            r_dmc_length        <= 5'd0;
            r_status_enable     <= 8'h00;
            r_frame_ctrl        <= 8'h00;
            o_audio_beep        <= 1'b0;
            o_audio_level       <= 8'h00;
        end else begin
            if (i_cpu_wr) begin
                unique case (i_cpu_reg_addr)
                    5'h00: r_pulse0_ctrl     <= i_cpu_wdata;
                    5'h01: r_pulse0_sweep    <= i_cpu_wdata;
                    5'h02: begin
                        r_pulse0_timer_lo <= i_cpu_wdata;
                        r_pulse0_period   <= f_period_from_bytes(r_pulse0_timer_hi, i_cpu_wdata);
                    end
                    5'h03: begin
                        r_pulse0_timer_hi <= i_cpu_wdata;
                        r_pulse0_period   <= f_period_from_bytes(i_cpu_wdata, r_pulse0_timer_lo);
                        r_pulse0_counter  <= f_period_from_bytes(i_cpu_wdata, r_pulse0_timer_lo);
                        r_pulse0_length   <= f_length_from_byte(i_cpu_wdata);
                    end
                    5'h04: r_pulse1_ctrl     <= i_cpu_wdata;
                    5'h05: r_pulse1_sweep    <= i_cpu_wdata;
                    5'h06: begin
                        r_pulse1_timer_lo <= i_cpu_wdata;
                        r_pulse1_period   <= f_period_from_bytes(r_pulse1_timer_hi, i_cpu_wdata);
                    end
                    5'h07: begin
                        r_pulse1_timer_hi <= i_cpu_wdata;
                        r_pulse1_period   <= f_period_from_bytes(i_cpu_wdata, r_pulse1_timer_lo);
                        r_pulse1_counter  <= f_period_from_bytes(i_cpu_wdata, r_pulse1_timer_lo);
                        r_pulse1_length   <= f_length_from_byte(i_cpu_wdata);
                    end
                    5'h08: r_triangle_ctrl   <= i_cpu_wdata;
                    5'h09: begin
                        r_triangle_timer_lo <= i_cpu_wdata;
                        r_triangle_period   <= f_period_from_bytes(r_triangle_timer_hi, i_cpu_wdata);
                    end
                    5'h0A: begin
                        r_triangle_timer_hi <= i_cpu_wdata;
                        r_triangle_period   <= f_period_from_bytes(i_cpu_wdata, r_triangle_timer_lo);
                        r_triangle_counter  <= f_period_from_bytes(i_cpu_wdata, r_triangle_timer_lo);
                    end
                    5'h0B: r_triangle_length <= f_length_from_byte(i_cpu_wdata);
                    5'h0C: r_noise_ctrl      <= i_cpu_wdata;
                    5'h0D: begin
                        r_noise_timer_lo <= i_cpu_wdata;
                        r_noise_period   <= f_period_from_bytes(r_noise_timer_hi, i_cpu_wdata);
                    end
                    5'h0E: begin
                        r_noise_timer_hi <= i_cpu_wdata;
                        r_noise_period   <= f_period_from_bytes(i_cpu_wdata, r_noise_timer_lo);
                        r_noise_counter  <= f_period_from_bytes(i_cpu_wdata, r_noise_timer_lo);
                    end
                    5'h0F: r_noise_length    <= f_length_from_byte(i_cpu_wdata);
                    5'h10: r_dmc_ctrl        <= i_cpu_wdata;
                    5'h11: begin
                        r_dmc_timer_lo <= i_cpu_wdata;
                        r_dmc_period   <= f_period_from_bytes(r_dmc_timer_hi, i_cpu_wdata);
                    end
                    5'h12: begin
                        r_dmc_timer_hi <= i_cpu_wdata;
                        r_dmc_period   <= f_period_from_bytes(i_cpu_wdata, r_dmc_timer_lo);
                        r_dmc_counter  <= f_period_from_bytes(i_cpu_wdata, r_dmc_timer_lo);
                    end
                    5'h13: r_dmc_length      <= f_length_from_byte(i_cpu_wdata);
                    5'h15: begin
                        r_status_enable <= i_cpu_wdata;
                        if (!i_cpu_wdata[0]) r_pulse0_length   <= 5'd0;
                        if (!i_cpu_wdata[1]) r_pulse1_length   <= 5'd0;
                        if (!i_cpu_wdata[2]) r_triangle_length <= 5'd0;
                        if (!i_cpu_wdata[3]) r_noise_length    <= 5'd0;
                        if (!i_cpu_wdata[4]) r_dmc_length      <= 5'd0;
                    end
                    5'h17: r_frame_ctrl      <= i_cpu_wdata;
                    default: begin
                    end
                endcase
            end

            if (r_audio_div == AUDIO_DIV - 9'd1) begin
                logic [8:0] pulse0_mix;
                logic [8:0] pulse1_mix;
                logic [8:0] triangle_mix;
                logic [8:0] noise_mix;
                logic [8:0] dmc_mix;
                logic [9:0] mix_sum;
                logic feedback;

                r_audio_div <= 9'd0;

                if (r_status_enable[0] && (r_pulse0_length != 5'd0)) begin
                    if (r_pulse0_counter == 11'd0) begin
                        r_pulse0_counter <= (r_pulse0_period == 11'd0) ? 11'd1 : r_pulse0_period;
                        r_pulse0_phase <= ~r_pulse0_phase;
                    end else begin
                        r_pulse0_counter <= r_pulse0_counter - 11'd1;
                    end
                end else begin
                    r_pulse0_phase <= 1'b0;
                end

                if (r_status_enable[1] && (r_pulse1_length != 5'd0)) begin
                    if (r_pulse1_counter == 11'd0) begin
                        r_pulse1_counter <= (r_pulse1_period == 11'd0) ? 11'd1 : r_pulse1_period;
                        r_pulse1_phase <= ~r_pulse1_phase;
                    end else begin
                        r_pulse1_counter <= r_pulse1_counter - 11'd1;
                    end
                end else begin
                    r_pulse1_phase <= 1'b0;
                end

                if (r_status_enable[2] && (r_triangle_length != 5'd0)) begin
                    if (r_triangle_counter == 11'd0) begin
                        r_triangle_counter <= (r_triangle_period == 11'd0) ? 11'd1 : r_triangle_period;
                        if (r_triangle_up) begin
                            if (r_triangle_step == 4'd15) begin
                                r_triangle_up <= 1'b0;
                                r_triangle_step <= 4'd14;
                            end else begin
                                r_triangle_step <= r_triangle_step + 4'd1;
                            end
                        end else begin
                            if (r_triangle_step == 4'd0) begin
                                r_triangle_up <= 1'b1;
                                r_triangle_step <= 4'd1;
                            end else begin
                                r_triangle_step <= r_triangle_step - 4'd1;
                            end
                        end
                    end else begin
                        r_triangle_counter <= r_triangle_counter - 11'd1;
                    end
                end else begin
                    r_triangle_step <= 4'd0;
                    r_triangle_up   <= 1'b1;
                end

                if (r_status_enable[3] && (r_noise_length != 5'd0)) begin
                    if (r_noise_counter == 11'd0) begin
                        feedback = r_noise_lfsr[0] ^ r_noise_lfsr[1];
                        r_noise_counter <= (r_noise_period == 11'd0) ? 11'd1 : r_noise_period;
                        r_noise_lfsr    <= {feedback, r_noise_lfsr[14:1]};
                    end else begin
                        r_noise_counter <= r_noise_counter - 11'd1;
                    end
                end else begin
                    r_noise_lfsr <= 15'h4000;
                end

                if (r_status_enable[4] && (r_dmc_length != 5'd0)) begin
                    if (r_dmc_counter == 11'd0) begin
                        r_dmc_counter <= (r_dmc_period == 11'd0) ? 11'd1 : r_dmc_period;
                        if (r_dmc_level < 7'd112) begin
                            r_dmc_level <= r_dmc_level + 7'd4;
                        end else begin
                            r_dmc_level <= 7'd16;
                        end
                    end else begin
                        r_dmc_counter <= r_dmc_counter - 11'd1;
                    end
                end else begin
                    r_dmc_level <= 7'd0;
                end

                pulse0_mix   = (r_status_enable[0] && r_pulse0_phase) ? 9'd64 : 9'd0;
                pulse1_mix   = (r_status_enable[1] && r_pulse1_phase) ? 9'd48 : 9'd0;
                triangle_mix = (r_status_enable[2] && (r_triangle_length != 5'd0)) ? ({5'b00000, r_triangle_step} << 1) : 9'd0;
                noise_mix    = (r_status_enable[3] && (r_noise_length != 5'd0)) ? {1'b0, r_noise_lfsr[7:0]} : 9'd0;
                dmc_mix      = (r_status_enable[4] && (r_dmc_length != 5'd0)) ? {2'b00, r_dmc_level} : 9'd0;

                mix_sum = pulse0_mix + pulse1_mix + triangle_mix + noise_mix + dmc_mix;
                o_audio_level <= (mix_sum[9:8] != 2'b00) ? 8'hFF : mix_sum[7:0];
                o_audio_beep  <= (r_status_enable[0] && r_pulse0_phase)
                               ^ (r_status_enable[1] && r_pulse1_phase)
                               ^ (r_status_enable[2] && r_triangle_step[0])
                               ^ (r_status_enable[3] && r_noise_lfsr[0])
                               ^ (r_status_enable[4] && r_dmc_level[0]);
            end else begin
                r_audio_div <= r_audio_div + 9'd1;
            end
        end
    end

endmodule : nes_apu
