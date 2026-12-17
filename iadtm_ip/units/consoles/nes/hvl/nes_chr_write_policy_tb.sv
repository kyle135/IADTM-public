// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// The bench reads the NES_CHR_ROM_HAS_DATA macro itself. Questa compiles each file as its own unit,
// so the macro from nes_vga_bg_test.sv's include does not reach this file there.
`ifndef NES_CHR_ROM_HAS_DATA
`include "nes_chr_rom_data.svh"
`endif

module nes_chr_write_policy_tb;

    logic        pix_clk;
    logic        rst_n;
    logic [7:0]  ppu_ctrl;
    logic [7:0]  ppu_mask;
    logic [7:0]  oam_addr;
    logic [7:0]  oam_data;
    logic [7:0]  ppu_scroll_x;
    logic [7:0]  ppu_scroll_y;
    logic [7:0]  ppu_addr_hi;
    logic [7:0]  ppu_addr_lo;
    logic [7:0]  ppu_data_out;
    logic        ppu_data_wr;
    logic        oam_wr;

    wire [7:0] ppu_data_in;
    wire [7:0] ppu_data_underlay;
    wire       hsync;
    wire       vsync;
    wire [7:0] vga_r;
    wire [7:0] vga_g;
    wire [7:0] vga_b;
    wire       ppu_vblank;
    wire       sprite0_hit;
    wire       sprite_overflow;

    nes_vga_bg_test dut (
        .i_pix_clk          (pix_clk),
        .i_rst_n            (rst_n),
        .i_ppu_ctrl         (ppu_ctrl),
        .i_ppu_mask         (ppu_mask),
        .i_cart_chr_bank0   (5'd0),
        .i_cart_chr_bank1   (5'd0),
        .i_cart_mirror_mode (2'b0),
        .i_cart_mapper1_active(1'b0),
        .i_cart_chr_4k_mode (1'b0),
        .i_oam_adr          (oam_addr),
        .i_oam_dat          (oam_data),
        .i_ppu_scroll_x     (ppu_scroll_x),
        .i_ppu_scroll_y     (ppu_scroll_y),
        .i_ppu_adr_hi       (ppu_addr_hi),
        .i_ppu_adr_lo       (ppu_addr_lo),
        .i_ppu_dat_out      (ppu_data_out),
        .i_ppu_dat_wr       (ppu_data_wr),
        .i_ppu_dat_rd       (1'b0),
        .i_oam_wr           (oam_wr),
        .o_ppu_dat_in       (ppu_data_in),
        .o_ppu_dat_underlay (ppu_data_underlay),
        .o_hsync            (hsync),
        .o_vsync            (vsync),
        .o_r                (vga_r),
        .o_g                (vga_g),
        .o_b                (vga_b),
        .o_ppu_vblank       (ppu_vblank),
        .o_sprite0_hit      (sprite0_hit),
        .o_sprite_overflow  (sprite_overflow)
    );

    initial pix_clk = 1'b0;
    always #5 pix_clk = ~pix_clk;

    initial begin
        rst_n = 1'b0;
        ppu_ctrl = 8'h00;
        ppu_mask = 8'h00;
        oam_addr = 8'h00;
        oam_data = 8'h00;
        ppu_scroll_x = 8'h00;
        ppu_scroll_y = 8'h00;
        ppu_addr_hi = 8'h00;
        ppu_addr_lo = 8'h00;
        ppu_data_out = 8'h00;
        ppu_data_wr = 1'b0;
        oam_wr = 1'b0;

        repeat (4) @(posedge pix_clk);
        rst_n = 1'b1;
        repeat (2) @(posedge pix_clk);

        dut.r_chr[13'h0123] = 8'h3C;
        ppu_addr_hi = 8'h01;
        ppu_addr_lo = 8'h23;
        ppu_data_out = 8'hA5;
        ppu_data_wr = 1'b1;
        @(posedge pix_clk);
        #1;
        ppu_data_wr = 1'b0;

        if (`NES_CHR_ROM_HAS_DATA) begin
            if (dut.r_chr[13'h0123] !== 8'h3C)
                $fatal(1, "FAIL: CHR ROM write changed pattern byte to %02h", dut.r_chr[13'h0123]);
        end else begin
            if (dut.r_chr[13'h0123] !== 8'hA5)
                $fatal(1, "FAIL: CHR RAM write did not update pattern byte, got %02h", dut.r_chr[13'h0123]);
        end

        $display("PASS: nes_chr_write_policy_tb");
        $finish;
    end

endmodule

`default_nettype wire