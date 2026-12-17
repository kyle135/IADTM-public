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
    wire [7:0] core_vga_r;
    wire [7:0] core_vga_g;
    wire [7:0] core_vga_b;

    assign led = sw;
    assign vga_r = core_vga_r[7:5];
    assign vga_g = core_vga_g[7:5];
    assign vga_b = core_vga_b[7:6];

    // Board has only 4 buttons + 8 switches for 2 joypads x 8 buttons each.
    // Player 1's 8 buttons are wired to the 8 switches (toggled/held, which
    // suits NES buttons better than momentary press for bring-up testing);
    // btn[3] is reset (matches the board's existing reset convention), btn[2:0]
    // are spare. Player 2 is tied idle (no physical control surface for it).
    nes core (
        .i_clk         (clk_50mhz),
        .i_rst_n       (~btn[3]),
        .i_btn1_a_n    (~sw[0]),
        .i_btn1_b_n    (~sw[1]),
        .i_btn1_sel_n  (~sw[2]),
        .i_btn1_start_n(~sw[3]),
        .i_btn1_up_n   (~sw[4]),
        .i_btn1_down_n (~sw[5]),
        .i_btn1_left_n (~sw[6]),
        .i_btn1_right_n(~sw[7]),
        .i_btn2_a_n    (1'b1),
        .i_btn2_b_n    (1'b1),
        .i_btn2_sel_n  (1'b1),
        .i_btn2_start_n(1'b1),
        .i_btn2_up_n   (1'b1),
        .i_btn2_down_n (1'b1),
        .i_btn2_left_n (1'b1),
        .i_btn2_right_n(1'b1),
        .o_beep        (),
        .o_vga_hsync   (vga_hsync),
        .o_vga_vsync   (vga_vsync),
        .o_vga_r       (core_vga_r),
        .o_vga_g       (core_vga_g),
        .o_vga_b       (core_vga_b)
    );
endmodule

`default_nettype wire