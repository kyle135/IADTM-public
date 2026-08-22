//---------------------------------------------------------------------------------------
//  File:        nes_vga_bg_test.sv
//  Module:      nes_vga_bg_test
//  Description:
//      Resource-light VGA bridge for NES bring-up on EP4CE6.
//      Keeps timing and CPU-visible PPU register interfaces stable, while using
//      a compact test-pattern renderer to avoid fitter overflow.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
`include "nes_chr_rom_data.svh"
module nes_vga_bg_test (
    input  wire        i_pix_clk,
    input  wire        i_rst_n,
    input  wire [7:0]  i_ppu_ctrl,
    input  wire [7:0]  i_ppu_mask,
    input  wire [7:0]  i_ppu_scroll_x,
    input  wire [7:0]  i_ppu_scroll_y,
    input  wire [7:0]  i_ppu_addr_hi,
    input  wire [7:0]  i_ppu_addr_lo,
    input  wire [7:0]  i_ppu_data_out,
    input  wire        i_ppu_data_wr,
    input  wire [7:0]  i_oam_addr,
    input  wire [7:0]  i_oam_data,
    input  wire        i_oam_wr,
    output logic [7:0] o_ppu_data_in,
    output logic [7:0] o_ppu_data_underlay,
    output wire        o_hsync,
    output wire        o_vsync,
    output wire [7:0]  o_r,
    output wire [7:0]  o_g,
    output wire [7:0]  o_b,
    output wire        o_ppu_vblank,
    output logic       o_sprite0_hit,
    output logic       o_sprite_overflow
);

    localparam integer H_VISIBLE = 640;
    localparam integer H_FRONT   = 16;
    localparam integer H_SYNC    = 96;
    localparam integer H_BACK    = 48;
    localparam integer H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;

    localparam integer V_VISIBLE = 480;
    localparam integer V_FRONT   = 10;
    localparam integer V_SYNC    = 2;
    localparam integer V_BACK    = 33;
    localparam integer V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;

    localparam integer NES_W      = 256;
    localparam integer NES_H      = 240;
    localparam integer NES_SCALE  = 2;
    localparam integer NES_WIN_W  = NES_W * NES_SCALE;
    localparam integer NES_WIN_H  = NES_H * NES_SCALE;
    localparam integer NES_X_OFF  = (H_VISIBLE - NES_WIN_W) / 2;
    localparam integer NES_X_END  = NES_X_OFF + NES_WIN_W;

`ifdef XILINX_ISE
    reg [9:0] r_ise_h;
    reg [9:0] r_ise_v;
    wire      w_ise_visible;
    wire      w_ise_nes_view;
    wire      w_ise_pattern;

    assign w_ise_visible = (r_ise_h < H_VISIBLE) && (r_ise_v < V_VISIBLE);
    assign w_ise_nes_view = (r_ise_h >= NES_X_OFF) && (r_ise_h < NES_X_END) &&
                            (r_ise_v < NES_WIN_H);
    assign w_ise_pattern = r_ise_h[5] ^ r_ise_v[5];
    assign o_hsync = ~((r_ise_h >= H_VISIBLE + H_FRONT) &&
                       (r_ise_h < H_VISIBLE + H_FRONT + H_SYNC));
    assign o_vsync = ~((r_ise_v >= V_VISIBLE + V_FRONT) &&
                       (r_ise_v < V_VISIBLE + V_FRONT + V_SYNC));
    assign o_r = (w_ise_visible && w_ise_nes_view && w_ise_pattern) ? 8'hD0 : 8'h00;
    assign o_g = (w_ise_visible && w_ise_nes_view) ? 8'hD0 : 8'h00;
    assign o_b = (w_ise_visible && w_ise_nes_view && !w_ise_pattern) ? 8'hD0 : 8'h00;
    assign o_ppu_vblank = (r_ise_v >= V_VISIBLE);

    assign o_ppu_data_in = 8'h00;
    assign o_ppu_data_underlay = 8'h00;
    assign o_sprite0_hit = 1'b0;
    assign o_sprite_overflow = 1'b0;

    always @(posedge i_pix_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_ise_h <= 10'd0;
            r_ise_v <= 10'd0;
        end else if (r_ise_h == H_TOTAL - 1) begin
            r_ise_h <= 10'd0;
            if (r_ise_v == V_TOTAL - 1)
                r_ise_v <= 10'd0;
            else
                r_ise_v <= r_ise_v + 10'd1;
        end else begin
            r_ise_h <= r_ise_h + 10'd1;
        end
    end
`else
    reg [9:0] r_h = 10'd0;
    reg [9:0] r_v = 10'd0;

    reg [14:0] r_v_frame    = 15'd0;
    reg [14:0] r_v_scanline = 15'd0;
    reg [2:0]  r_fine_x     = 3'd0;

    // Minimal PPU-visible storage for staged demos.
    reg [7:0] r_pal [0:31];
    reg [7:0] r_nametable [0:4095];
    reg [7:0] r_chr [0:8191];
    reg [7:0] r_oam [0:255];

    wire       w_visible;
    wire       w_vblank;
    wire       w_sync_h;
    wire       w_sync_v;
    wire       w_in_nes_view;
    wire [13:0] w_ppu_addr;

    wire [9:0] w_src_x;
    wire [9:0] w_src_y;
    wire [7:0] w_nes_x;
    wire [7:0] w_nes_y;
    wire [5:0]  w_v_cx_sum;
    wire [4:0]  w_v_coarse_x;
    wire [1:0]  w_v_nt_raw;
    wire [2:0]  w_v_fine_y;
    wire [4:0]  w_v_coarse_y;
    wire [5:0]  w_v_cx_next_sum;
    wire [4:0]  w_v_coarse_x_next;
    wire [1:0]  w_v_nt_raw_next;
    wire [1:0]  w_v_nt_page_next;
    wire [11:0] w_v_nt_idx_next;
    wire [7:0]  w_nt_tile_next;
    wire [13:0] w_pat_addr0_next;
    wire [13:0] w_pat_addr1_next;
    wire [7:0]  w_pat_lo_next;
    wire [7:0]  w_pat_hi_next;
    wire [3:0]  w_fine_x_sel;
    wire        w_use_next_tile;
    wire [2:0]  w_bit_sel;
    wire [7:0]  w_sel_lo;
    wire [7:0]  w_sel_hi;
    wire [14:0] w_t_reg;

    wire [4:0] w_tile_col;
    wire [5:0] w_tile_row_raw;
    wire [5:0] w_tile_row;
    wire [11:0] w_nt_index;
    wire [11:0] w_ppu_nt_addr;
    wire [7:0] w_nt_tile;
    wire [4:0] w_pal_addr;
    wire [7:0]  w_pal_data;
    wire [23:0] w_rgb24;
    wire [7:0]  w_r8;
    wire [7:0]  w_g8;
    wire [7:0]  w_b8;
    wire [8:0]  w_nes_x9;
    wire [8:0]  w_nes_y9;
    wire [2:0]  w_bg_fine_y;
    wire [11:0]  w_bg_nt_index;
    wire [11:0]  w_bg_attr_index;
    wire [1:0]   w_bg_nt_page;
    wire [7:0]  w_bg_attr_byte;
    logic [1:0] w_bg_attr_bits;
    wire [13:0] w_bg_pattern_base;
    wire [13:0] w_bg_pattern_addr0;
    wire [13:0] w_bg_pattern_addr1;
    wire [7:0]  w_bg_pattern_low;
    wire [7:0]  w_bg_pattern_high;
    wire [1:0]  w_bg_pixel_bits;
    wire [3:0]  w_bg_palette_index;
    wire [4:0]  w_bg_palette_addr;
    wire [7:0]  w_bg_palette_byte;
    wire [23:0] w_bg_rgb24;
    wire [7:0]  w_bg_r8;
    wire [7:0]  w_bg_g8;
    wire [7:0]  w_bg_b8;
    logic       w_bg_opaque;
    logic       w_sprite_visible;
    logic       w_sprite_behind_bg;
    logic [23:0] w_sprite_rgb;
    logic [1:0] w_sprite_pixel_bits;
    logic [5:0] w_sprite_index;

    function automatic [4:0] f_pal_addr;
        input [4:0] i_raw;
        begin
            case (i_raw)
                5'h10: f_pal_addr = 5'h00;
                5'h14: f_pal_addr = 5'h04;
                5'h18: f_pal_addr = 5'h08;
                5'h1C: f_pal_addr = 5'h0C;
                default: f_pal_addr = i_raw;
            endcase
        end
    endfunction

    // Approximate NES 2C02 palette (64 entries) as 24-bit RGB.
    function automatic [23:0] f_nes_rgb;
        input [5:0] i_idx;
        begin
            case (i_idx)
                6'h00: f_nes_rgb = 24'h757575;
                6'h01: f_nes_rgb = 24'h271B8F;
                6'h02: f_nes_rgb = 24'h0000AB;
                6'h03: f_nes_rgb = 24'h47009F;
                6'h04: f_nes_rgb = 24'h8F0077;
                6'h05: f_nes_rgb = 24'hAB0013;
                6'h06: f_nes_rgb = 24'hA70000;
                6'h07: f_nes_rgb = 24'h7F0B00;
                6'h08: f_nes_rgb = 24'h432F00;
                6'h09: f_nes_rgb = 24'h004700;
                6'h0A: f_nes_rgb = 24'h005100;
                6'h0B: f_nes_rgb = 24'h003F17;
                6'h0C: f_nes_rgb = 24'h1B3F5F;
                6'h0D: f_nes_rgb = 24'h000000;
                6'h0E: f_nes_rgb = 24'h000000;
                6'h0F: f_nes_rgb = 24'h000000;
                6'h10: f_nes_rgb = 24'hBCBCBC;
                6'h11: f_nes_rgb = 24'h0073EF;
                6'h12: f_nes_rgb = 24'h233BEF;
                6'h13: f_nes_rgb = 24'h8300F3;
                6'h14: f_nes_rgb = 24'hBF00BF;
                6'h15: f_nes_rgb = 24'hE7005B;
                6'h16: f_nes_rgb = 24'hDB2B00;
                6'h17: f_nes_rgb = 24'hCB4F0F;
                6'h18: f_nes_rgb = 24'h8B7300;
                6'h19: f_nes_rgb = 24'h009700;
                6'h1A: f_nes_rgb = 24'h00AB00;
                6'h1B: f_nes_rgb = 24'h00933B;
                6'h1C: f_nes_rgb = 24'h00838B;
                6'h1D: f_nes_rgb = 24'h000000;
                6'h1E: f_nes_rgb = 24'h000000;
                6'h1F: f_nes_rgb = 24'h000000;
                6'h20: f_nes_rgb = 24'hFFFFFF;
                6'h21: f_nes_rgb = 24'h3FBFFF;
                6'h22: f_nes_rgb = 24'h5F97FF;
                6'h23: f_nes_rgb = 24'hA78BFD;
                6'h24: f_nes_rgb = 24'hF77BFF;
                6'h25: f_nes_rgb = 24'hFF77B7;
                6'h26: f_nes_rgb = 24'hFF7763;
                6'h27: f_nes_rgb = 24'hFF9B3B;
                6'h28: f_nes_rgb = 24'hF3BF3F;
                6'h29: f_nes_rgb = 24'h83D313;
                6'h2A: f_nes_rgb = 24'h4FDF4B;
                6'h2B: f_nes_rgb = 24'h58F898;
                6'h2C: f_nes_rgb = 24'h00EBDB;
                6'h2D: f_nes_rgb = 24'h000000;
                6'h2E: f_nes_rgb = 24'h000000;
                6'h2F: f_nes_rgb = 24'h000000;
                6'h30: f_nes_rgb = 24'hFFFFFF;
                6'h31: f_nes_rgb = 24'hABE7FF;
                6'h32: f_nes_rgb = 24'hC7D7FF;
                6'h33: f_nes_rgb = 24'hD7CBFF;
                6'h34: f_nes_rgb = 24'hFFC7FF;
                6'h35: f_nes_rgb = 24'hFFC7DB;
                6'h36: f_nes_rgb = 24'hFFBFB3;
                6'h37: f_nes_rgb = 24'hFFDBAB;
                6'h38: f_nes_rgb = 24'hFFE7A3;
                6'h39: f_nes_rgb = 24'hE3FFA3;
                6'h3A: f_nes_rgb = 24'hABF3BF;
                6'h3B: f_nes_rgb = 24'hB3FFCF;
                6'h3C: f_nes_rgb = 24'h9FFFF3;
                6'h3D: f_nes_rgb = 24'h000000;
                6'h3E: f_nes_rgb = 24'h000000;
                default: f_nes_rgb = 24'h000000;
            endcase
        end
    endfunction

    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
    assign w_vblank  = (r_v >= V_VISIBLE);
    assign w_ppu_addr = {i_ppu_addr_hi[5:0], i_ppu_addr_lo};

    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));

    assign w_in_nes_view = (r_h >= NES_X_OFF) && (r_h < NES_X_END) && (r_v < NES_WIN_H);
    assign w_src_x = r_h - NES_X_OFF;
    assign w_src_y = r_v;
    assign w_nes_x = w_src_x[8:1];
    assign w_nes_y = w_src_y[8:1];

    assign w_ppu_nt_addr = w_ppu_addr[11:0];

    assign w_t_reg      = {i_ppu_scroll_y[2:0], i_ppu_ctrl[1:0], i_ppu_scroll_y[7:3], i_ppu_scroll_x[7:3]};
    assign w_v_fine_y   = r_v_scanline[14:12];
    assign w_v_coarse_y = r_v_scanline[9:5];
    assign w_v_cx_sum   = {1'b0, r_v_scanline[4:0]} + {1'b0, w_nes_x[7:3]};
    assign w_v_coarse_x = w_v_cx_sum[4:0];
    assign w_v_nt_raw   = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_sum[5]};

    assign w_bg_fine_y     = w_v_fine_y;
    assign w_bg_nt_page    = `NES_CART_FOUR_SCREEN ? w_v_nt_raw : (`NES_CART_MIRROR_VERTICAL ? {1'b0, w_v_nt_raw[0]} : {w_v_nt_raw[1], 1'b0});
    assign w_bg_nt_index   = {w_bg_nt_page, w_v_coarse_y, w_v_coarse_x};
    assign w_bg_attr_index = {w_bg_nt_page, 4'b1111, w_v_coarse_y[4:2], w_v_coarse_x[4:2]};
    assign w_bg_attr_byte  = r_nametable[w_bg_attr_index];

    assign w_v_cx_next_sum   = w_v_cx_sum + 6'd1;
    assign w_v_coarse_x_next = w_v_cx_next_sum[4:0];
    assign w_v_nt_raw_next   = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_next_sum[5]};
    assign w_v_nt_page_next  = `NES_CART_FOUR_SCREEN ? w_v_nt_raw_next : (`NES_CART_MIRROR_VERTICAL ? {1'b0, w_v_nt_raw_next[0]} : {w_v_nt_raw_next[1], 1'b0});
    assign w_v_nt_idx_next   = {w_v_nt_page_next, w_v_coarse_y, w_v_coarse_x_next};
    assign w_nt_tile_next    = r_nametable[w_v_nt_idx_next];
    assign w_pat_addr0_next  = w_bg_pattern_base + {w_nt_tile_next, 4'b0000} + {11'b0, w_v_fine_y};
    assign w_pat_addr1_next  = w_pat_addr0_next + 14'd8;
    assign w_pat_lo_next     = r_chr[w_pat_addr0_next[12:0]];
    assign w_pat_hi_next     = r_chr[w_pat_addr1_next[12:0]];

    assign w_fine_x_sel    = {1'b0, w_nes_x[2:0]} + {1'b0, r_fine_x};
    assign w_use_next_tile = w_fine_x_sel[3];
    assign w_bit_sel       = w_fine_x_sel[2:0];
    assign w_sel_lo        = w_use_next_tile ? w_pat_lo_next : w_bg_pattern_low;
    assign w_sel_hi        = w_use_next_tile ? w_pat_hi_next : w_bg_pattern_high;

    // NES attribute bytes encode a 2-bit palette selector for each 2x2 tile quadrant.
    always_comb begin
        unique case ({w_v_coarse_y[1], w_v_coarse_x[1]})
            2'b00: w_bg_attr_bits = w_bg_attr_byte[1:0];
            2'b01: w_bg_attr_bits = w_bg_attr_byte[3:2];
            2'b10: w_bg_attr_bits = w_bg_attr_byte[5:4];
            default: w_bg_attr_bits = w_bg_attr_byte[7:6];
        endcase
    end

    assign w_bg_pattern_base = i_ppu_ctrl[4] ? 14'h1000 : 14'h0000;
    assign w_bg_pattern_addr0 = w_bg_pattern_base + {w_nt_tile, 4'b0000} + {11'b0, w_bg_fine_y};
    assign w_bg_pattern_addr1 = w_bg_pattern_addr0 + 14'd8;
    assign w_bg_pattern_low   = r_chr[w_bg_pattern_addr0[12:0]];
    assign w_bg_pattern_high  = r_chr[w_bg_pattern_addr1[12:0]];

    assign w_bg_pixel_bits = {w_sel_hi[7 - w_bit_sel], w_sel_lo[7 - w_bit_sel]};
    assign w_bg_opaque = (w_bg_pixel_bits != 2'b00);
    assign w_bg_palette_index = (w_bg_pixel_bits == 2'b00) ? 4'h0 : {w_bg_attr_bits, w_bg_pixel_bits};
    assign w_bg_palette_addr  = f_pal_addr({1'b0, w_bg_palette_index});
    assign w_bg_palette_byte  = r_pal[w_bg_palette_addr];
    assign w_bg_rgb24 = f_nes_rgb(w_bg_palette_byte[5:0]);
    assign w_bg_r8 = w_bg_rgb24[23:16];
    assign w_bg_g8 = w_bg_rgb24[15:8];
    assign w_bg_b8 = w_bg_rgb24[7:0];

    // Keep the old signal names for the staged sprite overlay path.
    assign w_nt_index = w_bg_nt_index;
    assign w_nt_tile = r_nametable[w_bg_nt_index];
    assign w_pal_addr = w_bg_palette_addr;
    assign w_pal_data = w_bg_palette_byte;
    assign w_rgb24 = w_bg_rgb24;
    assign w_r8 = w_bg_r8;
    assign w_g8 = w_bg_g8;
    assign w_b8 = w_bg_b8;
    assign w_nes_x9 = {1'b0, w_nes_x};
    assign w_nes_y9 = {1'b0, w_nes_y};
    always_comb begin
        int sprite_count;

        sprite_count        = 0;
        w_sprite_visible    = 1'b0;
        w_sprite_behind_bg  = 1'b0;
        w_sprite_rgb        = 24'h000000;
        w_sprite_pixel_bits = 2'b00;
        w_sprite_index      = 6'd0;
        o_sprite0_hit       = 1'b0;
        o_sprite_overflow   = 1'b0;

        for (int sprite_idx = 0; sprite_idx < 64; sprite_idx = sprite_idx + 1) begin
            logic [7:0] sprite_y;
            logic [7:0] sprite_tile;
            logic [7:0] sprite_attr;
            logic [7:0] sprite_x;
            logic [8:0] sprite_top;
            logic [8:0] sprite_bottom;
            logic [8:0] sprite_x_end;
            logic [3:0] sprite_row;
            logic [2:0] sprite_col;
            logic [13:0] sprite_pattern_addr;
            logic [7:0] sprite_pattern_low;
            logic [7:0] sprite_pattern_high;
            logic [1:0] sprite_pixel;
            logic [4:0] sprite_palette_addr;
            logic       sprite_on_scanline;
            logic       sprite_pixel_visible;

            sprite_y    = r_oam[(sprite_idx * 4) + 0];
            sprite_tile = r_oam[(sprite_idx * 4) + 1];
            sprite_attr = r_oam[(sprite_idx * 4) + 2];
            sprite_x    = r_oam[(sprite_idx * 4) + 3];
            sprite_top = {1'b0, sprite_y} + 9'd1;
            sprite_bottom = sprite_top + (i_ppu_ctrl[5] ? 9'd16 : 9'd8);
            sprite_x_end = {1'b0, sprite_x} + 9'd8;
            sprite_on_scanline = (w_nes_y9 >= sprite_top) && (w_nes_y9 < sprite_bottom);
            sprite_row = w_nes_y9 - sprite_top;
            if (sprite_attr[7])
                sprite_row = (i_ppu_ctrl[5] ? 4'd15 : 4'd7) - sprite_row;
            sprite_col = w_nes_x9 - {1'b0, sprite_x};
            if (!sprite_attr[6])
                sprite_col = 3'd7 - sprite_col;

            if (i_ppu_ctrl[5]) begin
                sprite_pattern_addr = {1'b0, sprite_tile[0], sprite_tile[7:1], sprite_row[3], 4'b0000}
                                      + {11'b0, sprite_row[2:0]};
            end else begin
                sprite_pattern_addr = {1'b0, i_ppu_ctrl[3], sprite_tile, 4'b0000}
                                      + {11'b0, sprite_row[2:0]};
            end
            sprite_pattern_low  = r_chr[sprite_pattern_addr[12:0]];
            sprite_pattern_high = r_chr[(sprite_pattern_addr + 14'd8) & 14'h1FFF];
            sprite_pixel = {sprite_pattern_high[sprite_col], sprite_pattern_low[sprite_col]};
            sprite_palette_addr = 5'h10 + {sprite_attr[1:0], sprite_pixel};
            sprite_pixel_visible = sprite_on_scanline &&
                                   (w_nes_x9 >= {1'b0, sprite_x}) && (w_nes_x9 < sprite_x_end) &&
                                   (sprite_pixel != 2'b00) && i_ppu_mask[4] &&
                                   ((w_nes_x >= 8'd8) || i_ppu_mask[2]);

            if (sprite_on_scanline) begin
                sprite_count = sprite_count + 1;

                if ((sprite_count <= 8) && sprite_pixel_visible && !w_sprite_visible) begin
                    w_sprite_visible   = 1'b1;
                    w_sprite_behind_bg = sprite_attr[5];
                    w_sprite_pixel_bits = sprite_pixel;
                    w_sprite_index      = sprite_idx[5:0];
                    w_sprite_rgb        = f_nes_rgb(r_pal[f_pal_addr(sprite_palette_addr)][5:0]);
                end
            end
        end

        if (sprite_count > 8)
            o_sprite_overflow = 1'b1;

        o_sprite0_hit = w_sprite_visible && (w_sprite_index == 6'd0) && w_bg_opaque &&
                        i_ppu_mask[3] && ((w_nes_x >= 8'd8) || i_ppu_mask[1]) &&
                        (w_nes_x != 8'd255);
    end

    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[23:16] : w_bg_r8) : 8'h00;
    assign o_g     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[15:8]  : w_bg_g8) : 8'h00;
    assign o_b     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[7:0]   : w_bg_b8) : 8'h00;
    assign o_ppu_vblank = w_vblank;

    always_comb begin
        // Maintain minimal PPUDATA read contract for palette + nametable data.
        if ((w_ppu_addr >= 14'h0000) && (w_ppu_addr <= 14'h1FFF)) begin
            o_ppu_data_in = r_chr[w_ppu_addr[12:0]];
            o_ppu_data_underlay = r_chr[w_ppu_addr[12:0]];
        end else if ((w_ppu_addr >= 14'h3F00) && (w_ppu_addr <= 14'h3FFF)) begin
            o_ppu_data_in = r_pal[f_pal_addr(w_ppu_addr[4:0])];
            o_ppu_data_underlay = r_pal[f_pal_addr(w_ppu_addr[4:0])];
        end else if ((w_ppu_addr >= 14'h2000) && (w_ppu_addr <= 14'h2FFF)) begin
            o_ppu_data_in = r_nametable[w_ppu_nt_addr];
            o_ppu_data_underlay = r_nametable[w_ppu_nt_addr];
        end else begin
            o_ppu_data_in = 8'h00;
            o_ppu_data_underlay = 8'h00;
        end
    end

    always_ff @(posedge i_pix_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_h          <= 10'd0;
            r_v          <= 10'd0;
            r_v_frame    <= 15'd0;
            r_v_scanline <= 15'd0;
            r_fine_x     <= 3'd0;
            for (int idx = 0; idx < 32; idx = idx + 1)
                r_pal[idx] <= idx[7:0];
            for (int idx = 0; idx < 4096; idx = idx + 1)
                r_nametable[idx] = 8'h00;
            for (int idx = 0; idx < 4096; idx = idx + 1)
                r_chr[idx] = 8'h00;
            for (int idx = 4096; idx < 8192; idx = idx + 1)
                r_chr[idx] = 8'h00;

            if (`NES_CHR_ROM_HAS_DATA) begin
                `include `NES_CHR_ROM_INIT_FILE
            end else begin
                // Seed a small CHR pattern set so staged demos render through the
                // tile/pattern fetch path even before a cart provides CHR data.
                // Tile 0: blank.
                // Tile 1: solid color-1.
                // Tile 2: solid color-2.
                // Tile 3: solid color-3.
                // Tile 4-7: simple stripe/checker variants.
                for (int row = 0; row < 8; row = row + 1) begin
                    r_chr[(1 * 16) + row]      = 8'hFF;
                    r_chr[(1 * 16) + row + 8]  = 8'h00;

                    r_chr[(2 * 16) + row]      = 8'h00;
                    r_chr[(2 * 16) + row + 8]  = 8'hFF;

                    r_chr[(3 * 16) + row]      = 8'hFF;
                    r_chr[(3 * 16) + row + 8]  = 8'hFF;

                    r_chr[(4 * 16) + row]      = 8'hAA;
                    r_chr[(4 * 16) + row + 8]  = 8'h00;

                    r_chr[(5 * 16) + row]      = 8'h55;
                    r_chr[(5 * 16) + row + 8]  = 8'h00;

                    r_chr[(6 * 16) + row]      = 8'hAA;
                    r_chr[(6 * 16) + row + 8]  = 8'hFF;

                    r_chr[(7 * 16) + row]      = 8'h55;
                    r_chr[(7 * 16) + row + 8]  = 8'hFF;
                end
            end
            for (int idx = 0; idx < 256; idx = idx + 1)
                r_oam[idx] = 8'hFF;
        end else begin
            if (i_ppu_data_wr && (w_ppu_addr >= 14'h0000) && (w_ppu_addr <= 14'h1FFF)) begin
                r_chr[w_ppu_addr[12:0]] <= i_ppu_data_out;
            end

            if (i_ppu_data_wr && (w_ppu_addr >= 14'h3F00) && (w_ppu_addr <= 14'h3FFF)) begin
                r_pal[f_pal_addr(w_ppu_addr[4:0])] <= i_ppu_data_out;
            end

            if (i_ppu_data_wr && (w_ppu_addr >= 14'h2000) && (w_ppu_addr <= 14'h2FFF)) begin
                r_nametable[w_ppu_nt_addr] <= i_ppu_data_out;
            end

            if (i_oam_wr) begin
                r_oam[i_oam_addr] <= i_oam_data;
            end

            if (r_h == (H_TOTAL - 1)) begin
                r_h <= 10'd0;
                if (r_v == (V_TOTAL - 1))
                    r_v <= 10'd0;
                else
                    r_v <= r_v + 10'd1;
            end else begin
                r_h <= r_h + 10'd1;
            end

            if (r_v == 10'd522 && r_h == 10'd0)
                r_v_frame <= w_t_reg;

            if (r_v < NES_WIN_H && r_v[0] == 1'b0) begin
                if (r_h == NES_X_OFF) begin
                    r_v_scanline <= {r_v_frame[14:11], w_t_reg[10], r_v_frame[9:5], w_t_reg[4:0]};
                    r_fine_x     <= i_ppu_scroll_x[2:0];
                end

                if (r_h == NES_X_END) begin
                    if (r_v_frame[14:12] < 3'd7) begin
                        r_v_frame[14:12] <= r_v_frame[14:12] + 3'd1;
                    end else begin
                        r_v_frame[14:12] <= 3'd0;
                        if (r_v_frame[9:5] == 5'd29) begin
                            r_v_frame[9:5] <= 5'd0;
                            r_v_frame[11]  <= ~r_v_frame[11];
                        end else if (r_v_frame[9:5] == 5'd31) begin
                            r_v_frame[9:5] <= 5'd0;
                        end else begin
                            r_v_frame[9:5] <= r_v_frame[9:5] + 5'd1;
                        end
                    end
                end
            end
        end
    end
`endif

endmodule
