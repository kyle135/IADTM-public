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
        .o_ppu_vblank(ppu_vblank)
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

        // Sprite 0 at NES pixel coordinates (0,0), solid overlay enabled by tile!=0.
        oam_write(8'h00, 8'h00); // Y
        oam_write(8'h01, 8'h01); // Tile index non-zero enables the staged sprite
        oam_write(8'h02, 8'h00); // Attr selects the bright red branch
        oam_write(8'h03, 8'h00); // X

        // Walk to the first visible NES pixel inside the sprite box.
        repeat (65) @(posedge pix_clk);
        #1;

        check_eq8(r, 8'hFF, "sprite pixel red channel at visible sprite position");
        check_eq8(g, 8'h40, "sprite pixel green channel at visible sprite position");
        check_eq8(b, 8'h40, "sprite pixel blue channel at visible sprite position");

        $display("PASS: nes_sprite staged visibility checks");
        $finish;
    end

endmodule
