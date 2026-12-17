// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_reference.sv
// Module:      nes_2c02_reference
// Description: Simulation-first native 2C02 raster composition.
//              The timing owner, background pixel producer, and native framebuffer
//              are connected here as the reference video path.
//--------------------------------------------------------------------------------------
`default_nettype none

module nes_2c02_reference #(
    parameter integer CHR_STORAGE_BANKS = 1
)(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_rendering_enabled,
    input  wire [7:0]  i_ppu_ctrl,
    input  wire [7:0]  i_ppu_mask,
    input  wire [7:0]  i_scroll_x,
    input  wire [7:0]  i_scroll_y,
    input  wire [1:0]  i_mirror_mode,
    input  wire        i_mapper1_active,
    input  wire        i_chr_4k_mode,
    input  wire [4:0]  i_chr_bank0,
    input  wire [4:0]  i_chr_bank1,
    input  wire [4:0]  i_mapper3_chr_bank,
    input  wire        i_mapper3_active,
    input  wire        i_ppu_dat_wr,
    input  wire [13:0] i_ppu_adr,
    input  wire [7:0]  i_ppu_dat_out,
    input  wire        i_oam_wr,
    input  wire [7:0]  i_oam_adr,
    input  wire [7:0]  i_oam_dat,
    input  wire [7:0]  i_read_x,
    input  wire [7:0]  i_read_y,
    output wire [23:0] o_read_rgb,
    output wire        o_frame_ready,
    output wire [8:0]  o_dot,
    output wire [8:0]  o_scanline,
    output wire        o_vblank,
    output wire        o_sprite0_hit,
    output wire        o_sprite_overflow
);

    wire ppu_tick;
    wire odd_frame;
    wire visible;
    wire vblank_start;
    wire vblank_end;
    wire prerender;
    wire rendering;
    wire background_fetch;
    wire [7:0] timing_pixel_x;
    wire [7:0] timing_pixel_y;
    wire [7:0] rendered_pixel_x;
    wire [7:0] rendered_pixel_y;
    wire pixel_valid;
    wire [8:0] pixel_color;
    wire frame_start;
    wire scanline_start;

    assign ppu_tick = 1'b1;

    nes_2c02_timing u_timing (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_ppu_tick(ppu_tick),
        .i_rendering_enabled(i_rendering_enabled), .o_dot(o_dot),
        .o_scanline(o_scanline), .o_odd_frame(odd_frame), .o_visible(visible),
        .o_vblank(o_vblank), .o_vblank_start(vblank_start),
        .o_vblank_end(vblank_end), .o_prerender(prerender),
        .o_rendering(rendering), .o_background_fetch(background_fetch),
        .o_pixel_x(timing_pixel_x), .o_pixel_y(timing_pixel_y),
        .o_frame_start(frame_start), .o_scanline_start(scanline_start)
    );

    nes_2c02_background #(.CHR_STORAGE_BANKS(CHR_STORAGE_BANKS)) u_background (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_ppu_tick(ppu_tick),
        .i_dot(o_dot), .i_scanline(o_scanline), .i_visible(visible),
        .i_ppu_ctrl(i_ppu_ctrl), .i_ppu_mask(i_ppu_mask),
        .i_scroll_x(i_scroll_x), .i_scroll_y(i_scroll_y),
        .i_mirror_mode(i_mirror_mode), .i_mapper1_active(i_mapper1_active),
        .i_chr_4k_mode(i_chr_4k_mode), .i_chr_bank0(i_chr_bank0),
        .i_chr_bank1(i_chr_bank1), .i_mapper3_chr_bank(i_mapper3_chr_bank),
        .i_mapper3_active(i_mapper3_active), .i_ppu_dat_wr(i_ppu_dat_wr),
        .i_ppu_adr(i_ppu_adr), .i_ppu_dat_out(i_ppu_dat_out),
        .i_oam_wr(i_oam_wr), .i_oam_adr(i_oam_adr), .i_oam_dat(i_oam_dat),
        .o_pixel_valid(pixel_valid), .o_pixel_x(rendered_pixel_x),
        .o_pixel_y(rendered_pixel_y), .o_pixel_color(pixel_color),
        .o_pixel_rgb(),
        .o_sprite0_hit(o_sprite0_hit), .o_sprite_overflow(o_sprite_overflow)
    );

    nes_2c02_framebuffer u_framebuffer (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_frame_start(frame_start),
        .i_pixel_valid(pixel_valid), .i_pixel_x(rendered_pixel_x),
        .i_pixel_y(rendered_pixel_y),
        .i_pixel_color(pixel_color), .i_read_x(i_read_x), .i_read_y(i_read_y),
        .o_read_rgb(o_read_rgb), .o_frame_ready(o_frame_ready)
    );

endmodule
`default_nettype wire
