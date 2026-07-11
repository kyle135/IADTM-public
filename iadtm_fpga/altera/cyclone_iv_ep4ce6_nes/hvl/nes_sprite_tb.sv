`timescale 1ns/1ps
`default_nettype none

module nes_sprite_tb;
    logic pix_clk;
    logic rstn;
    logic [7:0] ppu_ctrl;
    logic [7:0] ppu_mask;
    logic [7:0] ppu_scroll_x;
    logic [7:0] ppu_scroll_y;
    logic [7:0] ppu_addr_hi;
    logic [7:0] ppu_addr_lo;
    logic [7:0] ppu_data_out;
    logic ppu_data_wr;
    logic [7:0] oam_addr;
    logic [7:0] oam_data;
    logic oam_wr;
    logic [7:0] ppu_data_in;
    logic [7:0] ppu_data_underlay;
    logic hsync;
    logic vsync;
    logic [7:0] r;
    logic [7:0] g;
    logic [7:0] b;
    logic ppu_vblank;
    logic sprite0_hit;
    logic sprite_overflow;
    bit seen_hit;

    nes_vga_bg_test dut (
        .i_pix_clk(pix_clk),
        .i_rstn(rstn),
        .i_ppu_ctrl(ppu_ctrl),
        .i_ppu_mask(ppu_mask),
        .i_ppu_scroll_x(ppu_scroll_x),
        .i_ppu_scroll_y(ppu_scroll_y),
        .i_ppu_addr_hi(ppu_addr_hi),
        .i_ppu_addr_lo(ppu_addr_lo),
        .i_ppu_data_out(ppu_data_out),
        .i_ppu_data_wr(ppu_data_wr),
        .i_oam_addr(oam_addr),
        .i_oam_data(oam_data),
        .i_oam_wr(oam_wr),
        .o_ppu_data_in(ppu_data_in),
        .o_ppu_data_underlay(ppu_data_underlay),
        .o_hsync(hsync),
        .o_vsync(vsync),
        .o_r(r),
        .o_g(g),
        .o_b(b),
        .o_ppu_vblank(ppu_vblank),
        .o_sprite0_hit(sprite0_hit),
        .o_sprite_overflow(sprite_overflow)
    );

    initial pix_clk = 1'b0;
    always #5 pix_clk = ~pix_clk;

    task automatic check_eq8(input logic [7:0] got, input logic [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
            end
        end
    endtask

    task automatic oam_write(input logic [7:0] addr, input logic [7:0] data);
        begin
            oam_addr = addr;
            oam_data = data;
            oam_wr   = 1'b1;
            @(posedge pix_clk);
            #1;
            oam_wr   = 1'b0;
        end
    endtask

    task automatic seed_background;
        begin
            ppu_ctrl = 8'h10;
            ppu_mask = 8'h18;

            // Make the top-left background pixel opaque and bright so sprite priority can be tested.
            ppu_addr_hi = 8'h20;
            ppu_addr_lo = 8'h00;
            ppu_data_out = 8'h01;
            ppu_data_wr = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_data_wr = 1'b0;

            ppu_addr_hi = 8'h20;
            ppu_addr_lo = 8'h3C;
            ppu_data_out = 8'h00;
            ppu_data_wr = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_data_wr = 1'b0;
        end
    endtask

    task automatic wait_visible_pixel(input int cycles);
        begin
            repeat (cycles) @(posedge pix_clk);
            #1;
        end
    endtask

    task automatic wait_for_hit(input int max_cycles, output bit seen_hit);
        begin
            seen_hit = 1'b0;
            for (int step = 0; step < max_cycles; step = step + 1) begin
                @(posedge pix_clk);
                #1;
                if (sprite0_hit) begin
                    seen_hit = 1'b1;
                    break;
                end
            end
        end
    endtask

    initial begin
        rstn = 1'b0;
        ppu_ctrl = 8'h00;
        ppu_mask = 8'h10;
        ppu_scroll_x = 8'h00;
        ppu_scroll_y = 8'h00;
        ppu_addr_hi = 8'h00;
        ppu_addr_lo = 8'h00;
        ppu_data_out = 8'h00;
        ppu_data_wr = 1'b0;
        oam_addr = 8'h00;
        oam_data = 8'h00;
        oam_wr = 1'b0;

        repeat (3) @(posedge pix_clk);
        rstn = 1'b1;
        @(posedge pix_clk);
        #1;

        seed_background();

        // Sprite 0 at NES pixel coordinates (0,0), forced behind the opaque background.
        oam_write(8'h00, 8'h00); // Y
        oam_write(8'h01, 8'h01); // Tile index non-zero enables the staged sprite
        oam_write(8'h02, 8'h20); // Behind background, still visible only on transparent BG
        oam_write(8'h03, 8'h00); // X

        // Let the raster reach the visible NES window, then sweep the sprite box.
        wait_visible_pixel(70);
        wait_for_hit(16, seen_hit);

        check_eq8(seen_hit ? 8'h01 : 8'h00, 8'h01, "sprite 0 hit asserted while sprite 0 overlaps the background");
        check_eq8(r, 8'hFF, "sprite pixel red channel at a visible sprite position");
        check_eq8(g, 8'h40, "sprite pixel green channel at a visible sprite position");
        check_eq8(b, 8'h40, "sprite pixel blue channel at a visible sprite position");

        // Put nine sprites on the same scanline to force an overflow indication.
        for (int idx = 0; idx < 9; idx = idx + 1) begin
            oam_write(idx * 4 + 0, 8'h00);
            oam_write(idx * 4 + 1, 8'h01);
            oam_write(idx * 4 + 2, 8'h00);
            oam_write(idx * 4 + 3, idx[7:0]);
        end

        wait_visible_pixel(1);
        check_eq8(sprite_overflow, 8'h01, "sprite overflow asserted with more than eight sprites on a scanline");

        $display("PASS: nes_sprite level g checks");
        $finish;
    end

endmodule
