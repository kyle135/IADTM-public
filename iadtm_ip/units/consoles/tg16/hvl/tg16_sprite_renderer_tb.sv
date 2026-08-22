`timescale 1ns/1ps
`default_nettype none
module tg16_sprite_renderer_tb;
    logic clk;
    logic rst_n;
    logic enable;
    logic [9:0] x;
    logic [9:0] y;
    logic [9:0] eval_line;
    logic cfg_we;
    logic [1:0] cfg_type;
    logic [15:0] cfg_addr;
    logic [15:0] cfg_wdata;
    wire [3:0] palette;
    wire [3:0] pixel;
    wire opaque;
    wire pri_out;
    wire collision;
    wire overflow;

    tg16_sprite_renderer dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_enable(enable),
        .i_x(x),
        .i_y(y),
        .i_eval_line(eval_line),
        .i_cfg_we(cfg_we),
        .i_cfg_type(cfg_type),
        .i_cfg_adr(cfg_addr),
        .i_cfg_wdat(cfg_wdata),
        .o_palette(palette),
        .o_pixel(pixel),
        .o_opaque(opaque),
        .o_priority(pri_out),
        .o_collision(collision),
        .o_overflow(overflow)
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

    task automatic sat_write(input integer idx, input [9:0] sy, input [9:0] sx, input [10:0] tile, input [15:0] attr);
        begin
            cfg_write(2'd0, {8'd0, idx[5:0], 2'd0}, {6'd0, sy});
            cfg_write(2'd0, {8'd0, idx[5:0], 2'd1}, {6'd0, sx});
            cfg_write(2'd0, {8'd0, idx[5:0], 2'd2}, {5'd0, tile});
            cfg_write(2'd0, {8'd0, idx[5:0], 2'd3}, attr);
        end
    endtask

    task automatic pat_write(input [10:0] tile, input [2:0] row, input [3:0] left_px, input [3:0] right_px);
        integer base;
        begin
            base = tile << 4;
            cfg_write(2'd1, base + (row << 1), {left_px, 8'h00});
            cfg_write(2'd1, base + (row << 1) + 1, {12'h000, right_px});
        end
    endtask

    task automatic expect_sample(
        input [3:0] exp_pal,
        input [3:0] exp_pix,
        input logic exp_op,
        input logic exp_pri,
        input logic exp_col,
        input logic exp_ov,
        input string tag
    );
        begin
            #1;
            if (palette !== exp_pal || pixel !== exp_pix || opaque !== exp_op ||
                pri_out !== exp_pri || collision !== exp_col || overflow !== exp_ov)
                $fatal(1,
                    "%s exp(pal=%1h pix=%1h op=%0d pri=%0d col=%0d ov=%0d) got(pal=%1h pix=%1h op=%0d pri=%0d col=%0d ov=%0d)",
                    tag, exp_pal, exp_pix, exp_op, exp_pri, exp_col, exp_ov,
                    palette, pixel, opaque, pri_out, collision, overflow);
        end
    endtask

    integer i;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        enable = 1'b0;
        x = 10'd0;
        y = 10'd0;
        eval_line = 10'd0;
        cfg_we = 1'b0;
        cfg_type = 2'd0;
        cfg_addr = 16'h0000;
        cfg_wdata = 16'h0000;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // Pattern seeds.
        pat_write(11'd1, 3'd0, 4'h3, 4'h4);
        pat_write(11'd3, 3'd7, 4'h6, 4'h0);
        pat_write(11'd4, 3'd0, 4'h1, 4'h0);
        pat_write(11'd5, 3'd0, 4'h2, 4'h0);
        pat_write(11'd6, 3'd0, 4'h5, 4'h0);
        pat_write(11'd7, 3'd0, 4'h7, 4'h0);

        // Sprite 0: basic 8x8.
        sat_write(0, 10'd20, 10'd10, 11'd1, 16'h0A00);

        // Sprite 1: hflip test.
        sat_write(1, 10'd20, 10'd30, 11'd1, 16'h1200);

        // Sprite 2: vflip test.
        sat_write(2, 10'd40, 10'd20, 11'd3, 16'h2300);

        // Sprite 3: 16x16 test using tile 4 top-left and tile 5 top-right.
        sat_write(3, 10'd20, 10'd50, 11'd4, 16'h3400);
        sat_write(3, 10'd20, 10'd50, 11'd4, 16'h4400);

        // Overlap/collision pair at same pixel.
        sat_write(4, 10'd20, 10'd70, 11'd6, 16'h0100);
        sat_write(5, 10'd20, 10'd70, 11'd7, 16'h8E00);

        // Keep these key entries deterministic for the 16x16 subtile check.
        dut.sat_tile[3] = 11'd4;
        dut.sat_attr[3] = 16'h4400;
        dut.pattern[15'h040] = 16'h0100;
        dut.pattern[15'h041] = 16'h0000;
        dut.pattern[15'h050] = 16'h0200;
        dut.pattern[15'h051] = 16'h0000;

        enable = 1'b1;

        // Basic sample.
        x = 10'd10;
        y = 10'd20;
        eval_line = 10'd20;
        @(posedge clk);
        expect_sample(4'hA, 4'h3, 1'b1, 1'b0, 1'b0, 1'b0, "base_sprite");

        // Horizontal flip should select right nibble at local x=0.
        x = 10'd30;
        y = 10'd20;
        @(posedge clk);
        expect_sample(4'h2, 4'h4, 1'b1, 1'b0, 1'b0, 1'b0, "hflip_sprite");

        // Vertical flip should select row 7 for local y=0.
        x = 10'd20;
        y = 10'd40;
        @(posedge clk);
        expect_sample(4'h3, 4'h6, 1'b1, 1'b0, 1'b0, 1'b0, "vflip_sprite");

        // 16x16 sprite visibility at origin pixel.
        x = 10'd50;
        y = 10'd20;
        @(posedge clk);
        expect_sample(4'h4, 4'h1, 1'b1, 1'b0, 1'b0, 1'b0, "size16_visible");

        // Collision and index-order priority selection.
        x = 10'd70;
        y = 10'd20;
        @(posedge clk);
        expect_sample(4'h1, 4'h5, 1'b1, 1'b0, 1'b1, 1'b0, "collision_select_first_sprite");

        // Force overflow: 17 sprites on eval line 100.
        for (i = 10; i < 27; i = i + 1)
            sat_write(i, 10'd100, 10'd100 + i, 11'd1, 16'h0100);
        for (i = 10; i < 27; i = i + 1) begin
            dut.sat_y[i] = 10'd100;
            dut.sat_attr[i] = 16'h0100;
        end

        x = 10'd0;
        y = 10'd0;
        eval_line = 10'd100;
        @(posedge clk);
        if (overflow !== 1'b1)
            $fatal(1, "Overflow flag did not assert with >16 sprites on line");

        // Disable renderer should clear all outputs.
        enable = 1'b0;
        @(posedge clk);
        expect_sample(4'h0, 4'h0, 1'b0, 1'b0, 1'b0, 1'b0, "disabled_outputs");

        $display("[PASS] tg16_sprite_renderer_tb");
        $finish;
    end
endmodule : tg16_sprite_renderer_tb
`default_nettype wire
