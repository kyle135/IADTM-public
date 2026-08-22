`timescale 1ns/1ps
`default_nettype none
module tg16_bg_renderer_tb;
    logic clk;
    logic rst_n;
    logic enable;
    logic [9:0] x;
    logic [9:0] y;
    logic [9:0] scroll_x;
    logic [9:0] scroll_y;
    logic [1:0] bat_size;
    logic cfg_we;
    logic [1:0] cfg_type;
    logic [15:0] cfg_addr;
    logic [15:0] cfg_wdata;
    wire [3:0] palette;
    wire [3:0] pixel;
    wire opaque;

    tg16_bg_renderer dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_enable(enable),
        .i_x(x),
        .i_y(y),
        .i_scroll_x(scroll_x),
        .i_scroll_y(scroll_y),
        .i_bat_size(bat_size),
        .i_cfg_we(cfg_we),
        .i_cfg_type(cfg_type),
        .i_cfg_addr(cfg_addr),
        .i_cfg_wdata(cfg_wdata),
        .o_palette(palette),
        .o_pixel(pixel),
        .o_opaque(opaque)
    );

    always #5 clk = ~clk;

    task automatic cfg_write(input logic [1:0] t, input logic [15:0] a, input logic [15:0] d);
        begin
            cfg_type = t;
            cfg_addr = a;
            cfg_wdata = d;
            cfg_we = 1'b1;
            @(posedge clk);
            cfg_we = 1'b0;
            cfg_type = 2'd0;
            cfg_addr = 16'h0000;
            cfg_wdata = 16'h0000;
            @(posedge clk);
        end
    endtask

    task automatic expect_pixel(
        input [3:0] exp_palette,
        input [3:0] exp_pixel,
        input logic exp_opaque,
        input string tag
    );
        begin
            #1;
            if (palette !== exp_palette || pixel !== exp_pixel || opaque !== exp_opaque)
                $fatal(1, "%s exp(pal=%1h pix=%1h op=%0d) got(pal=%1h pix=%1h op=%0d)",
                    tag, exp_palette, exp_pixel, exp_opaque, palette, pixel, opaque);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        enable = 1'b0;
        x = 10'd0;
        y = 10'd0;
        scroll_x = 10'd0;
        scroll_y = 10'd0;
        bat_size = 2'd0;
        cfg_we = 1'b0;
        cfg_type = 2'd0;
        cfg_addr = 16'h0000;
        cfg_wdata = 16'h0000;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // Tile 1 palette 0xA at BAT[0], tile 2 palette 0x3 at BAT[1].
        cfg_write(2'd0, 16'h0000, 16'hA001);
        cfg_write(2'd0, 16'h0001, 16'h3002);

        // Tile 1 row0 planes: left nibble=2, right nibble=7.
        cfg_write(2'd1, 16'h0010, 16'h0200);
        cfg_write(2'd1, 16'h0011, 16'h0007);

        // Tile 2 row0 planes: left nibble=0 (transparent), right nibble=5.
        cfg_write(2'd1, 16'h0020, 16'h0000);
        cfg_write(2'd1, 16'h0021, 16'h0005);

        enable = 1'b1;
        bat_size = 2'd0;

        // Base fetch from tile 1, left half.
        x = 10'd0;
        y = 10'd0;
        scroll_x = 10'd0;
        scroll_y = 10'd0;
        @(posedge clk);
        expect_pixel(4'hA, 4'h2, 1'b1, "base_tile1_left");

        // X shift inside same tile into right half nibble.
        x = 10'd4;
        @(posedge clk);
        expect_pixel(4'hA, 4'h7, 1'b1, "tile1_right_half");

        // Horizontal scroll into tile 2, transparent left nibble.
        x = 10'd0;
        scroll_x = 10'd8;
        @(posedge clk);
        expect_pixel(4'h3, 4'h0, 1'b0, "tile2_left_transparent");

        // Same scrolled tile 2, right nibble opaque.
        x = 10'd4;
        @(posedge clk);
        expect_pixel(4'h3, 4'h5, 1'b1, "tile2_right_opaque");

        // 64x32 map mode: verify width wrap to BAT[0] at x=512.
        bat_size = 2'd1;
        scroll_x = 10'd0;
        x = 10'd512;
        @(posedge clk);
        expect_pixel(4'hA, 4'h2, 1'b1, "map64_wrap_x");

        // Disable renderer should force transparent zero output.
        enable = 1'b0;
        @(posedge clk);
        expect_pixel(4'h0, 4'h0, 1'b0, "disabled_output");

        $display("[PASS] tg16_bg_renderer_tb");
        $finish;
    end
endmodule : tg16_bg_renderer_tb
`default_nettype wire
