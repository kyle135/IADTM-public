// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_sprite_eval.sv
// Module:      nes_2c02_sprite_eval
// Description: Native-dot 2C02 sprite evaluation and OAM behavior reference.
//--------------------------------------------------------------------------------------
`default_nettype none

module nes_2c02_sprite_eval #(
    parameter integer OAM_DECAY_CYCLES = 1000000
)(
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_ppu_tick,
    input  wire [8:0] i_dot,
    input  wire [8:0] i_scanline,
    input  wire       i_rendering_enabled,
    input  wire       i_sprite_16,
    input  wire       i_oam_wr,
    input  wire [7:0] i_oam_adr,
    input  wire [7:0] i_oam_dat,
    input  wire [7:0] i_cpu_oam_adr,
    input  wire [4:0] i_secondary_adr,
    output logic [7:0] o_cpu_oam_dat,
    output logic [7:0] o_secondary_dat,
    output logic       o_sprite_overflow,
    output logic [6:0] o_eval_n,
    output logic [1:0] o_eval_m
);

    logic [7:0]  r_primary_oam [0:255];
    logic [7:0]  r_secondary_oam [0:31];
    logic [31:0] r_refresh_cycle [0:63];
    logic [31:0] r_cycle;
    logic [3:0]  r_sprite_count;
    logic [8:0]  w_target_scanline;
    logic [7:0]  w_eval_data;
    logic [8:0]  w_eval_top;
    logic        w_eval_in_range;
    logic        w_visible_or_prerender;

    assign w_visible_or_prerender = (i_scanline < 9'd240) || (i_scanline == 9'd261);
    assign w_target_scanline = (i_scanline == 9'd261) ? 9'd0 : (i_scanline + 9'd1);
    assign w_eval_data = r_primary_oam[{o_eval_n[5:0], o_eval_m}];
    assign w_eval_top = {1'b0, w_eval_data} + 9'd1;
    assign w_eval_in_range = (w_target_scanline >= w_eval_top) &&
                             (w_target_scanline < (w_eval_top + (i_sprite_16 ? 9'd16 : 9'd8)));

    always_comb begin
        if ((r_cycle - r_refresh_cycle[i_cpu_oam_adr[7:2]]) >= OAM_DECAY_CYCLES)
            o_cpu_oam_dat = 8'hFF;
        else if (i_rendering_enabled && w_visible_or_prerender &&
                 (i_dot >= 9'd1) && (i_dot <= 9'd64))
            o_cpu_oam_dat = 8'hFF;
        else if (i_rendering_enabled && w_visible_or_prerender &&
                 (i_dot >= 9'd65) && (i_dot <= 9'd256))
            o_cpu_oam_dat = w_eval_data;
        else
            o_cpu_oam_dat = r_primary_oam[i_cpu_oam_adr];
        o_secondary_dat = r_secondary_oam[i_secondary_adr];
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_cycle <= 32'd0;
            o_sprite_overflow <= 1'b0;
            o_eval_n <= 7'd0;
            o_eval_m <= 2'd0;
            r_sprite_count <= 4'd0;
            for (int idx = 0; idx < 256; idx = idx + 1)
                r_primary_oam[idx] <= 8'hFF;
            for (int idx = 0; idx < 32; idx = idx + 1)
                r_secondary_oam[idx] <= 8'hFF;
            for (int idx = 0; idx < 64; idx = idx + 1)
                r_refresh_cycle[idx] <= 32'd0;
        end else begin
            r_cycle <= r_cycle + 32'd1;

            if (i_oam_wr) begin
                r_primary_oam[i_oam_adr] <= i_oam_dat;
                r_refresh_cycle[i_oam_adr[7:2]] <= r_cycle;
            end

            if (i_ppu_tick && (i_scanline == 9'd261) && (i_dot == 9'd1))
                o_sprite_overflow <= 1'b0;

            if (i_ppu_tick && i_rendering_enabled && w_visible_or_prerender) begin
                if (i_dot == 9'd1) begin
                    o_eval_n <= 7'd0;
                    o_eval_m <= 2'd0;
                    r_sprite_count <= 4'd0;
                end

                if ((i_dot >= 9'd1) && (i_dot <= 9'd64) && !i_dot[0])
                    r_secondary_oam[(i_dot >> 1) - 1] <= 8'hFF;

                if ((i_dot >= 9'd65) && (i_dot <= 9'd256) && !i_dot[0] &&
                    (o_eval_n < 7'd64)) begin
                    r_refresh_cycle[o_eval_n[5:0]] <= r_cycle;
                    if (r_sprite_count < 4'd8) begin
                        if (o_eval_m == 2'd0) begin
                            if (w_eval_in_range) begin
                                r_secondary_oam[{r_sprite_count[2:0], 2'b00}] <= w_eval_data;
                                o_eval_m <= 2'd1;
                            end else begin
                                o_eval_n <= o_eval_n + 7'd1;
                            end
                        end else begin
                            r_secondary_oam[{r_sprite_count[2:0], o_eval_m}] <= w_eval_data;
                            if (o_eval_m == 2'd3) begin
                                r_sprite_count <= r_sprite_count + 4'd1;
                                o_eval_n <= o_eval_n + 7'd1;
                                o_eval_m <= 2'd0;
                            end else begin
                                o_eval_m <= o_eval_m + 2'd1;
                            end
                        end
                    end else begin
                        // Eight found: the 2C02 reads OAM[n][m] as a Y. In range sets the
                        // overflow flag. Out of range steps n and m together (m without a
                        // carry into n), the hardware's diagonal scan.
                        if (w_eval_in_range)
                            o_sprite_overflow <= 1'b1;
                        o_eval_m <= o_eval_m + 2'd1;
                        o_eval_n <= o_eval_n + 7'd1;
                    end
                end
            end
        end
    end

endmodule
`default_nettype wire
