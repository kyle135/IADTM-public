// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
`include "nes_chr_rom_data.svh"

module nes_2c02_background_tb;
    logic clk;
    logic rst_n;
    logic ppu_tick;
    wire [8:0] dot;
    wire [8:0] scanline;
    wire visible;
    logic [8:0] dot_d1, dot_d2;
    logic [8:0] scanline_d1, scanline_d2;
    logic [17:0] chr_address_d1;
    logic [7:0] ppu_ctrl;
    logic [7:0] ppu_mask;
    logic [7:0] scroll_x;
    logic [7:0] scroll_y;
    logic [1:0] mirror_mode;
    logic mapper1_active;
    logic chr_4k_mode;
    logic [4:0] chr_bank0;
    logic [4:0] chr_bank1;
    logic [4:0] mapper3_chr_bank;
    logic mapper3_active;
    logic ppu_dat_wr;
    logic [13:0] ppu_adr;
    logic [7:0] ppu_dat_out;
    wire pixel_valid;
    wire [7:0] pixel_x;
    wire [7:0] pixel_y;
    wire [23:0] pixel_rgb;
    wire sprite0_hit;
    wire sprite_overflow;

    // The renderer reads its memories synchronously and prepares each scanline's
    // sprites during the scanline before, so it is exercised on a free-running
    // raster rather than at forced positions.
    /* verilator lint_off PINMISSING */
    nes_2c02_timing timing (
        .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(ppu_tick),
        .i_rendering_enabled(1'b0), .i_pattern_table_high(1'b0),
        .o_dot(dot), .o_scanline(scanline), .o_visible(visible)
    );
    /* verilator lint_on PINMISSING */

    nes_2c02_background #(.CHR_STORAGE_BANKS(4)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ppu_tick(ppu_tick),
        .i_dot(dot), .i_scanline(scanline), .i_visible(visible),
        .i_ppu_ctrl(ppu_ctrl), .i_ppu_mask(ppu_mask),
        .i_scroll_x(scroll_x), .i_scroll_y(scroll_y),
        .i_mirror_mode(mirror_mode), .i_mapper1_active(mapper1_active),
        .i_chr_4k_mode(chr_4k_mode), .i_chr_bank0(chr_bank0),
        .i_chr_bank1(chr_bank1), .i_mapper3_chr_bank(mapper3_chr_bank),
        .i_mapper3_active(mapper3_active), .i_ppu_dat_wr(ppu_dat_wr),
        .i_ppu_adr(ppu_adr), .i_ppu_dat_out(ppu_dat_out),
        .o_pixel_valid(pixel_valid), .o_pixel_x(pixel_x),
        .o_pixel_y(pixel_y), .o_pixel_rgb(pixel_rgb),
        .o_sprite0_hit(sprite0_hit), .o_sprite_overflow(sprite_overflow)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // The outputs are two clocks behind the raster position.
    always_ff @(posedge clk) begin
        dot_d1 <= dot;
        dot_d2 <= dot_d1;
        scanline_d1 <= scanline;
        scanline_d2 <= scanline_d1;
        chr_address_d1 <= dut.w_chr_address;
    end

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] x=%0d y=%0d rgb=%06h", message,
                   pixel_x, pixel_y, pixel_rgb);
    endtask

    // The pattern storage is split by bit plane (address bit 3).
    task automatic chr_poke(input logic [16:0] address, input logic [7:0] data);
        if (address[3])
            dut.r_chr_hi[{address[16:4], address[2:0]}] = data;
        else
            dut.r_chr_lo[{address[16:4], address[2:0]}] = data;
    endtask

    task automatic clock_pixel;
      @(posedge clk);
      #1;
    endtask

    // Wait until the outputs are those of the given raster position.
    task automatic goto_output(input logic [8:0] at_scanline, input logic [8:0] at_dot);
        do @(negedge clk);
        while (!((scanline_d2 == at_scanline) && (dot_d2 == at_dot)));
    endtask

    // Let the current scene reach the sprites of the next frame: they are
    // prepared one scanline ahead, starting on the pre-render line.
    task automatic next_frame;
        do @(negedge clk);
        while (!((scanline == 9'd260) && (dot == 9'd0)));
    endtask

    initial begin
        rst_n = 1'b0;
        ppu_tick = 1'b0;
        ppu_ctrl = 0; ppu_mask = 8'h0A;
        scroll_x = 0; scroll_y = 0;
        mirror_mode = 0; mapper1_active = 1; chr_4k_mode = 1;
        chr_bank0 = 0; chr_bank1 = 2;
        mapper3_chr_bank = 0; mapper3_active = 0;
        ppu_dat_wr = 0; ppu_adr = 0; ppu_dat_out = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        ppu_tick = 1'b1;

        // The pattern storage starts with the cartridge's CHR ROM (zero without
        // one), split by bit plane. Rebuild the ROM from the same init file and
        // compare every byte, then clear the storage for the directed checks.
        begin : CHR_ROM_CHECK
            logic [7:0] r_chr [0:(32 * 8192) - 1];
            int bytes;
            int nonzero;
            bytes = 2 * $size(dut.r_chr_lo);
            nonzero = 0;
            for (int address = 0; address < 32 * 8192; address++)
                r_chr[address] = 8'h00;
            if (`NES_CHR_ROM_HAS_DATA) begin
                `include `NES_CHR_ROM_INIT_FILE
            end
            for (int address = 0; address < bytes; address++) begin
                logic [7:0] stored;
                stored = address[3] ? dut.r_chr_hi[((address >> 4) << 3) + (address & 7)] :
                                      dut.r_chr_lo[((address >> 4) << 3) + (address & 7)];
                if (stored !== r_chr[address])
                    $fatal(1, "FAIL [CHR ROM load] byte %05h is %02h, ROM has %02h",
                           address, stored, r_chr[address]);
                if (r_chr[address] != 8'h00)
                    nonzero++;
            end
            $display("CHR storage matches the cartridge CHR ROM: %0d bytes, %0d nonzero", bytes, nonzero);
            for (int index = 0; index < $size(dut.r_chr_lo); index++) begin
                dut.r_chr_lo[index] = 8'h00;
                dut.r_chr_hi[index] = 8'h00;
            end
        end

        dut.r_nametable[0] = 8'd1;
        dut.r_nametable[12'h3C0] = 8'h00;
        chr_poke(17'h00010, 8'h80);
        chr_poke(17'h00011, 8'hC0);
        dut.r_palette[0] = 6'h20;
        dut.r_palette[1] = 6'h20;   // pixel 0 is the tile's opaque column 0 (dot 1 draws x = 0)
        dut.r_oam[0] = 8'hFF;
        dut.r_oam[1] = 8'h00;
        dut.r_oam[2] = 8'h00;
        dut.r_oam[3] = 8'h00;
        next_frame();
        goto_output(9'd0, 9'd1);
        check(pixel_valid && pixel_x == 0 && pixel_y == 0,
              "native raster emits pixel zero");
          check(dut.w_attribute_address == 12'h3C0,
            "attribute fetch starts at 0x3C0 within the nametable page");
        check(pixel_rgb == 24'hFFFFFF, "CHR and palette produce native RGB");

          dut.r_palette[1] = 6'h21;
          ppu_mask = 8'h0B;
          next_frame();
          goto_output(9'd0, 9'd1);
          check(pixel_rgb == 24'hFFFFFF,
              "PPUMASK grayscale reduces the palette index to its base color");

          chr_poke(17'h00000, 8'h80);
          chr_poke(17'h00008, 8'h00);
          dut.r_palette[17] = 6'h21;
          dut.r_oam[0] = 8'h00;
          dut.r_oam[1] = 8'h00;
          dut.r_oam[2] = 8'h00;
          dut.r_oam[3] = 8'h00;
          ppu_mask = 8'h1E;
          next_frame();
          goto_output(9'd1, 9'd1);
        check(pixel_rgb == 24'h3FBFFF && sprite0_hit,
              "native sprite pixel and sprite-0 hit compose correctly");
          goto_output(9'd1, 9'd20);
        check(sprite0_hit, "sprite-0 hit remains set after the overlap dot");
          goto_output(9'd261, 9'd2);
        check(!sprite0_hit, "sprite-0 hit clears at pre-render dot 1");

          // PPUMASK left-edge bits independently gate background and sprites.
          dut.r_palette[1] = 6'h20;
          ppu_mask = 8'h18;
          goto_output(9'd1, 9'd1);
        check(pixel_rgb == 24'hFFFFFF && !dut.w_sprite0_hit_event,
              "both layers are clipped in the left eight pixels");
          ppu_mask = 8'h1A;
          goto_output(9'd1, 9'd1);
        check(pixel_rgb == 24'hFFFFFF && !dut.w_sprite0_hit_event,
              "background-left enable does not enable sprites");
          ppu_mask = 8'h1C;
          goto_output(9'd1, 9'd1);
        check(pixel_rgb == 24'h3FBFFF && !dut.w_sprite0_hit_event,
              "sprite-left enable does not expose clipped background");
          ppu_mask = 8'h1E;
          goto_output(9'd1, 9'd1);
        check(dut.w_sprite0_hit_event, "both left-edge enables permit sprite-0 hit");
          goto_output(9'd1, 9'd256);
        check(!dut.w_sprite0_hit_event, "sprite-0 hit is excluded at x=255");
          dut.r_oam[3] = 8'd8;
          dut.r_nametable[1] = 8'd1;
          ppu_mask = 8'h18;
          next_frame();
          goto_output(9'd1, 9'd9);
        check(dut.w_sprite0_hit_event,
              "left-edge mask no longer applies at x=8");

              // Opaque sprite/background overlap must not set the hit beyond x=254.
              dut.r_oam[0] = 8'd0;
              dut.r_oam[1] = 8'd0;
              dut.r_oam[3] = 8'd255;
              dut.r_nametable[0] = 8'd1;
              dut.r_nametable[12'h3C0] = 8'h00;
              for (int row = 0; row < 8; row++) begin
              chr_poke(17'h00000 + row, 8'hFF);
              chr_poke(17'h00008 + row, 8'h00);
              chr_poke(17'h00010 + row, 8'hFF);
              chr_poke(17'h00018 + row, 8'h00);
              end
              ppu_mask = 8'h1E;
              next_frame();
                for (int test_dot = 256; test_dot <= 263; test_dot++) begin
              goto_output(9'd1, test_dot[8:0]);
                  check(dut.r2_visible == (test_dot == 256),
                    "right-edge visibility ends after dot 256");
                  check(dut.w_bg_opaque, "right-edge test has opaque background");
                  check(dut.w_sprite_bits != 2'b00, "right-edge test has opaque sprite");
              check(!dut.w_sprite0_hit_event && !sprite0_hit,
                "sprite-0 hit is suppressed after visible dot 255");
              end

              // A sprite on scanline 240 overlaps opaque background but is not visible.
              dut.r_oam[0] = 8'd239;
              dut.r_oam[3] = 8'd0;
              dut.r_nametable[12'h3C0] = 8'd1;
              dut.r_nametable[12'h3F8] = 8'h00;
              goto_output(9'd240, 9'd1);
              check(!dut.r2_visible && dut.w_bg_opaque &&
                (dut.w_sprite_bits != 2'b00),
                "vblank-line test has opaque overlapping layers");
              check(!dut.w_sprite0_hit_event && !sprite0_hit,
                "sprite-0 hit is suppressed on non-visible scanlines");
                  dut.r_nametable[12'h3C0] = 8'h00;

          // Palette aliases and the reference 2C02 output transform.
          ppu_adr = 14'h3F10;
          ppu_dat_out = 8'h21;
          ppu_dat_wr = 1'b1;
          clock_pixel();
          ppu_dat_wr = 1'b0;
        check(dut.r_palette[0] == 8'h21,
              "$3F10 palette write aliases universal background $3F00");
          dut.r_palette[0] = 8'h21;
          ppu_mask = 8'h01;
          goto_output(9'd20, 9'd20);
        check(pixel_rgb == 24'hFFFFFF,
              "grayscale masks palette index low bits against reference palette");
          // Greyscale keeps only the palette row (AND $30): $16 shows as $10.
          dut.r_palette[0] = 8'h16;
          goto_output(9'd20, 9'd20);
        check(pixel_rgb == 24'hBCBCBC, "grayscale keeps only the palette row (AND $30)");
          dut.r_palette[0] = 8'h20;
          ppu_mask = 8'h20;
          goto_output(9'd20, 9'd20);
        check(pixel_rgb == 24'hFFBFBF, "red emphasis reference output");
          ppu_mask = 8'h40;
          goto_output(9'd20, 9'd20);
        check(pixel_rgb == 24'hBFFFBF, "green emphasis reference output");
          ppu_mask = 8'h80;
          goto_output(9'd20, 9'd20);
        check(pixel_rgb == 24'hBFBFFF, "blue emphasis reference output");

          // MMC1 sprite banks: 4 KB mode has one per table; 8 KB mode (AxROM too) takes
          // both halves from CHR bank 0 without its low bit and ignores CHR bank 1.
          begin
              logic [7:0] ctrl_save;
              logic [4:0] want;
              ctrl_save = ppu_ctrl;
              chr_bank0 = 5'd5; chr_bank1 = 5'd10;
              for (int t = 0; t < 8; t++) begin     // t[0]: table; t[1]: 8x16; t[2]: 4 KB mode
                  chr_4k_mode = t[2];
                  ppu_ctrl = t[1] ? (t[0] ? 8'h20 : 8'h28) : (t[0] ? 8'h08 : 8'h00);
                  dut.r_next_tile[dut.w_fetch_slot] = {7'h03, t[1] & t[0]};
                  #1;
                  want = t[2] ? (t[0] ? 5'd10 : 5'd5) : (t[0] ? 5'd5 : 5'd4);
                  check(dut.w_sprite_chr_address[17:12] == {1'b0, want},
                        "MMC1 sprite CHR bank in 4 KB and 8 KB modes");
              end
              ppu_ctrl = ctrl_save; chr_4k_mode = 1'b1; chr_bank0 = 5'd0; chr_bank1 = 5'd2;
          end

          // CNROM bank switching: the same tile must read from the selected 8 KB CHR bank.
          ppu_mask = 8'h0A;
          mapper1_active = 1'b0;
          mapper3_active = 1'b1;
          mapper3_chr_bank = 5'd0;
        dut.r_palette[1] = 6'h21;
        chr_poke(17'h00010, 8'hC0);
        chr_poke(17'h02010, 8'h00);
          goto_output(9'd0, 9'd1);
        check(chr_address_d1 == 18'h00010 && dut.r_pattern_low == 8'hC0 &&
              pixel_rgb == 24'h3FBFFF,
              "CNROM bank zero supplies the background pattern");
          mapper3_chr_bank = 5'd1;
          goto_output(9'd0, 9'd1);
        check(chr_address_d1 == 18'h02010 && dut.r_pattern_low == 8'h00 &&
              pixel_rgb == 24'hFFFFFF,
              "CNROM bank one supplies the background pattern");

        $display("PASS: nes_2c02_background native raster checks");
        $finish;
    end
endmodule
`default_nettype wire
