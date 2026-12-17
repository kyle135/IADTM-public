// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_2c02_reference_tb;
    logic clk;
    logic rst_n;
    logic rendering_enabled;
    logic [7:0] ppu_ctrl, ppu_mask, scroll_x, scroll_y;
    logic [1:0] mirror_mode;
    logic mapper1_active, chr_4k_mode;
    logic [4:0] chr_bank0, chr_bank1;
    logic ppu_dat_wr, oam_wr;
    logic [13:0] ppu_adr;
    logic [7:0] ppu_dat_out, oam_adr, oam_dat, read_x, read_y;
    wire [23:0] read_rgb;
    wire frame_ready;
    wire [8:0] dot, scanline;
    wire vblank, sprite0_hit, sprite_overflow;

    nes_2c02_reference #(.CHR_STORAGE_BANKS(4)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rendering_enabled(rendering_enabled),
        .i_ppu_ctrl(ppu_ctrl), .i_ppu_mask(ppu_mask), .i_scroll_x(scroll_x),
        .i_scroll_y(scroll_y), .i_mirror_mode(mirror_mode),
        .i_mapper1_active(mapper1_active), .i_chr_4k_mode(chr_4k_mode),
        .i_chr_bank0(chr_bank0), .i_chr_bank1(chr_bank1),
        .i_ppu_dat_wr(ppu_dat_wr), .i_ppu_adr(ppu_adr),
        .i_ppu_dat_out(ppu_dat_out), .i_oam_wr(oam_wr), .i_oam_adr(oam_adr),
        .i_oam_dat(oam_dat), .i_read_x(read_x), .i_read_y(read_y),
        .o_read_rgb(read_rgb), .o_frame_ready(frame_ready), .o_dot(dot),
        .o_scanline(scanline), .o_vblank(vblank),
        .o_sprite0_hit(sprite0_hit), .o_sprite_overflow(sprite_overflow)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 1'b0;
        rendering_enabled = 1'b1;
        ppu_ctrl = 8'h00;
        ppu_mask = 8'h08;
        scroll_x = 0; scroll_y = 0; mirror_mode = 0;
        mapper1_active = 1'b1; chr_4k_mode = 1'b1;
        chr_bank0 = 0; chr_bank1 = 2;
        ppu_dat_wr = 0; ppu_adr = 0; ppu_dat_out = 0;
        oam_wr = 0; oam_adr = 0; oam_dat = 0;
        read_x = 0; read_y = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        dut.u_background.r_nametable[0] = 8'd1;
        // CHR byte 0x2010: bit 3 clear, so the low plane at 0x2010 without bit 3.
        dut.u_background.r_chr_lo[16'h1010] = 8'h80;
        dut.u_background.r_palette[0] = 6'h20;
        repeat (341 * 240) @(posedge clk);
        #1;
        if (!frame_ready || read_rgb !== 24'hFFFFFF)
            $fatal(1, "FAIL: native reference frame ready=%0d rgb=%06h", frame_ready, read_rgb);
        $display("PASS: nes_2c02_reference native raster composition checks");
        $finish;
    end
endmodule
`default_nettype wire