// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper4_chr_tb;
    logic pix_clk;
    logic rst_n;
    logic chr_mode;
    logic [13:0] ppu_adr;
    wire [7:0] ppu_data_in;

    localparam logic [7:0] R0 = 8'h80;
    localparam logic [7:0] R1 = 8'hA0;
    localparam logic [7:0] R2 = 8'hC1;
    localparam logic [7:0] R3 = 8'hC2;
    localparam logic [7:0] R4 = 8'hD1;
    localparam logic [7:0] R5 = 8'hE1;
    localparam logic [9:0] BANK_OFFSET = 10'h155;

    nes_vga_bg_test #(.CHR_STORAGE_BANKS(32)) dut (
        .i_pix_clk(pix_clk),
        .i_rst_n(rst_n),
        .i_ppu_ctrl(8'h00),
        .i_ppu_mask(8'h00),
        .i_cart_chr_bank0(5'd0),
        .i_cart_chr_bank1(5'd0),
        .i_cart_mirror_mode(2'b00),
        .i_cart_mapper1_active(1'b0),
        .i_cart_chr_4k_mode(1'b0),
        .i_cart_mapper3_chr_bank(5'd0),
        .i_cart_mapper3_active(1'b0),
        .i_cart_mapper4_active(1'b1),
        .i_cart_mapper4_chr_2k_mode(chr_mode),
        .i_cart_mapper4_chr_bank0_2k(R0),
        .i_cart_mapper4_chr_bank1_2k(R1),
        .i_cart_mapper4_chr_bank2_1k(R2),
        .i_cart_mapper4_chr_bank3_1k(R3),
        .i_cart_mapper4_chr_bank4_1k(R4),
        .i_cart_mapper4_chr_bank5_1k(R5),
        .i_oam_adr(8'h00),
        .i_oam_dat(8'h00),
        .i_ppu_scroll_x(8'h00),
        .i_ppu_scroll_y(8'h00),
        .i_ppu_adr_hi({2'b00, ppu_adr[13:8]}),
        .i_ppu_adr_lo(ppu_adr[7:0]),
        .i_ppu_dat_out(8'h00),
        .i_ppu_dat_wr(1'b0),
        .i_ppu_dat_rd(1'b0),
        .i_oam_wr(1'b0),
        .o_ppu_dat_in(ppu_data_in),
        .o_ppu_dat_underlay(),
        .o_ppu_vblank(),
        .o_hsync(),
        .o_vsync(),
        .o_r(),
        .o_g(),
        .o_b(),
        .o_sprite0_hit(),
        .o_sprite_overflow()
    );

    initial pix_clk = 1'b0;
    always #5 pix_clk = ~pix_clk;

    task automatic check_slot(
        input logic [2:0] slot,
        input logic [7:0] expected_bank
    );
        begin
            ppu_adr = {1'b0, slot, BANK_OFFSET};
            #1;
            if (dut.w_chr_cpu_adr !== {expected_bank, BANK_OFFSET})
                $fatal(1, "FAIL: mode=%0d slot=%0d address=%05h expected=%05h",
                       chr_mode, slot, dut.w_chr_cpu_adr, {expected_bank, BANK_OFFSET});
            if (ppu_data_in !== expected_bank)
                $fatal(1, "FAIL: mode=%0d slot=%0d data=%02h expected=%02h",
                       chr_mode, slot, ppu_data_in, expected_bank);
        end
    endtask

    initial begin
        rst_n = 1'b0;
        chr_mode = 1'b0;
        ppu_adr = 14'h0000;

        dut.r_chr[{R0, BANK_OFFSET}] = R0;
        dut.r_chr[{R0 + 8'd1, BANK_OFFSET}] = R0 + 8'd1;
        dut.r_chr[{R1, BANK_OFFSET}] = R1;
        dut.r_chr[{R1 + 8'd1, BANK_OFFSET}] = R1 + 8'd1;
        dut.r_chr[{R2, BANK_OFFSET}] = R2;
        dut.r_chr[{R3, BANK_OFFSET}] = R3;
        dut.r_chr[{R4, BANK_OFFSET}] = R4;
        dut.r_chr[{R5, BANK_OFFSET}] = R5;

        check_slot(3'd0, R0);
        check_slot(3'd1, R0 + 8'd1);
        check_slot(3'd2, R1);
        check_slot(3'd3, R1 + 8'd1);
        check_slot(3'd4, R2);
        check_slot(3'd5, R3);
        check_slot(3'd6, R4);
        check_slot(3'd7, R5);

        chr_mode = 1'b1;
        check_slot(3'd0, R2);
        check_slot(3'd1, R3);
        check_slot(3'd2, R4);
        check_slot(3'd3, R5);
        check_slot(3'd4, R0);
        check_slot(3'd5, R0 + 8'd1);
        check_slot(3'd6, R1);
        check_slot(3'd7, R1 + 8'd1);

        $display("PASS: MMC3 renderer consumes all six CHR registers in both modes");
        $finish;
    end
endmodule

`default_nettype wire
