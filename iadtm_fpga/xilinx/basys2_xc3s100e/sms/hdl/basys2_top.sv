// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module basys2_top (
    input  wire       clk_50mhz,
    input  wire [3:0] btn,
    input  wire [7:0] sw,
    output wire [7:0] led,
    output wire [2:0] vga_r,
    output wire [2:0] vga_g,
    output wire [1:0] vga_b,
    output wire       vga_hsync,
    output wire       vga_vsync
);
    wire [1:0] core_leds_n;
    wire [4:0] core_vga_r;
    wire [5:0] core_vga_g;
    wire [4:0] core_vga_b;

    assign led[1:0] = ~core_leds_n;
    assign led[7:2] = {1'b0, sw[4:0]};
    assign vga_r = core_vga_r[4:2];
    assign vga_g = core_vga_g[5:3];
    assign vga_b = core_vga_b[4:3];

    sms #(
        .ROM_DEPTH(1024),
        .ROM_ADDR_BITS(10)
    ) core (
        .i_clk(clk_50mhz),
        .i_rst_n(~btn[3]),
        .o_leds(core_leds_n),
        .i_ckey(~btn[1:0]),
        .o_dig(),
        .o_seg(),
        .o_beep(),
        .o_audio_level(),
        .o_vga_hsync(vga_hsync),
        .o_vga_vsync(vga_vsync),
        .o_vga_r(core_vga_r),
        .o_vga_g(core_vga_g),
        .o_vga_b(core_vga_b),
        .o_sd_mosi(),
        .o_sd_cs_n(),
        .i_sd_miso(1'b1),
        .o_sd_clk()
    );
endmodule

`default_nettype wire