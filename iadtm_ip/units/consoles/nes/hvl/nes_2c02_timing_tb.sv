// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_timing_tb.sv
// Description: Directed checks for the NTSC 2C02 raster schedule.
//--------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module nes_2c02_timing_tb;
    logic clk;
    logic rst_n;
      logic ppu_tick;
    logic rendering_enabled;
    wire [8:0] dot;
    wire [8:0] scanline;
    wire odd_frame;
    wire visible;
    wire vblank;
      wire vblank_start;
      wire vblank_end;
    wire prerender;
      wire rendering;
      wire background_fetch;
      wire [7:0] pixel_x;
      wire [7:0] pixel_y;
    wire frame_start;
    wire scanline_start;

    nes_2c02_timing dut (
      .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(ppu_tick),
        .i_rendering_enabled(rendering_enabled),
        .o_dot(dot), .o_scanline(scanline), .o_odd_frame(odd_frame),
      .o_visible(visible), .o_vblank(vblank),
      .o_vblank_start(vblank_start), .o_vblank_end(vblank_end),
      .o_prerender(prerender), .o_rendering(rendering),
      .o_background_fetch(background_fetch),
      .o_pixel_x(pixel_x), .o_pixel_y(pixel_y),
        .o_frame_start(frame_start), .o_scanline_start(scanline_start)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] dot=%0d scanline=%0d odd=%0d", message,
                   dot, scanline, odd_frame);
    endtask

    initial begin
        rst_n = 1'b0;
      ppu_tick = 1'b1;
        rendering_enabled = 1'b0;
        repeat (2) @(posedge clk);
      @(negedge clk);
        rst_n = 1'b1;
        #1;
        check((dot == 0) && (scanline == 0) && frame_start && !visible,
              "reset starts at frame origin before pixel dot 1");
        @(posedge clk);
        #1;
        check((dot == 1) && (scanline == 0) && visible &&
              (pixel_x == 0) && (pixel_y == 0),
              "first visible dot maps to pixel 0,0");

      repeat (241 * 341) @(posedge clk);
        #1;
        check((scanline == 241) && (dot == 1) && vblank && vblank_start,
              "vblank begins at scanline 241 dot 1");

      repeat (20 * 341 - 1) @(posedge clk);
        #1;
        check((scanline == 261) && (dot == 0) && prerender,
              "pre-render scanline follows vblank");
        @(posedge clk);
        #1;
        check((scanline == 261) && (dot == 1) && !vblank && vblank_end,
              "vblank ends at pre-render dot 1");

        repeat (340) @(posedge clk);
        #1;

        check((scanline == 0) && (dot == 0) && odd_frame,
              "first complete frame is 341 dots per scanline");
        check(!rendering && !background_fetch,
              "rendering stays disabled when the mask is disabled");

        rendering_enabled = 1'b1;
        #1;
        check(rendering && !background_fetch,
              "rendering starts at frame origin before fetch dot 1");
        @(posedge clk);
        #1;
        check((dot == 1) && rendering && background_fetch,
              "background fetch begins at dot 1");
        repeat (255) @(posedge clk);
        #1;
        check((dot == 256) && background_fetch,
              "background fetch includes dot 256");
        @(posedge clk);
        #1;
        check((dot == 257) && !background_fetch,
              "background fetch pauses after dot 256");
        repeat (63) @(posedge clk);
        #1;
        check((dot == 320) && !background_fetch,
              "background fetch is idle before the second fetch window");
        @(posedge clk);
        #1;
        check((dot == 321) && background_fetch,
              "background fetch resumes at dot 321");
        repeat (261 * 341 + 18) @(posedge clk);
        #1;
        check((scanline == 261) && (dot == 339) && odd_frame,
              "odd frame reaches pre-render skip point");
        @(posedge clk);
        #1;
        check((scanline == 0) && (dot == 0) && !odd_frame,
              "odd frame skips pre-render dot 340");

        $display("PASS: nes_2c02_timing_tb");
        $finish;
    end
endmodule
`default_nettype wire