// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_framebuffer.sv
// Module:      nes_2c02_framebuffer
// Description: Simulation/reference framebuffer for a raster-driven 2C02 pixel path.
//              PPU pixels are written at their native 256x240 coordinates. A separate
//              reader can inspect the completed frame without coupling the pixel
//              producer to a display timing model. The read is registered, so
//              o_read_rgb follows i_read_x / i_read_y by one clock and the pixel
//              store maps to block RAM.
//              Each pixel is stored as its 9-bit 2C02 colour ({emphasis, palette
//              index}, see nes_2c02_rgb.svh) and converted to RGB on read: 553 Kbit
//              instead of 1.47 Mbit of 24-bit RGB.
//--------------------------------------------------------------------------------------
`default_nettype none

module nes_2c02_framebuffer #(
    parameter integer WIDTH  = 256,
    parameter integer HEIGHT = 240
)(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_frame_start,
    input  wire        i_pixel_valid,
    input  wire [7:0]  i_pixel_x,
    input  wire [7:0]  i_pixel_y,
    input  wire [8:0]  i_pixel_color,
    input  wire [7:0]  i_read_x,
    input  wire [7:0]  i_read_y,
    output logic [23:0] o_read_rgb,
    output logic        o_frame_ready
);

    `include "nes_2c02_rgb.svh"

    localparam integer PIXEL_COUNT = WIDTH * HEIGHT;
    localparam integer INDEX_WIDTH = $clog2(PIXEL_COUNT);
    logic [8:0]  r_pixels [0:PIXEL_COUNT-1];
    logic [8:0]  r_read_color;
    logic        r_read_in_range;
    logic        w_write_enable;
    integer write_index;
    integer read_index;

    always_comb begin
        w_write_enable = i_rst_n && i_pixel_valid &&
                         (i_pixel_x < WIDTH) && (i_pixel_y < HEIGHT);
        write_index = i_pixel_y * WIDTH + i_pixel_x;
        read_index = (i_read_y < HEIGHT) ? (i_read_y * WIDTH + i_read_x) : 0;
        o_read_rgb = r_read_in_range ? f_rgb_color(r_read_color) : 24'h000000;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_frame_ready <= 1'b0;
        end else begin
            if (i_frame_start)
                o_frame_ready <= 1'b0;
            if (w_write_enable && (i_pixel_x == WIDTH - 1) && (i_pixel_y == HEIGHT - 1))
                o_frame_ready <= 1'b1;
        end
    end

    // Neither the pixel store nor its read register is reset, so the tools map
    // the store to block RAM.
    always_ff @(posedge i_clk) begin
        if (w_write_enable)
            r_pixels[write_index[INDEX_WIDTH-1:0]] <= i_pixel_color;
        r_read_color <= r_pixels[read_index[INDEX_WIDTH-1:0]];
        r_read_in_range <= (i_read_x < WIDTH);
    end

endmodule
`default_nettype wire
