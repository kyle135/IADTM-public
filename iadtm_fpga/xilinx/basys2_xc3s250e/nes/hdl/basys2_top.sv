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
    wire [3:0] core_leds_n;
    wire [7:0] core_vga_r;
    wire [7:0] core_vga_g;
    wire [7:0] core_vga_b;
    wire       unused_i2c_scl;
    wire       unused_i2c_sda;
    wire       unused_scl;
    wire       unused_sda;
    wire [15:0] unused_sd_dq;

    assign led[3:0] = ~core_leds_n;
    assign led[7:4] = sw[3:0];
    assign vga_r = core_vga_r[7:5];
    assign vga_g = core_vga_g[7:5];
    assign vga_b = core_vga_b[7:6];

    fpga_top core (
        .i_clk(clk_50mhz),
        .i_rstn(~btn[3]),
        .o_leds(core_leds_n),
        .i_ckey({~sw[0], ~btn[2], ~btn[1], ~btn[0]}),
        .o_dig(),
        .o_seg(),
        .o_beep(),
        .i_ir(~sw[3]),
        .t_i2c_scl(unused_i2c_scl),
        .t_i2c_sda(unused_i2c_sda),
        .t_scl(unused_scl),
        .t_sda(unused_sda),
        .o_uart_txd(),
        .i_uart_rxd(~sw[4]),
        .i_ps_clock(~sw[1]),
        .i_ps_data(~sw[2]),
        .o_vga_hsync(vga_hsync),
        .o_vga_vsync(vga_vsync),
        .o_vga_r(core_vga_r),
        .o_vga_g(core_vga_g),
        .o_vga_b(core_vga_b),
        .o_lcd_rw(),
        .o_lcd_rs(),
        .o_lcd_en(),
        .o_lcd_d(),
        .o_sd_clk(),
        .o_sd_cke(),
        .o_sd_cs_n(),
        .o_sd_ras_n(),
        .o_sd_cas_n(),
        .o_sd_we_n(),
        .o_sd_ldqm(),
        .o_sd_udqm(),
        .o_sd_bs(),
        .o_sd_a(),
        .t_sd_dq(unused_sd_dq)
    );
endmodule

`default_nettype wire