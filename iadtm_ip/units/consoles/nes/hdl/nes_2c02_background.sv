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
    parameter integer CHR_STORAGE_BANKS = 1,
    parameter bit FOUR_SCREEN = `NES_CART_FOUR_SCREEN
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
    logic [7:0] r_nametable [0:(FOUR_SCREEN ? 4095 : 2047)];
    logic [7:0] r_palette [0:31];
    logic [7:0] r_oam [0:255];
    logic [7:0] w_tile;
    logic [7:0] w_attribute;
    logic [1:0] w_palette_select;
    logic [4:0] w_palette_address;
    logic [5:0] w_palette_index;
    logic [17:0] w_chr_address;
    logic [1:0] w_nametable_page;
    logic [11:0] w_nametable_address;
    logic [4:0] w_coarse_x;
    logic [4:0] w_coarse_y;
    logic [2:0] w_fine_x;
    logic [2:0] w_fine_y;
    logic [7:0] w_pattern_low;
    logic [7:0] w_pattern_high;
    logic       w_bg_opaque;
    logic       w_bg_visible;
    logic       w_sprite_opaque;
    logic       w_sprite_behind_bg;
    logic       w_sprite0_hit_event;
    logic       r_sprite0_hit_status;
    wire [7:0]  w_eval_oam_data;
    wire [7:0]  w_secondary_oam_data;
    wire [6:0]  w_eval_n;
    wire [1:0]  w_eval_m;

    nes_2c02_sprite_eval u_sprite_eval (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_ppu_tick(i_ppu_tick),
        .i_dot(i_dot), .i_scanline(i_scanline),
        .i_rendering_enabled(i_ppu_mask[3] || i_ppu_mask[4]),
        .i_sprite_16(i_ppu_ctrl[5]), .i_oam_wr(i_oam_wr),
        .i_oam_adr(i_oam_adr), .i_oam_dat(i_oam_dat),
        .i_cpu_oam_adr(i_oam_adr), .i_secondary_adr(5'd0),
        .o_cpu_oam_dat(w_eval_oam_data),
        .o_secondary_dat(w_secondary_oam_data),
        .o_sprite_overflow(o_sprite_overflow),
        .o_eval_n(w_eval_n), .o_eval_m(w_eval_m)
    );

    function automatic [1:0] f_page(input [1:0] raw_page);
        begin
            if (FOUR_SCREEN)
                f_page = raw_page;
            else if (i_mapper1_active) begin
                case (i_mirror_mode)
                    2'b00: f_page = 2'b00;
                    2'b01: f_page = 2'b01;
                    2'b10: f_page = {1'b0, raw_page[0]};
                    default: f_page = {1'b0, raw_page[1]};
                endcase
            end else
                f_page = {1'b0, `NES_CART_MIRROR_VERTICAL ? raw_page[0] : raw_page[1]};
        end
    endfunction

    function automatic [4:0] f_palette_address(input [4:0] raw_address);
        begin
            case (raw_address)
                5'h10: f_palette_address = 5'h00;
                5'h14: f_palette_address = 5'h04;
                5'h18: f_palette_address = 5'h08;
                5'h1C: f_palette_address = 5'h0C;
                default: f_palette_address = raw_address;
            endcase
        end
    endfunction

    function automatic [23:0] f_rgb(input [5:0] index);
        begin
            case (index)
                6'h00: f_rgb = 24'h757575;
                6'h01: f_rgb = 24'h271B8F;
                6'h02: f_rgb = 24'h0000AB;
                6'h03: f_rgb = 24'h47009F;
                6'h04: f_rgb = 24'h8F0077;
                6'h05: f_rgb = 24'hAB0013;
                6'h06: f_rgb = 24'hA70000;
                6'h07: f_rgb = 24'h7F0B00;
                6'h08: f_rgb = 24'h432F00;
                6'h09: f_rgb = 24'h004700;
                6'h0A: f_rgb = 24'h005100;
                6'h0B: f_rgb = 24'h003F17;
                6'h0C: f_rgb = 24'h1B3F5F;
                6'h0D, 6'h0E, 6'h0F: f_rgb = 24'h000000;
                6'h10: f_rgb = 24'hBCBCBC;
                6'h11: f_rgb = 24'h0073EF;
                6'h12: f_rgb = 24'h233BEF;
                6'h13: f_rgb = 24'h8300F3;
                6'h14: f_rgb = 24'hBF00BF;
                6'h15: f_rgb = 24'hE7005B;
                6'h16: f_rgb = 24'hDB2B00;
                6'h17: f_rgb = 24'hCB4F0F;
                6'h18: f_rgb = 24'h8B7300;
                6'h19: f_rgb = 24'h009700;
                6'h1A: f_rgb = 24'h00AB00;
                6'h1B: f_rgb = 24'h00933B;
                6'h1C: f_rgb = 24'h00838B;
                6'h1D, 6'h1E, 6'h1F: f_rgb = 24'h000000;
                6'h20: f_rgb = 24'hFFFFFF;
                6'h21: f_rgb = 24'h3FBFFF;
                6'h22: f_rgb = 24'h5F97FF;
                6'h23: f_rgb = 24'hA78BFD;
                6'h24: f_rgb = 24'hF77BFF;
                6'h25: f_rgb = 24'hFF77B7;
                6'h26: f_rgb = 24'hFF7763;
                6'h27: f_rgb = 24'hFF9B3B;
                6'h28: f_rgb = 24'hF3BF3F;
                6'h29: f_rgb = 24'h83D313;
                6'h2A: f_rgb = 24'h4FDF4B;
                6'h2B: f_rgb = 24'h58F898;
                6'h2C: f_rgb = 24'h00EBDB;
                6'h2D, 6'h2E, 6'h2F: f_rgb = 24'h000000;
                6'h30: f_rgb = 24'hFFFFFF;
                6'h31: f_rgb = 24'hABE7FF;
                6'h32: f_rgb = 24'hC7D7FF;
                6'h33: f_rgb = 24'hD7CBFF;
                6'h34: f_rgb = 24'hFFC7FF;
                6'h35: f_rgb = 24'hFFC7DB;
                6'h36: f_rgb = 24'hFFBFB3;
                6'h37: f_rgb = 24'hFFDBAB;
                6'h38: f_rgb = 24'hFFE7A3;
                6'h39: f_rgb = 24'hE3FFA3;
                6'h3A: f_rgb = 24'hABF3BF;
                6'h3B: f_rgb = 24'hB3FFCF;
                6'h3C: f_rgb = 24'h9FFFF3;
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
        w_bg_visible = i_ppu_mask[3] && ((i_dot > 9'd8) || i_ppu_mask[1]);
        o_pixel_valid = i_ppu_tick && i_visible;
        o_pixel_x = i_dot - 9'd1;
        o_pixel_y = i_scanline[7:0];
        o_pixel_rgb = f_rgb_masked(r_palette[f_palette_address(
                     w_bg_visible && w_bg_opaque ? w_palette_address : 5'h00)][5:0],
                     i_ppu_mask);
        w_sprite0_hit_event = 1'b0;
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
                    (i_scanline < sprite_y + 1 + (i_ppu_ctrl[5] ? 16 : 8))) begin
                    if (sprite_count < 8) begin
                        sprite_count = sprite_count + 1;
                        if ((i_dot >= sprite_x + 1) && (i_dot < sprite_x + 9) &&
                            i_ppu_mask[4] && ((i_dot > 9'd8) || i_ppu_mask[2])) begin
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
                                sprite_rgb = f_rgb_masked(r_palette[f_palette_address(5'h10 +
                                    {sprite_attribute[1:0], sprite_bits})][5:0], i_ppu_mask);
                                if (!sprite_attribute[5] || !(w_bg_visible && w_bg_opaque))
                                    o_pixel_rgb = sprite_rgb;
                            end
                            if ((sprite_index == 0) && (sprite_bits != 2'b00) &&
                                w_bg_visible && w_bg_opaque && (i_dot != 9'd256))
                                w_sprite0_hit_event = 1'b1;
                        end
                    end
                end
            end
        end
    end

    assign o_sprite0_hit = r_sprite0_hit_status | w_sprite0_hit_event;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_sprite0_hit_status <= 1'b0;
        else if (i_ppu_tick && (i_scanline == 9'd261) && (i_dot == 9'd1))
            r_sprite0_hit_status <= 1'b0;
        else if (i_ppu_tick && w_sprite0_hit_event)
            r_sprite0_hit_status <= 1'b1;
    end

    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h2000) && (i_ppu_adr <= 14'h2FFF))
            r_nametable[{f_page(i_ppu_adr[11:10]), i_ppu_adr[9:0]}] <= i_ppu_dat_out;
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h3F00) && (i_ppu_adr <= 14'h3FFF))
            r_palette[f_palette_address(i_ppu_adr[4:0])] <= i_ppu_dat_out;
        if (i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (i_ppu_adr <= 14'h1FFF))
            r_chr[i_ppu_adr] <= i_ppu_dat_out;
        if (i_oam_wr)
            r_oam[i_oam_adr] <= i_oam_dat;
    end

endmodule
`default_nettype wire
