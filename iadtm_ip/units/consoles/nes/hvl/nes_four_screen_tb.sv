// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_four_screen_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic ppu_dat_wr = 1'b0;
    logic [13:0] ppu_adr = 14'h0000;
    logic [7:0] ppu_dat_out = 8'h00;

    always #5 clk = ~clk;

    nes_2c02_background #(.FOUR_SCREEN(1'b1)) four_screen (
        .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(1'b0), .i_dot(9'd0),
        .i_scanline(9'd0), .i_visible(1'b0), .i_ppu_ctrl(8'h00),
        .i_ppu_mask(8'h00), .i_scroll_x(8'h00), .i_scroll_y(8'h00),
        .i_mirror_mode(2'b00), .i_mapper1_active(1'b0), .i_chr_4k_mode(1'b0),
        .i_chr_bank0(5'd0), .i_chr_bank1(5'd0), .i_mapper3_chr_bank(5'd0),
        .i_mapper3_active(1'b0), .i_ppu_dat_wr(ppu_dat_wr), .i_ppu_adr(ppu_adr),
        .i_ppu_dat_out(ppu_dat_out), .i_oam_wr(1'b0), .i_oam_adr(8'h00),
        .i_oam_dat(8'h00)
    );

    nes_2c02_background #(.FOUR_SCREEN(1'b0)) mirrored (
        .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(1'b0), .i_dot(9'd0),
        .i_scanline(9'd0), .i_visible(1'b0), .i_ppu_ctrl(8'h00),
        .i_ppu_mask(8'h00), .i_scroll_x(8'h00), .i_scroll_y(8'h00),
        .i_mirror_mode(2'b00), .i_mapper1_active(1'b0), .i_chr_4k_mode(1'b0),
        .i_chr_bank0(5'd0), .i_chr_bank1(5'd0), .i_mapper3_chr_bank(5'd0),
        .i_mapper3_active(1'b0), .i_ppu_dat_wr(ppu_dat_wr), .i_ppu_adr(ppu_adr),
        .i_ppu_dat_out(ppu_dat_out), .i_oam_wr(1'b0), .i_oam_adr(8'h00),
        .i_oam_dat(8'h00)
    );

    nes_vga_bg_test #(.FOUR_SCREEN(1'b1)) hardware (
        .i_pix_clk(clk), .i_rst_n(rst_n), .i_ppu_ctrl(8'h00), .i_ppu_mask(8'h00),
        .i_cart_chr_bank0(5'd0), .i_cart_chr_bank1(5'd0),
        .i_cart_mirror_mode(2'b00), .i_cart_mapper1_active(1'b0),
        .i_cart_chr_4k_mode(1'b0), .i_cart_mapper3_chr_bank(5'd0),
        .i_cart_mapper3_active(1'b0), .i_cart_mapper4_active(1'b0),
        .i_cart_mapper4_chr_2k_mode(1'b0), .i_cart_mapper4_chr_bank0_2k(8'd0),
        .i_cart_mapper4_chr_bank1_2k(8'd0), .i_cart_mapper4_chr_bank2_1k(8'd0),
        .i_cart_mapper4_chr_bank3_1k(8'd0), .i_cart_mapper4_chr_bank4_1k(8'd0),
        .i_cart_mapper4_chr_bank5_1k(8'd0), .i_oam_adr(8'h00), .i_oam_dat(8'h00),
        .i_ppu_scroll_x(8'h00), .i_ppu_scroll_y(8'h00),
        .i_ppu_adr_hi({2'b00, ppu_adr[13:8]}), .i_ppu_adr_lo(ppu_adr[7:0]),
        .i_ppu_dat_out(ppu_dat_out), .i_ppu_dat_wr(ppu_dat_wr),
        .i_ppu_dat_rd(1'b0), .i_oam_wr(1'b0)
    );

    task automatic write_nametable(input logic [13:0] address, input logic [7:0] value);
        begin
            ppu_adr = address;
            ppu_dat_out = value;
            ppu_dat_wr = 1'b1;
            @(posedge clk);
            #1;
            ppu_dat_wr = 1'b0;
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        write_nametable(14'h2000, 8'h11);
        write_nametable(14'h2400, 8'h22);
        write_nametable(14'h2800, 8'h33);
        write_nametable(14'h2C00, 8'h44);

        if (four_screen.r_nametable[12'h000] !== 8'h11 ||
            four_screen.r_nametable[12'h400] !== 8'h22 ||
            four_screen.r_nametable[12'h800] !== 8'h33 ||
            four_screen.r_nametable[12'hC00] !== 8'h44)
            $fatal(1, "FAIL: four-screen nametable pages are not independent");

        if (hardware.r_nametable[12'h000] !== 8'h11 ||
            hardware.r_nametable[12'h400] !== 8'h22 ||
            hardware.r_nametable[12'h800] !== 8'h33 ||
            hardware.r_nametable[12'hC00] !== 8'h44)
            $fatal(1, "FAIL: hardware renderer four-screen pages are not independent");

        if (mirrored.r_nametable[11'h000] !== 8'h22 ||
            mirrored.r_nametable[11'h400] !== 8'h44)
            $fatal(1, "FAIL: ordinary horizontal mirroring regressed");

        $display("PASS: reference and hardware four-screen VRAM keep four independent pages");
        $finish;
    end
endmodule

`default_nettype wire
