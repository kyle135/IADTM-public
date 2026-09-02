//--------------------------------------------------------------------------------------
// File:        nes_2c02_framebuffer.sv
// Module:      nes_2c02_framebuffer
// Description: Simulation/reference framebuffer for a raster-driven 2C02 pixel path.
//              PPU pixels are written at their native 256x240 coordinates. A separate
//              reader can inspect the completed frame without coupling the pixel
//              producer to a display timing model.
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
    input  wire [23:0] i_pixel_rgb,
    input  wire [7:0]  i_read_x,
    input  wire [7:0]  i_read_y,
    output logic [23:0] o_read_rgb,
    output logic        o_frame_ready
);

    localparam integer PIXEL_COUNT = WIDTH * HEIGHT;
    logic [23:0] r_pixels [0:PIXEL_COUNT-1];
    integer write_index;
    integer read_index;

    always_comb begin
        read_index = (i_read_y < HEIGHT) ? (i_read_y * WIDTH + i_read_x) : 0;
        o_read_rgb = (i_read_x < WIDTH) ? r_pixels[read_index] : 24'h000000;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_frame_ready <= 1'b0;
        end else begin
            if (i_frame_start)
                o_frame_ready <= 1'b0;
            if (i_pixel_valid && (i_pixel_x < WIDTH) && (i_pixel_y < HEIGHT)) begin
                write_index = i_pixel_y * WIDTH + i_pixel_x;
                r_pixels[write_index] <= i_pixel_rgb;
                if ((i_pixel_x == WIDTH - 1) && (i_pixel_y == HEIGHT - 1))
                    o_frame_ready <= 1'b1;
            end
        end
    end

endmodule
`default_nettype wire