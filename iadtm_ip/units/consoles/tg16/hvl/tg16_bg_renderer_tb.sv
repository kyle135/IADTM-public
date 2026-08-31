`timescale 1ns/1ps
`default_nettype none
module tg16_bg_renderer_tb;
    logic enable;
    logic [9:0] x;
    logic [9:0] y;
    logic [9:0] scroll_x;
    logic [9:0] scroll_y;
    logic [1:0] bat_size;
    wire [11:0] bat_addr;
    logic [15:0] bat_entry;
    wire [14:0] pat_addr;
    logic [15:0] pattern_word;
    wire [3:0] palette;
    wire [3:0] pixel;
    wire opaque;

    // Fake VRAM standing in for the shared VDC VRAM: the raster engine would
    // fetch these words from real memory across two clock cycles; here they
    // are looked up combinationally by the address the DUT itself generates.
    logic [15:0] fake_bat [0:4095];
    logic [15:0] fake_pattern [0:32767];

    tg16_bg_renderer dut (
        .i_enable(enable),
        .i_x(x),
        .i_y(y),
        .i_scroll_x(scroll_x),
        .i_scroll_y(scroll_y),
        .i_bat_size(bat_size),
        .o_bat_addr(bat_addr),
        .i_bat_entry(bat_entry),
        .o_pat_addr(pat_addr),
        .i_pattern_word(pattern_word),
        .o_palette(palette),
        .o_pixel(pixel),
        .o_opaque(opaque)
    );

    // Models the two-step fetch a real raster sequencer performs: resolve
    // the BAT address, "fetch" it, then resolve the pattern address (which
    // depends on the BAT entry) and "fetch" that.
    task automatic settle;
        begin
            #1;
            bat_entry = fake_bat[bat_addr];
            #1;
            pattern_word = fake_pattern[pat_addr];
            #1;
        end
    endtask

    task automatic expect_pixel(
        input [3:0] exp_palette,
        input [3:0] exp_pixel,
        input logic exp_opaque,
        input string tag
    );
        begin
            settle();
            if (palette !== exp_palette || pixel !== exp_pixel || opaque !== exp_opaque)
                $fatal(1, "%s exp(pal=%1h pix=%1h op=%0d) got(pal=%1h pix=%1h op=%0d)",
                    tag, exp_palette, exp_pixel, exp_opaque, palette, pixel, opaque);
        end
    endtask

    integer i;
    initial begin
        for (i = 0; i < 4096; i = i + 1)
            fake_bat[i] = 16'h0000;
        for (i = 0; i < 32768; i = i + 1)
            fake_pattern[i] = 16'h0000;

        enable = 1'b0;
        x = 10'd0;
        y = 10'd0;
        scroll_x = 10'd0;
        scroll_y = 10'd0;
        bat_size = 2'd0;
        bat_entry = 16'h0000;
        pattern_word = 16'h0000;

        // Tile 1 palette 0xA at BAT[0], tile 2 palette 0x3 at BAT[1].
        fake_bat[16'h0000] = 16'hA001;
        fake_bat[16'h0001] = 16'h3002;

        // Tile 1 row0 planes: left nibble=2, right nibble=7.
        fake_pattern[16'h0010] = 16'h0200;
        fake_pattern[16'h0011] = 16'h0007;

        // Tile 2 row0 planes: left nibble=0 (transparent), right nibble=5.
        fake_pattern[16'h0020] = 16'h0000;
        fake_pattern[16'h0021] = 16'h0005;

        enable = 1'b1;
        bat_size = 2'd0;

        // Base fetch from tile 1, left half.
        x = 10'd0;
        y = 10'd0;
        scroll_x = 10'd0;
        scroll_y = 10'd0;
        expect_pixel(4'hA, 4'h2, 1'b1, "base_tile1_left");

        // X shift inside same tile into right half nibble.
        x = 10'd4;
        expect_pixel(4'hA, 4'h7, 1'b1, "tile1_right_half");

        // Horizontal scroll into tile 2, transparent left nibble.
        x = 10'd0;
        scroll_x = 10'd8;
        expect_pixel(4'h3, 4'h0, 1'b0, "tile2_left_transparent");

        // Same scrolled tile 2, right nibble opaque.
        x = 10'd4;
        expect_pixel(4'h3, 4'h5, 1'b1, "tile2_right_opaque");

        // 64x32 map mode: verify width wrap to BAT[0] at x=512.
        bat_size = 2'd1;
        scroll_x = 10'd0;
        x = 10'd512;
        expect_pixel(4'hA, 4'h2, 1'b1, "map64_wrap_x");

        // Disable renderer should force transparent zero output.
        enable = 1'b0;
        expect_pixel(4'h0, 4'h0, 1'b0, "disabled_output");

        $display("[PASS] tg16_bg_renderer_tb");
        $finish;
    end
endmodule : tg16_bg_renderer_tb
`default_nettype wire
