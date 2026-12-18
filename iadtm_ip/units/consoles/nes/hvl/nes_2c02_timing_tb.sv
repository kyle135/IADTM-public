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
    logic pat_hi, spr_hi, spr16, bus_a12;
    wire  mapper_a12;

    nes_2c02_timing dut (
      .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(ppu_tick),
        .i_rendering_enabled(rendering_enabled),
        .o_dot(dot), .o_scanline(scanline), .o_odd_frame(odd_frame),
      .o_visible(visible), .o_vblank(vblank),
      .o_vblank_start(vblank_start), .o_vblank_end(vblank_end),
      .o_prerender(prerender), .o_rendering(rendering),
      .o_background_fetch(background_fetch),
      .o_pixel_x(pixel_x), .o_pixel_y(pixel_y),
        .o_frame_start(frame_start), .o_scanline_start(scanline_start),
        .i_pattern_table_high(pat_hi), .i_sprite_table_high(spr_hi), .i_sprite_16(spr16),
        .i_bus_a12(bus_a12), .o_mapper_a12(mapper_a12)
    );

    // The dots of one scanline on which A12 rises (the registered output goes high one
    // clock after the dot it belongs to), from dot 0 of `line`.
    int rises [$];
    task automatic a12_rises_on(input int line);
        logic prev;
        begin
            rises.delete();
            while (!((scanline == line) && (dot == 0))) begin @(posedge clk); #1; end
            prev = mapper_a12;
            for (int i = 0; i < 341; i++) begin
                @(posedge clk); #1;
                if (mapper_a12 && !prev) rises.push_back(int'(dot) - 1);
                prev = mapper_a12;
            end
        end
    endtask

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] dot=%0d scanline=%0d odd=%0d", message,
                   dot, scanline, odd_frame);
    endtask

    initial begin
        rst_n = 1'b0;
        pat_hi = 1'b0; spr_hi = 1'b0; spr16 = 1'b0; bus_a12 = 1'b0;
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

        // PPU bus A12, which the MMC3 counts (nesdev "PPU rendering", "MMC3"). Each 8-dot
        // fetch group puts nametable and attribute addresses (A12 = 0) out for 4 dots, then
        // the pattern low and high bytes for 4; A12 rises on the first dot of a pattern
        // fetch from the $1000 table. Dots 1-256 and 321-336 fetch background tiles, 257-320
        // the eight sprite slots.
        //  - Background $0000, sprites $1000 (the usual MMC3 setup): A12 rises at dots 261,
        //    269, ... 317, after 260 dots low, so the MMC3 counts once a line, at 261 (the
        //    nesdev "dot 260" in its 0-based fetch numbering).
        //  - Background $1000, sprites $0000: rises every 8 dots from 5 to 253, then at 325
        //    and 333; the MMC3 counts at 325, the first rise after the 64-dot low gap.
        pat_hi = 1'b0; spr_hi = 1'b1; spr16 = 1'b0;
        for (int line = 5; line <= 6; line++) begin
            a12_rises_on(line);
            if (rises.size() != 8)
                $fatal(1, "FAIL [A12, sprites at $1000] %0d rises on line %0d, expected 8", rises.size(), line);
            for (int k = 0; k < 8; k++)
                check(rises[k] == 261 + 8 * k, $sformatf("A12 (sprites at $1000) rise %0d at dot %0d, expected %0d",
                                                         k, rises[k], 261 + 8 * k));
        end
        a12_rises_on(261);                          // the pre-render line fetches the same way
        check((rises.size() == 8) && (rises[0] == 261), "A12 on the pre-render line: first rise at dot 261");
        spr16 = 1'b1;                               // 8x16: tile bit 0 picks the table
        a12_rises_on(10);
        check((rises.size() == 8) && (rises[0] == 261), "A12 with 8x16 sprites (unused slots: tile $FF, table $1000)");
        spr16 = 1'b0;
        pat_hi = 1'b1; spr_hi = 1'b0;
        a12_rises_on(20);
        if (rises.size() != 34)
            $fatal(1, "FAIL [A12, background at $1000] %0d rises, expected 32 + 2", rises.size());
        for (int k = 0; k < 32; k++)
            check(rises[k] == 5 + 8 * k, $sformatf("A12 (background at $1000) rise at dot %0d, expected %0d",
                                                   rises[k], 5 + 8 * k));
        check((rises[32] == 325) && (rises[33] == 333), "A12 (background at $1000): the prefetch rises at 325 and 333");
        pat_hi = 1'b0; spr_hi = 1'b0;
        a12_rises_on(30);
        check(rises.size() == 0, "A12 stays low with both tables at $0000");
        // Not rendering, the bus holds v: A12 follows v[12].
        rendering_enabled = 1'b0;
        a12_rises_on(240);
        bus_a12 = 1'b1;
        repeat (2) @(posedge clk); #1;
        check(mapper_a12, "A12 follows v[12] when not rendering");
        bus_a12 = 1'b0;

        $display("PASS: nes_2c02_timing_tb");
        $finish;
    end
endmodule
`default_nettype wire