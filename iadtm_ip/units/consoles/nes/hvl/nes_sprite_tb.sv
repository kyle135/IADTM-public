// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Testbench for NES sprite module
//
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_sprite_tb;

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    logic       pix_clk;                        // Pixel clock
    logic       rst_n;                          // Active low reset
    // PPU signals                              //---------------------------------------
    logic [7:0] ppu_ctrl;                       // PPU Control Register
    logic [7:0] ppu_mask;                       // PPU Mask Register
    logic [7:0] ppu_scroll_x;                   // PPU Scroll X
    logic [7:0] ppu_scroll_y;                   // PPU Scroll Y
    logic [7:0] ppu_adr_hi;                     // PPU Address High
    logic [7:0] ppu_adr_lo;                     // PPU Address Low
    logic [7:0] ppu_dat_out;                    // PPU Data Out
    logic       ppu_dat_wr;                     // PPU Data Write Enable
    logic [7:0] ppu_dat_in;                     // PPU Data In
    logic [7:0] ppu_dat_underlay;               // PPU Data Underlay
    logic       ppu_vblank;                     // PPU vertical blank
    // Object A                                 //---------------------------------------
    logic [7:0] oam_adr;                        // OAM Address
    logic [7:0] oam_dat;                        // OAM Data
    logic       oam_wr;                         // OAM Write Enable
    logic [4:0] cart_chr_bank0;
    logic [4:0] cart_chr_bank1;
    logic [1:0] cart_mirror_mode;
    logic       cart_mapper1_active;
    logic       cart_chr_4k_mode;
    // VGA                                      //----------------------------------------
    logic       hsync;                          // Horizontal sync
    logic       vsync;                          // Vertical sync
    logic [7:0] r;                              // Red color component
    logic [7:0] g;                              // Green color component
    logic [7:0] b;                              // Blue color component
    // Sprite                                   //---------------------------------------
    logic       sprite0_hit;                    // Sprite 0 Hit
    logic       sprite_overflow;                // Sprite Overflow

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    nes_vga_bg_test #(.CHR_STORAGE_BANKS(4)) dut
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_pix_clk          ( pix_clk           ), // [ 1] 
        .i_rst_n            ( rst_n             ), // [ 1] Active low reset
        //-----------------------------------------//------------------------------------
        // PPU control and data signals            // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ppu_ctrl         ( ppu_ctrl          ), // [ 8] PPU Control Register
        .i_ppu_mask         ( ppu_mask          ), // [ 8] PPU Mask Register
        .i_cart_chr_bank0   ( cart_chr_bank0   ),
        .i_cart_chr_bank1   ( cart_chr_bank1   ),
        .i_cart_mirror_mode ( cart_mirror_mode ),
        .i_cart_mapper1_active(cart_mapper1_active),
        .i_cart_chr_4k_mode ( cart_chr_4k_mode ),
        // Mappers 3, 4 and 5 unused: tied off (Questa leaves an unconnected input Z,
        // which reached the CHR address as X; VER-061)
        .i_cart_mapper3_active      ( 1'b0 ),
        .i_cart_mapper3_chr_bank    ( 5'd0 ),
        .i_cart_mapper4_active      ( 1'b0 ),
        .i_cart_mapper4_chr_2k_mode ( 1'b0 ),
        .i_cart_mapper4_chr_bank0_2k( 8'd0 ),
        .i_cart_mapper4_chr_bank1_2k( 8'd0 ),
        .i_cart_mapper4_chr_bank2_1k( 8'd0 ),
        .i_cart_mapper4_chr_bank3_1k( 8'd0 ),
        .i_cart_mapper4_chr_bank4_1k( 8'd0 ),
        .i_cart_mapper4_chr_bank5_1k( 8'd0 ),
        .i_cart_mmc5                ( '0   ),
        .i_exram_wr                 ( 1'b0 ),
        .i_exram_adr                ( 10'd0 ),
        .i_exram_wdat               ( 8'd0 ),
        .i_ppu_scroll_x     ( ppu_scroll_x      ), // [ 8] PPU Scroll X
        .i_ppu_scroll_y     ( ppu_scroll_y      ), // [ 8] PPU Scroll Y
        .i_ppu_adr_hi       ( ppu_adr_hi        ), // [ 8] PPU Address High
        .i_ppu_adr_lo       ( ppu_adr_lo        ), // [ 8] PPU Address Low
        .i_ppu_dat_out      ( ppu_dat_out       ), // [ 8] PPU Data Out
        .i_ppu_dat_wr       ( ppu_dat_wr        ), // [ 1] PPU Data Write Enable
        .i_ppu_dat_rd       ( 1'b0              ), // [ 1] PPU Data Read Enable
        .o_ppu_dat_in       ( ppu_dat_in        ), // [ 8] PPU Data In
        .o_ppu_dat_underlay ( ppu_dat_underlay  ), // [ 8] PPU Data Underlay
        .o_ppu_vblank       ( ppu_vblank        ), // [ 1] PPU vertical blank
        //-----------------------------------------//-------------------------------------------
        // Object Attribute Memory (OAM) signals   // Size & Descriptions
        //-----------------------------------------//-------------------------------------------
        .i_oam_adr          ( oam_adr           ), // [ 8] OAM Address
        .i_oam_dat          ( oam_dat           ), // [ 8] OAM Data
        .i_oam_wr           ( oam_wr            ), // [ 1] OAM Write Enable        
        //-----------------------------------------//-------------------------------------------
        // VGA output signals                      // Size & Descriptions
        //-----------------------------------------//-------------------------------------------        
        .o_hsync            ( hsync             ), // [ 1] VGA horizontal sync
        .o_vsync            ( vsync             ), // [ 1] VGA vertical sync
        .o_r                ( r                 ), // VGA red channel
        .o_g                ( g                 ), // VGA green channel
        .o_b                ( b                 ), // VGA blue channel
        //-----------------------------------------//-------------------------------------------
        // Sprite status signals                   // Size & Descriptions
        //-----------------------------------------//-------------------------------------------
        .o_sprite0_hit      ( sprite0_hit       ), // Sprite 0 hit flag
        .o_sprite_overflow  ( sprite_overflow   ));// Sprite overflow flag


    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial pix_clk = 1'b0;
    always #5 pix_clk = ~pix_clk;

    // Check equality for 8-bit values task
    task automatic check_eq8(input logic [7:0] got, input logic [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
            end
        end
    endtask

    // OAM write task
    task automatic oam_write(input logic [7:0] addr, input logic [7:0] data);
        begin
            oam_adr = addr;
            oam_dat = data;
            oam_wr   = 1'b1;
            @(posedge pix_clk);
            #1;
            oam_wr   = 1'b0;
        end
    endtask

    // Seed the background with initial values task
    task automatic seed_background;
        begin
            ppu_ctrl = 8'h00;
            ppu_mask = 8'h1E;

            // Make the top-left background pixel opaque and bright so sprite priority can be tested.
            ppu_adr_hi = 8'h20;
            ppu_adr_lo = 8'h00;
            ppu_dat_out = 8'h01;
            ppu_dat_wr = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_dat_wr = 1'b0;

            ppu_adr_hi = 8'h20;
            ppu_adr_lo = 8'h3C;
            ppu_dat_out = 8'h00;
            ppu_dat_wr = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_dat_wr = 1'b0;
        end
    endtask

    // Wait for raster task
    task automatic wait_for_raster(input int v_line, input int h_pixel);
        begin
            while ((dut.r_v != v_line) || (dut.r_h != h_pixel)) begin
                @(posedge pix_clk);
                #1;
            end
        end
    endtask

    // PPU write task
    task automatic ppu_write(input logic [13:0] addr, input logic [7:0] data);
        begin
            ppu_adr_hi  = {2'b00, addr[13:8]};
            ppu_adr_lo  = addr[7:0];
            ppu_dat_out = data;
            ppu_dat_wr  = 1'b1;
            @(posedge pix_clk);
            #1;
            ppu_dat_wr = 1'b0;
        end
    endtask

    // Initial block for testbench stimulus
    initial begin
        rst_n = 1'b0;
        ppu_ctrl = 8'h00;
        ppu_mask = 8'h14;
        ppu_scroll_x = 8'h00;
        ppu_scroll_y = 8'h00;
        ppu_adr_hi = 8'h00;
        ppu_adr_lo = 8'h00;
        ppu_dat_out = 8'h00;
        ppu_dat_wr = 1'b0;
        oam_adr = 8'h00;
        oam_dat = 8'h00;
        oam_wr = 1'b0;
        cart_chr_bank0 = 5'd0;
        cart_chr_bank1 = 5'd0;
        cart_mirror_mode = 2'b00;
        cart_mapper1_active = 1'b0;
        cart_chr_4k_mode = 1'b0;

        repeat (3) @(posedge pix_clk);
        rst_n = 1'b1;
        @(posedge pix_clk);
        #1;

        seed_background();

        // Background tile 1 is opaque on rows 0 and 1: OAM Y = 0 puts the sprite's top row
        // on scanline 1, which is the tile's row 1. Sprite tile 2 has pixel 1 at its left
        // edge and pixel 2 at its right edge, with transparent pixels between.
        dut.r_chr[13'h0010] = 8'hFF;
        dut.r_chr[13'h0018] = 8'h00;
        dut.r_chr[13'h0011] = 8'hFF;
        dut.r_chr[13'h0019] = 8'h00;
        dut.r_chr[13'h0020] = 8'b10000000;
        dut.r_chr[13'h0028] = 8'b00000001;

        // OAM Y is one less than the first rendered scanline.
        oam_write(8'h00, 8'h00); // Y
        oam_write(8'h01, 8'h02); // Tile index
        oam_write(8'h02, 8'h20); // Behind background
        oam_write(8'h03, 8'h00); // X

        wait_for_raster(2, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "sprite fetch uses CHR pattern pixel");
        check_eq8({7'b0, dut.w_sprite_behind_bg}, 8'h01, "sprite priority attribute is retained");
        check_eq8(sprite0_hit ? 8'h01 : 8'h00, 8'h01, "opaque sprite 0 pixel overlaps opaque background");

        ppu_mask = 8'h14;
        #1;
        check_eq8({7'b0, dut.w_sprite_visible}, 8'h01, "sprite remains visible when background disabled");
        check_eq8(sprite0_hit ? 8'h01 : 8'h00, 8'h00, "background-disabled rendering does not create sprite 0 hit");
        ppu_mask = 8'h1E;

        wait_for_raster(2, 66);
        check_eq8(sprite0_hit ? 8'h01 : 8'h00, 8'h01, "sprite 0 hit status remains latched after the hit pixel");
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
        check_eq8({2'b0, dut.w_sprite_idx}, 8'h00, "lower OAM index has sprite priority");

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
        wait_for_raster(10, 104);
        check_eq8(sprite_overflow, 8'h01, "sprite overflow status remains latched after scanline evaluation");

        // In 8x16 mode tile bit 0 selects the pattern table, and vertical flip
        // selects row 15 at the sprite's top edge.
        for (int idx = 1; idx < 9; idx = idx + 1)
            oam_write(idx * 4 + 0, 8'hFF);
        ppu_ctrl = 8'h20;
        dut.r_chr[13'h1030] = 8'h80;
        dut.r_chr[13'h1038] = 8'h00;
        dut.r_chr[13'h1037] = 8'h00;
        dut.r_chr[13'h103F] = 8'h80;
        oam_write(8'h00, 8'h04);
        oam_write(8'h01, 8'h03);
        oam_write(8'h02, 8'h80);
        oam_write(8'h03, 8'h00);
        wait_for_raster(10, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 vertical flip selects banked row 15");

        // 8x16, all of it: the top half is the even tile and the bottom half the next one,
        // the pattern table comes from tile bit 0 (PPUCTRL bit 3 is ignored), and a
        // vertical flip swaps the halves as well as the rows (nesdev "PPU OAM").
        // Tile $06/$07 in table $0000; table $1000 holds different bytes to catch a wrong
        // table. A sprite's row r is drawn on raster lines 2*(Y+1+r); pixel x at 64 + 2x.
        oam_write(8'h00, 8'hFF);
        ppu_ctrl = 8'h28;                           // 8x16, and bit 3 set (must not matter)
        for (int a = 16'h0060; a < 16'h0080; a++) dut.r_chr[a] = 8'h00;
        for (int a = 16'h1060; a < 16'h1080; a++) dut.r_chr[a] = 8'hFF;
        dut.r_chr[13'h0060] = 8'h80;                // top tile row 0, pixel 0 = 1
        dut.r_chr[13'h0067] = 8'h01;                // top tile row 7, pixel 7 = 1
        dut.r_chr[13'h0078] = 8'h80;                // bottom tile row 0, pixel 0 = 2
        dut.r_chr[13'h007F] = 8'h01;                // bottom tile row 7, pixel 7 = 2
        oam_write(8'h04, 8'h10); oam_write(8'h05, 8'h06); oam_write(8'h06, 8'h00); oam_write(8'h07, 8'h00);
        oam_write(8'h08, 8'h30); oam_write(8'h09, 8'h06); oam_write(8'h0A, 8'h80); oam_write(8'h0B, 8'h00);
        oam_write(8'h0C, 8'h50); oam_write(8'h0D, 8'h06); oam_write(8'h0E, 8'hC0); oam_write(8'h0F, 8'h00);
        ppu_mask = 8'h14;                           // sprites only: nothing hides them
        wait_for_raster(34, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "8x16 row 0 from the even tile, table from tile bit 0");
        wait_for_raster(48, 78);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "8x16 row 7 from the even tile");
        wait_for_raster(50, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 row 8 from the odd tile (tile + 1)");
        wait_for_raster(64, 78);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 row 15 from the odd tile");
        wait_for_raster(98, 78);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 vertical flip: top row is row 15 of the odd tile");
        wait_for_raster(114, 78);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "8x16 vertical flip: row 8 is row 7 of the even tile");
        wait_for_raster(128, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "8x16 vertical flip: bottom row is row 0 of the even tile");
        wait_for_raster(162, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 horizontal and vertical flip: pixel 0 of the top row");
        wait_for_raster(192, 78);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h01, "8x16 horizontal and vertical flip: pixel 7 of the bottom row");
        // An odd tile number selects table $1000 (both halves).
        dut.r_chr[13'h1060] = 8'h00; dut.r_chr[13'h1068] = 8'h80;   // tile $06 row 0 in $1000: 2
        oam_write(8'h10, 8'h70); oam_write(8'h11, 8'h07); oam_write(8'h12, 8'h00); oam_write(8'h13, 8'h00);
        wait_for_raster(226, 64);
        check_eq8({6'b0, dut.w_sprite_pixel_bits}, 8'h02, "8x16 odd tile number: table $1000, top half its even tile");

        // MMC1: in 8 KB CHR mode (also how AxROM is seen) CHR bank 0 without its low bit
        // gives both tables and CHR bank 1 is ignored; in 4 KB mode each has its own bank.
        // Tile $06 row 0, pixel 0 is 1 in table $0000 and 2 in $1000.
        cart_mapper1_active = 1'b1;
        for (int k = 0; k < 3; k++) begin
            cart_chr_4k_mode = (k == 2);
            cart_chr_bank0   = (k == 1) ? 5'd1 : 5'd0;
            cart_chr_bank1   = (k == 2) ? 5'd1 : 5'd0;
            for (int t = 0; t < 4; t++) begin       // t[0]: table; t[1]: 8x16
                ppu_ctrl = t[1] ? (t[0] ? 8'h20 : 8'h28) : (t[0] ? 8'h08 : 8'h00);
                oam_write(8'h11, (t[1] && t[0]) ? 8'h07 : 8'h06);
                wait_for_raster(10, 64);
                wait_for_raster(226, 64);
                check_eq8({6'b0, dut.w_sprite_pixel_bits}, t[0] ? 8'h02 : 8'h01,
                          (k == 2) ? "MMC1 4 KB mode sprite pattern table" :
                                     "MMC1 8 KB mode sprite pattern table");
            end
        end

        // The background's pattern table in the same modes: PPUCTRL bit 4 is PPU A12, so in
        // 8 KB mode it picks the half of the bank. Both the current and the next tile's base.
        for (int k = 0; k < 8; k++) begin           // k[0]: table; k[1]: CHR bank 0's low bit; k[2]: 4 KB mode
            cart_chr_4k_mode = k[2];
            cart_chr_bank0   = {4'd1, k[1]};
            cart_chr_bank1   = 5'd5;
            ppu_ctrl         = {3'b000, k[0], 4'b0000};
            #1;
            check_eq8({2'b00, dut.w_bg_pattern_base[17:12]},
                      k[2] ? (k[0] ? 8'd5 : {7'd1, k[1]}) : {7'd1, k[0]},
                      "MMC1 background pattern table");
            check_eq8({2'b00, dut.w_bg_pattern_base_nxt[17:12]}, {2'b00, dut.w_bg_pattern_base[17:12]},
                      "MMC1 background pattern table, next tile");
        end

        $display("PASS: nes_sprite Level K checks");
        $finish;
    end

endmodule
