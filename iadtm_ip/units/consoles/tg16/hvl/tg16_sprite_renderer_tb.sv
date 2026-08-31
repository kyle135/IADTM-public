`timescale 1ns/1ps
`default_nettype none
module tg16_sprite_renderer_tb;
    localparam integer SLOT_COUNT = 16;

    logic enable;
    logic [9:0] x;
    logic [SLOT_COUNT-1:0] slot_valid;
    logic [9:0] slot_x [0:SLOT_COUNT-1];
    logic slot_wide [0:SLOT_COUNT-1];
    logic [3:0] slot_palette [0:SLOT_COUNT-1];
    logic slot_priority [0:SLOT_COUNT-1];
    logic [3:0] slot_pixel [0:SLOT_COUNT-1][0:3];
    wire [3:0] palette;
    wire [3:0] pixel;
    wire opaque;
    wire pri_out;
    wire collision;

    tg16_sprite_renderer #(.SLOT_COUNT(SLOT_COUNT)) dut (
        .i_enable(enable),
        .i_x(x),
        .i_slot_valid(slot_valid),
        .i_slot_x(slot_x),
        .i_slot_wide(slot_wide),
        .i_slot_palette(slot_palette),
        .i_slot_priority(slot_priority),
        .i_slot_pixel(slot_pixel),
        .o_palette(palette),
        .o_pixel(pixel),
        .o_opaque(opaque),
        .o_priority(pri_out),
        .o_collision(collision)
    );

    // Loads one slot's pre-resolved per-scanline cache -- this is the data a
    // real raster sequencer would have already fetched from VRAM (SAT entry
    // + this line's pattern words) and flip-resolved before the pixel sweep
    // begins. groups[0..3] are screen-left-to-right 4-column pixel values;
    // for hflip the caller (here, the test) must present them already
    // mirrored, exactly as the raster sequencer will.
    task automatic load_slot(
        input integer idx,
        input [9:0] sx,
        input logic wide,
        input [3:0] pal,
        input logic pri,
        input [3:0] g0, input [3:0] g1, input [3:0] g2, input [3:0] g3
    );
        begin
            slot_valid[idx] = 1'b1;
            slot_x[idx] = sx;
            slot_wide[idx] = wide;
            slot_palette[idx] = pal;
            slot_priority[idx] = pri;
            slot_pixel[idx][0] = g0;
            slot_pixel[idx][1] = g1;
            slot_pixel[idx][2] = g2;
            slot_pixel[idx][3] = g3;
        end
    endtask

    task automatic expect_sample(
        input [3:0] exp_pal,
        input [3:0] exp_pix,
        input logic exp_op,
        input logic exp_pri,
        input logic exp_col,
        input string tag
    );
        begin
            #1;
            if (palette !== exp_pal || pixel !== exp_pix || opaque !== exp_op ||
                pri_out !== exp_pri || collision !== exp_col)
                $fatal(1,
                    "%s exp(pal=%1h pix=%1h op=%0d pri=%0d col=%0d) got(pal=%1h pix=%1h op=%0d pri=%0d col=%0d)",
                    tag, exp_pal, exp_pix, exp_op, exp_pri, exp_col,
                    palette, pixel, opaque, pri_out, collision);
        end
    endtask

    integer i;

    initial begin
        enable = 1'b0;
        x = 10'd0;
        slot_valid = '0;
        for (i = 0; i < SLOT_COUNT; i = i + 1) begin
            slot_x[i] = 10'd0;
            slot_wide[i] = 1'b0;
            slot_palette[i] = 4'h0;
            slot_priority[i] = 1'b0;
            slot_pixel[i][0] = 4'h0;
            slot_pixel[i][1] = 4'h0;
            slot_pixel[i][2] = 4'h0;
            slot_pixel[i][3] = 4'h0;
        end

        // Sprite 0: basic 8x8 at x=10, palette 0xA, row groups {left=3,right=4}.
        load_slot(0, 10'd10, 1'b0, 4'hA, 1'b0, 4'h3, 4'h4, 4'h0, 4'h0);

        // Sprite 1: hflip 8x8 at x=30, palette 0x2. Source row was
        // {left=3,right=4}; hflip mirrors it so the screen-left group is the
        // source's right half.
        load_slot(1, 10'd30, 1'b0, 4'h2, 1'b0, 4'h4, 4'h3, 4'h0, 4'h0);

        // Sprite 2: vflip 8x8 at x=20, palette 0x3. Row selection (vflip)
        // already resolved upstream; this slot's groups are row 7's data.
        load_slot(2, 10'd20, 1'b0, 4'h3, 1'b0, 4'h6, 4'h0, 4'h0, 4'h0);

        // Sprite 3: 16x16 at x=50, palette 0x4, spanning tiles 4 (left) and
        // 5 (right), 4 groups covering columns 0-3,4-7,8-11,12-15.
        load_slot(3, 10'd50, 1'b1, 4'h4, 1'b0, 4'h1, 4'h0, 4'h2, 4'h0);

        // Sprites 4 & 5 overlap at x=70: sprite 4 (lower slot index, matching
        // lower SAT index / higher priority) must win the collision.
        load_slot(4, 10'd70, 1'b0, 4'h1, 1'b0, 4'h5, 4'h0, 4'h0, 4'h0);
        load_slot(5, 10'd70, 1'b0, 4'hE, 1'b1, 4'h7, 4'h0, 4'h0, 4'h0);

        enable = 1'b1;

        x = 10'd10;
        expect_sample(4'hA, 4'h3, 1'b1, 1'b0, 1'b0, "base_sprite");

        x = 10'd30;
        expect_sample(4'h2, 4'h4, 1'b1, 1'b0, 1'b0, "hflip_sprite");

        x = 10'd20;
        expect_sample(4'h3, 4'h6, 1'b1, 1'b0, 1'b0, "vflip_sprite");

        x = 10'd50;
        expect_sample(4'h4, 4'h1, 1'b1, 1'b0, 1'b0, "size16_visible");

        x = 10'd70;
        expect_sample(4'h1, 4'h5, 1'b1, 1'b0, 1'b1, "collision_select_first_sprite");

        // Disable renderer should clear all outputs.
        enable = 1'b0;
        expect_sample(4'h0, 4'h0, 1'b0, 1'b0, 1'b0, "disabled_outputs");

        $display("[PASS] tg16_sprite_renderer_tb");
        $finish;
    end
endmodule : tg16_sprite_renderer_tb
`default_nettype wire
