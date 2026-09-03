//--------------------------------------------------------------------------------------
// File:        nes_2c02_background.sv
// Module:      nes_2c02_background
// Description: Native-coordinate 2C02 background pixel producer.
//              This reference path advances with the external 2C02 dot state and
//              writes one 256x240 RGB pixel per visible PPU dot. It intentionally
//              keeps storage local so the simulation reference can evolve separately
//              from the legacy VGA bring-up renderer.
//--------------------------------------------------------------------------------------
`default_nettype none
`include "nes_chr_rom_data.svh"

module nes_2c02_background #(
    parameter integer CHR_STORAGE_BANKS = 1
)(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ppu_tick,
    input  wire [8:0]  i_dot,
    input  wire [8:0]  i_scanline,
    input  wire        i_visible,
    input  wire [7:0]  i_ppu_ctrl,
    input  wire [7:0]  i_ppu_mask,
    input  wire [7:0]  i_scroll_x,
    input  wire [7:0]  i_scroll_y,
    input  wire [1:0]  i_mirror_mode,
    input  wire        i_mapper1_active,
    input  wire        i_chr_4k_mode,
    input  wire [4:0]  i_chr_bank0,
    input  wire [4:0]  i_chr_bank1,
    input  wire [4:0]  i_mapper3_chr_bank,
    input  wire        i_mapper3_active,
    input  wire        i_ppu_dat_wr,
    input  wire [13:0] i_ppu_adr,
    input  wire [7:0]  i_ppu_dat_out,
    input  wire        i_oam_wr,
    input  wire [7:0]  i_oam_adr,
    input  wire [7:0]  i_oam_dat,
    output logic       o_pixel_valid,
    output logic [7:0] o_pixel_x,
    output logic [7:0] o_pixel_y,
    output logic [23:0] o_pixel_rgb,
    output logic        o_sprite0_hit,
    output logic        o_sprite_overflow
);

    logic [7:0] r_chr [0:(CHR_STORAGE_BANKS * 8192) - 1];
    logic [7:0] r_nametable [0:2047];
    logic [7:0] r_palette [0:31];
    logic [7:0] r_oam [0:255];
    logic [7:0] w_tile;
    logic [7:0] w_attribute;
    logic [1:0] w_palette_select;
    logic [4:0] w_palette_address;
    logic [5:0] w_palette_index;
    logic [17:0] w_chr_address;
    logic [1:0] w_nametable_page;
    logic [10:0] w_nametable_address;
    logic [4:0] w_coarse_x;
    logic [4:0] w_coarse_y;
    logic [2:0] w_fine_x;
    logic [2:0] w_fine_y;
    logic [7:0] w_pattern_low;
    logic [7:0] w_pattern_high;
    logic       w_bg_opaque;
    logic       w_sprite_opaque;
    logic       w_sprite_behind_bg;

    function automatic [0:0] f_page(input [1:0] raw_page);
        begin
            if (i_mapper1_active) begin
                case (i_mirror_mode)
                    2'b00: f_page = 1'b0;
                    2'b01: f_page = 1'b1;
                    2'b10: f_page = raw_page[0];
                    default: f_page = raw_page[1];
                endcase
            end else begin
                f_page = `NES_CART_MIRROR_VERTICAL ? raw_page[0] : raw_page[1];
            end
        end
    endfunction

    function automatic [23:0] f_rgb(input [5:0] index);
        begin
            case (index)
                6'h00: f_rgb = 24'h757575;
                6'h01: f_rgb = 24'h271B8F;
                6'h02: f_rgb = 24'h0000AB;
                6'h03: f_rgb = 24'h47009F;
                6'h10: f_rgb = 24'hBCBCBC;
                6'h20: f_rgb = 24'hFFFFFF;
                6'h21: f_rgb = 24'h3FBFFF;
                6'h22: f_rgb = 24'h5F97FF;
                6'h30: f_rgb = 24'hFFFFFF;
                default: f_rgb = 24'h000000;
            endcase
        end
    endfunction

    function automatic [23:0] f_rgb_masked(input [5:0] index, input [7:0] mask);
        reg [23:0] rgb;
        reg [7:0] red;
        reg [7:0] green;
        reg [7:0] blue;
        begin
            rgb = f_rgb(mask[0] ? {index[5:2], 2'b00} : index);
            red = rgb[23:16];
            green = rgb[15:8];
            blue = rgb[7:0];
            if (mask[5]) begin
                green = (green * 10'd3) >> 2;
                blue = (blue * 10'd3) >> 2;
            end
            if (mask[6]) begin
                red = (red * 10'd3) >> 2;
                blue = (blue * 10'd3) >> 2;
            end
            if (mask[7]) begin
                red = (red * 10'd3) >> 2;
                green = (green * 10'd3) >> 2;
            end
            f_rgb_masked = {red, green, blue};
        end
    endfunction

    always_comb begin
        w_coarse_x = (i_scroll_x[7:3] + i_dot[8:3]) & 5'h1F;
        w_coarse_y = (i_scroll_y[7:3] + (i_scanline[7:3])) & 5'h1F;
        w_fine_x = i_scroll_x[2:0] + i_dot[2:0];
        w_fine_y = i_scroll_y[2:0] + i_scanline[2:0];
        w_nametable_page = {i_ppu_ctrl[1] ^ (w_coarse_y >= 5'd30),
                             i_ppu_ctrl[0] ^ (w_coarse_x[4] != 1'b0)};
        w_nametable_address = {f_page(w_nametable_page), w_coarse_y[4:0], w_coarse_x[4:0]};
        w_tile = r_nametable[w_nametable_address];
        w_attribute = r_nametable[{f_page(w_nametable_page), 3'b111,
                                   w_coarse_y[4:2], w_coarse_x[4:2]}];
        case ({w_coarse_y[1], w_coarse_x[1]})
            2'b00: w_palette_select = w_attribute[1:0];
            2'b01: w_palette_select = w_attribute[3:2];
            2'b10: w_palette_select = w_attribute[5:4];
            default: w_palette_select = w_attribute[7:6];
        endcase
        w_palette_index = {w_palette_select, 2'b00};
        w_chr_address = i_mapper3_active ?
                        {i_mapper3_chr_bank, 1'b0, w_tile, 4'b0000} :
                i_mapper1_active ?
                        (i_chr_4k_mode ?
                         (i_ppu_ctrl[4] ? {i_chr_bank1, w_tile, 4'b0000} :
                                          {i_chr_bank0, w_tile, 4'b0000}) :
                         {i_chr_bank0[4:1], i_ppu_ctrl[4], w_tile, 4'b0000}) :
                        {3'b000, i_ppu_ctrl[4], w_tile, 4'b0000};
        w_chr_address = w_chr_address + {14'b0, w_fine_y};
        w_pattern_low = r_chr[w_chr_address];
        w_pattern_high = r_chr[w_chr_address + 17'd8];
        w_bg_opaque = ({w_pattern_high[7-w_fine_x], w_pattern_low[7-w_fine_x]} != 2'b00);
        w_palette_address = w_palette_index +
                            {3'b000, {w_pattern_high[7-w_fine_x], w_pattern_low[7-w_fine_x]}};
        o_pixel_valid = i_ppu_tick && i_visible && i_ppu_mask[3];
        o_pixel_x = i_dot - 9'd1;
        o_pixel_y = i_scanline[7:0];
        o_pixel_rgb = f_rgb_masked(r_palette[w_palette_address][5:0], i_ppu_mask);
        o_sprite0_hit = 1'b0;
        o_sprite_overflow = 1'b0;
        w_sprite_opaque = 1'b0;
        w_sprite_behind_bg = 1'b0;
        begin : sprite_select
            integer sprite_index;
            integer sprite_count;
            integer sprite_row;
            integer sprite_column;
            integer sprite_pattern_address;
            logic [7:0] sprite_y;
            logic [7:0] sprite_tile;
            logic [7:0] sprite_attribute;
            logic [7:0] sprite_x;
            logic [1:0] sprite_bits;
            logic [23:0] sprite_rgb;
            sprite_count = 0;
            for (sprite_index = 0; sprite_index < 64; sprite_index = sprite_index + 1) begin
                sprite_y = r_oam[sprite_index * 4];
                sprite_tile = r_oam[sprite_index * 4 + 1];
                sprite_attribute = r_oam[sprite_index * 4 + 2];
                sprite_x = r_oam[sprite_index * 4 + 3];
                if ((i_scanline >= sprite_y + 1) &&
                    (i_scanline < sprite_y + 1 + (i_ppu_ctrl[5] ? 16 : 8)) &&
                    (i_dot >= sprite_x + 1) && (i_dot < sprite_x + 9)) begin
                    if (sprite_count < 8) begin
                        sprite_count = sprite_count + 1;
                        sprite_row = i_scanline - sprite_y - 1;
                        sprite_column = i_dot - sprite_x - 1;
                        if (sprite_attribute[7]) sprite_row = (i_ppu_ctrl[5] ? 15 : 7) - sprite_row;
                        if (sprite_attribute[6]) sprite_column = 7 - sprite_column;
                        if (i_ppu_ctrl[5])
                            sprite_pattern_address = (i_mapper1_active ?
                                ((sprite_tile[0] ? i_chr_bank1 : i_chr_bank0) << 12) : 0) +
                                ((sprite_tile & 8'hFE) << 4) + ((sprite_row & 8) << 1) + (sprite_row & 7);
                        else
                            sprite_pattern_address = (i_mapper1_active ?
                                (i_ppu_ctrl[3] ? (i_chr_bank1 << 12) : (i_chr_bank0 << 12)) :
                                (i_ppu_ctrl[3] ? 17'h01000 : 17'h00000)) +
                                (sprite_tile << 4) + (sprite_row & 7);
                        if (i_mapper3_active)
                            sprite_pattern_address = (i_mapper3_chr_bank << 13) +
                                                     (sprite_tile << 4) + (sprite_row & 7);
                        sprite_bits = {r_chr[sprite_pattern_address + 8][7-sprite_column],
                                       r_chr[sprite_pattern_address][7-sprite_column]};
                        if ((sprite_bits != 2'b00) && !w_sprite_opaque) begin
                            w_sprite_opaque = 1'b1;
                            w_sprite_behind_bg = sprite_attribute[5];
                            sprite_rgb = f_rgb_masked(r_palette[5'h10 +
                                {sprite_attribute[1:0], sprite_bits}][5:0], i_ppu_mask);
                            if (!sprite_attribute[5] || !w_bg_opaque)
                                o_pixel_rgb = sprite_rgb;
                        end
                        if ((sprite_index == 0) && (sprite_bits != 2'b00) && w_bg_opaque &&
                            i_ppu_mask[3] && i_ppu_mask[4] && (i_dot != 9'd256))
                            o_sprite0_hit = 1'b1;
                    end else begin
                        o_sprite_overflow = 1'b1;
                    end
                end
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h2000) && (i_ppu_adr <= 14'h2FFF))
            r_nametable[{f_page(i_ppu_adr[11:10]), i_ppu_adr[9:0]}] <= i_ppu_dat_out;
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h3F00) && (i_ppu_adr <= 14'h3FFF))
            r_palette[i_ppu_adr[4:0]] <= i_ppu_dat_out;
        if (i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (i_ppu_adr <= 14'h1FFF))
            r_chr[i_ppu_adr] <= i_ppu_dat_out;
        if (i_oam_wr)
            r_oam[i_oam_adr] <= i_oam_dat;
    end

endmodule
`default_nettype wire