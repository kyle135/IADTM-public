`timescale 1ns/1ps
`default_nettype none

module nes_sprite_tb;
    logic pix_clk;
    logic rst_n;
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

    nes_vga_bg_test dut (
        .i_pix_clk(pix_clk),
        .i_rst_n(rst_n),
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
            ppu_ctrl = 8'h00;
            ppu_mask = 8'h1E;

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

    task automatic wait_for_raster(input int v_line, input int h_pixel);
        begin
            while ((dut.r_v != v_line) || (dut.r_h != h_pixel)) begin
                @(posedge pix_clk);
                #1;
            end
        end
    endtask

    task automatic ppu_write(input logic [13:0] addr, input logic [7:0] data);
        begin
            ppu_addr_hi  = {2'b00, addr[13:8]};
            ppu_addr_lo  = addr[7:0];
            ppu_data_out = data;
            ppu_data_wr  = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_data_wr = 1'b0;
        end
    endtask

    initial begin
        rst_n = 1'b0;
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
        rst_n = 1'b1;
        @(posedge pix_clk);
        #1;

        seed_background();

        // Background tile 1 is opaque. Sprite tile 2 has pixel 1 at its left
        // edge and pixel 2 at its right edge, with transparent pixels between.
        ppu_write(14'h0010, 8'hFF);
        ppu_write(14'h0018, 8'h00);
        ppu_write(14'h0020, 8'b10000000);
        ppu_write(14'h0028, 8'b00000001);

        // OAM Y is one less than the first rendered scanline.
        oam_write(8'h00, 8'h00); // Y
        oam_write(8'h01, 8'h02); // Tile index
        oam_write(8'h02, 8'h20); // Behind background
        oam_write(8'h03, 8'h00); // X

        wait_for_raster(2, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "sprite fetch uses CHR pattern pixel");
        check_eq8({7'b0, dut.w_sprite_behind_bg}, 8'h01, "sprite priority attribute is retained");
        check_eq8(sprite0_hit ? 8'h01 : 8'h00, 8'h01, "opaque sprite 0 pixel overlaps opaque background");

        wait_for_raster(2, 66);
        check_eq8(sprite0_hit ? 8'h01 : 8'h00, 8'h00, "transparent sprite pixel does not assert sprite 0 hit");
        check_eq8({7'b0, dut.w_sprite_visible}, 8'h00, "transparent sprite pixel is not rendered");

        // Horizontal flip makes the right-edge pixel become the first pixel.
        oam_write(8'h00, 8'h01);
        oam_write(8'h02, 8'h40);
        wait_for_raster(4, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "horizontal flip reverses sprite pattern selection");

        // Lower OAM index wins when opaque sprite pixels overlap.
        oam_write(8'h00, 8'h02);
        oam_write(8'h02, 8'h00);
        oam_write(8'h04, 8'h02);
        oam_write(8'h05, 8'h02);
        oam_write(8'h06, 8'h40);
        oam_write(8'h07, 8'h00);
        wait_for_raster(6, 64);
        check_eq8({2'b0, dut.w_sprite_index}, 8'h00, "lower OAM index has sprite priority");

        // Put nine sprites on the same scanline to force an overflow indication.
        for (int idx = 0; idx < 9; idx = idx + 1) begin
            oam_write(idx * 4 + 0, 8'h03);
            oam_write(idx * 4 + 1, 8'h02);
            oam_write(idx * 4 + 2, 8'h00);
            oam_write(idx * 4 + 3, (idx == 8) ? 8'd20 : 8'd0);
        end

        wait_for_raster(8, 64);
        check_eq8(sprite_overflow, 8'h01, "sprite overflow asserted with more than eight sprites on a scanline");
        wait_for_raster(8, 104);
        check_eq8({7'b0, dut.w_sprite_visible}, 8'h00, "ninth sprite is excluded from rendering");

        // In 8x16 mode tile bit 0 selects the pattern table, and vertical flip
        // selects row 15 at the sprite's top edge.
        for (int idx = 1; idx < 9; idx = idx + 1)
            oam_write(idx * 4 + 0, 8'hFF);
        ppu_ctrl = 8'h20;
        ppu_write(14'h1030, 8'h80);
        ppu_write(14'h1038, 8'h00);
        ppu_write(14'h1037, 8'h00);
        ppu_write(14'h103F, 8'h80);
        oam_write(8'h00, 8'h04);
        oam_write(8'h01, 8'h03);
        oam_write(8'h02, 8'h80);
        oam_write(8'h03, 8'h00);
        wait_for_raster(10, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 vertical flip selects banked row 15");

        $display("PASS: nes_sprite Level K checks");
        $finish;
    end

endmodule
