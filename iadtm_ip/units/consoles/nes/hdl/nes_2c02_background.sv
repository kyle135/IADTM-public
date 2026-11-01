//--------------------------------------------------------------------------------------
// File:        nes_2c02_background.sv
// Module:      nes_2c02_background
// Description: Native-coordinate 2C02 background and sprite pixel producer.
//              This reference path advances with the external 2C02 dot state and
//              writes one 256x240 RGB pixel per visible PPU dot. It intentionally
//              keeps storage local so the simulation reference can evolve separately
//              from the legacy VGA bring-up renderer.
//
//              Every memory is read synchronously, so the nametable, pattern and
//              OAM storage map to RAM instead of registers:
//                - A pixel takes two clocks. The nametable is read in the first and
//                  the pattern table in the second, so every output is two clocks
//                  behind i_dot / i_scanline.
//                - Sprites are prepared one scanline ahead. From dot 65 the OAM is
//                  scanned for the first eight sprites on the next scanline, and
//                  from dot 257 their pattern bytes are fetched. The prepared set
//                  takes effect at dot 0.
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

    typedef enum logic [2:0] {
        SPRITE_IDLE      = 3'd0,
        SPRITE_READ_Y    = 3'd1,    // Y of the first sprite requested
        SPRITE_CHECK_Y   = 3'd2,    // Y available: in range on the next scanline?
        SPRITE_TILE      = 3'd3,    // Tile available
        SPRITE_ATTRIBUTE = 3'd4,    // Attribute available
        SPRITE_X         = 3'd5     // X available: the sprite is complete
    } sprite_state_t;

    localparam integer CHR_ADDRESS_WIDTH = $clog2(CHR_STORAGE_BANKS * 8192);

    logic [7:0] r_chr [0:(CHR_STORAGE_BANKS * 8192) - 1];
    logic [7:0] r_nametable [0:(FOUR_SCREEN ? 4095 : 2047)];
    logic [7:0] r_palette [0:31];
    logic [7:0] r_oam [0:255];
    // Clock 1: nametable address from the dot inputs
    logic [4:0]  w_coarse_x;
    logic [4:0]  w_coarse_y;
    logic [2:0]  w_fine_x;
    logic [2:0]  w_fine_y;
    logic [1:0]  w_nametable_page;
    logic [11:0] w_nametable_address;
    logic [11:0] w_attribute_address;
    // Clock 2: nametable data and pattern address
    logic [7:0]  r_tile;
    logic [7:0]  r_attribute;
    logic [2:0]  r1_fine_x;
    logic [2:0]  r1_fine_y;
    logic [1:0]  r1_quadrant;
    logic [8:0]  r1_dot;
    logic [8:0]  r1_scanline;
    logic        r1_tick;
    logic        r1_visible;
    logic [7:0]  r1_ppu_mask;
    logic        r1_pattern_table;
    logic        r1_mapper1_active;
    logic        r1_chr_4k_mode;
    logic [4:0]  r1_chr_bank0;
    logic [4:0]  r1_chr_bank1;
    logic [4:0]  r1_mapper3_chr_bank;
    logic        r1_mapper3_active;
    logic [1:0]  w_palette_select;
    logic [17:0] w_chr_address;
    logic [17:0] w_chr_address_high;
    // Clock 3: pattern data and pixel composition
    logic [CHR_ADDRESS_WIDTH-1:0] r_chr_address_low;
    logic [CHR_ADDRESS_WIDTH-1:0] r_chr_address_high;
    logic [7:0]  w_pattern_low;
    logic [7:0]  w_pattern_high;
    logic [2:0]  r2_fine_x;
    logic [1:0]  r2_palette_select;
    logic [8:0]  r2_dot;
    logic [8:0]  r2_scanline;
    logic        r2_tick;
    logic        r2_visible;
    logic [7:0]  r2_ppu_mask;
    logic [1:0]  w_bg_bits;
    logic        w_bg_opaque;
    logic        w_bg_visible;
    logic [4:0]  w_palette_address;
    logic [4:0]  w_pixel_palette_address;
    logic [2:0]  w_sprite_column;
    logic [1:0]  w_sprite_bits;
    logic [3:0]  w_sprite_palette;
    logic        w_sprite_opaque;
    logic        w_sprite_behind_bg;
    logic        w_sprite0_hit_event;
    logic        r_sprite0_hit_status;
    // Sprite evaluation for the next scanline
    sprite_state_t r_sprite_state;
    logic [8:0]  r_target_scanline;
    logic [5:0]  r_eval_index;
    logic [3:0]  r_eval_count;
    logic [7:0]  r_eval_y;
    logic [7:0]  r_eval_tile;
    logic [7:0]  r_eval_attribute;
    logic [7:0]  r_oam_data;
    logic [7:0]  w_oam_read_address;
    logic [8:0]  w_eval_top;
    logic        w_eval_in_range;
    // Sprite pattern fetch for the next scanline
    logic        r_fetch_active;
    logic [3:0]  r_fetch_step;
    logic        r_fetch_data_valid;
    logic [3:0]  r_fetch_data_step;
    logic [CHR_ADDRESS_WIDTH-1:0] r_chr_address_sprite;
    logic [7:0]  w_sprite_pattern;
    logic [2:0]  w_fetch_slot;
    logic [3:0]  w_fetch_row;
    logic [17:0] w_sprite_chr_address;
    // Sprites prepared for the next scanline
    logic [7:0]  r_next_y [0:7];
    logic [7:0]  r_next_tile [0:7];
    logic [7:0]  r_next_attribute [0:7];
    logic [7:0]  r_next_x [0:7];
    logic [7:0]  r_next_pattern_low [0:7];
    logic [7:0]  r_next_pattern_high [0:7];
    logic [7:0]  r_next_valid;
    logic        r_next_sprite0;
    // Sprites on the current scanline
    logic [7:0]  r_slot_attribute [0:7];
    logic [7:0]  r_slot_x [0:7];
    logic [7:0]  r_slot_pattern_low [0:7];
    logic [7:0]  r_slot_pattern_high [0:7];
    logic [7:0]  r_slot_valid;
    logic        r_slot_sprite0;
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

    //-----------------------------------------------------------------------------------
    // Clock 1: nametable and attribute addresses
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_coarse_x = (i_scroll_x[7:3] + i_dot[8:3]) & 5'h1F;
        w_coarse_y = (i_scroll_y[7:3] + (i_scanline[7:3])) & 5'h1F;
        w_fine_x = i_scroll_x[2:0] + i_dot[2:0];
        w_fine_y = i_scroll_y[2:0] + i_scanline[2:0];
        w_nametable_page = {i_ppu_ctrl[1] ^ (w_coarse_y >= 5'd30),
                             i_ppu_ctrl[0] ^ (w_coarse_x[4] != 1'b0)};
        w_nametable_address = {f_page(w_nametable_page), w_coarse_y[4:0], w_coarse_x[4:0]};
        w_attribute_address = {f_page(w_nametable_page), 4'b1111,
                               w_coarse_y[4:2], w_coarse_x[4:2]};
    end

    //-----------------------------------------------------------------------------------
    // Clock 2: palette select and background pattern address
    //-----------------------------------------------------------------------------------
    always_comb begin
        case (r1_quadrant)
            2'b00: w_palette_select = r_attribute[1:0];
            2'b01: w_palette_select = r_attribute[3:2];
            2'b10: w_palette_select = r_attribute[5:4];
            default: w_palette_select = r_attribute[7:6];
        endcase
        w_chr_address = r1_mapper3_active ?
                        {r1_mapper3_chr_bank, 1'b0, r_tile, 4'b0000} :
                r1_mapper1_active ?
                        (r1_chr_4k_mode ?
                         (r1_pattern_table ? {r1_chr_bank1, r_tile, 4'b0000} :
                                             {r1_chr_bank0, r_tile, 4'b0000}) :
                         {r1_chr_bank0[4:1], r1_pattern_table, r_tile, 4'b0000}) :
                        {3'b000, r1_pattern_table, r_tile, 4'b0000};
        w_chr_address = w_chr_address + {14'b0, r1_fine_y};
        w_chr_address_high = w_chr_address + 18'd8;
    end

    //-----------------------------------------------------------------------------------
    // Clock 3: background and sprite pixel composition
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_bg_bits = {w_pattern_high[3'd7 - r2_fine_x], w_pattern_low[3'd7 - r2_fine_x]};
        w_bg_opaque = (w_bg_bits != 2'b00);
        w_palette_address = {1'b0, r2_palette_select, w_bg_bits};
        w_bg_visible = r2_ppu_mask[3] && ((r2_dot > 9'd8) || r2_ppu_mask[1]);
        o_pixel_valid = r2_tick && r2_visible;
        o_pixel_x = r2_dot[7:0] - 8'd1;
        o_pixel_y = r2_scanline[7:0];
        w_sprite0_hit_event = 1'b0;
        w_sprite_opaque = 1'b0;
        w_sprite_behind_bg = 1'b0;
        w_sprite_palette = 4'h0;
        w_sprite_column = 3'd0;
        w_sprite_bits = 2'b00;
        // The slots hold the first eight sprites of the scanline in OAM order, so
        // the first opaque one has priority.
        for (int slot = 0; slot < 8; slot = slot + 1) begin
            if (r_slot_valid[slot] &&
                ({1'b0, r2_dot} >= ({2'b00, r_slot_x[slot]} + 10'd1)) &&
                ({1'b0, r2_dot} < ({2'b00, r_slot_x[slot]} + 10'd9)) &&
                r2_ppu_mask[4] && ((r2_dot > 9'd8) || r2_ppu_mask[2])) begin
                w_sprite_column = r2_dot[2:0] - r_slot_x[slot][2:0] - 3'd1;
                if (r_slot_attribute[slot][6]) w_sprite_column = 3'd7 - w_sprite_column;
                w_sprite_bits = {r_slot_pattern_high[slot][3'd7 - w_sprite_column],
                                 r_slot_pattern_low[slot][3'd7 - w_sprite_column]};
                if ((w_sprite_bits != 2'b00) && !w_sprite_opaque) begin
                    w_sprite_opaque = 1'b1;
                    w_sprite_behind_bg = r_slot_attribute[slot][5];
                    w_sprite_palette = {r_slot_attribute[slot][1:0], w_sprite_bits};
                end
                if ((slot == 0) && r_slot_sprite0 && (w_sprite_bits != 2'b00) &&
                    r2_visible && (r2_dot <= 9'd255) &&
                    w_bg_visible && w_bg_opaque)
                    w_sprite0_hit_event = 1'b1;
            end
        end
        if (w_sprite_opaque && (!w_sprite_behind_bg || !(w_bg_visible && w_bg_opaque)))
            w_pixel_palette_address = f_palette_address({1'b1, w_sprite_palette});
        else
            w_pixel_palette_address = f_palette_address(
                                      w_bg_visible && w_bg_opaque ? w_palette_address : 5'h00);
        o_pixel_rgb = f_rgb_masked(r_palette[w_pixel_palette_address][5:0], r2_ppu_mask);
    end

    assign o_sprite0_hit = r_sprite0_hit_status | w_sprite0_hit_event;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r1_tick <= 1'b0;
            r1_visible <= 1'b0;
            r2_tick <= 1'b0;
            r2_visible <= 1'b0;
        end else begin
            r1_tick <= i_ppu_tick;
            r1_visible <= i_visible;
            r2_tick <= r1_tick;
            r2_visible <= r1_visible;
        end
    end

    always_ff @(posedge i_clk) begin
        r1_fine_x <= w_fine_x;
        r1_fine_y <= w_fine_y;
        r1_quadrant <= {w_coarse_y[1], w_coarse_x[1]};
        r1_dot <= i_dot;
        r1_scanline <= i_scanline;
        r1_ppu_mask <= i_ppu_mask;
        r1_pattern_table <= i_ppu_ctrl[4];
        r1_mapper1_active <= i_mapper1_active;
        r1_chr_4k_mode <= i_chr_4k_mode;
        r1_chr_bank0 <= i_chr_bank0;
        r1_chr_bank1 <= i_chr_bank1;
        r1_mapper3_chr_bank <= i_mapper3_chr_bank;
        r1_mapper3_active <= i_mapper3_active;
        r2_fine_x <= r1_fine_x;
        r2_palette_select <= w_palette_select;
        r2_dot <= r1_dot;
        r2_scanline <= r1_scanline;
        r2_ppu_mask <= r1_ppu_mask;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_sprite0_hit_status <= 1'b0;
        else if (r2_tick && (r2_scanline == 9'd261) && (r2_dot == 9'd1))
            r_sprite0_hit_status <= 1'b0;
        else if (r2_tick && w_sprite0_hit_event)
            r_sprite0_hit_status <= 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Sprite evaluation: one OAM byte per clock. A sprite that is not on the next
    // scanline costs one clock and one that is costs four, so the worst case
    // (64 + 3 * 8 clocks) ends well before the pattern fetch starts at dot 257.
    //-----------------------------------------------------------------------------------
    assign w_eval_top = {1'b0, r_oam_data} + 9'd1;
    assign w_eval_in_range = (r_target_scanline >= w_eval_top) &&
                             (r_target_scanline < (w_eval_top + (i_ppu_ctrl[5] ? 9'd16 : 9'd8)));

    always_comb begin
        case (r_sprite_state)
            SPRITE_CHECK_Y:
                w_oam_read_address = (w_eval_in_range && (r_eval_count < 4'd8)) ?
                                     {r_eval_index, 2'd1} : {r_eval_index + 6'd1, 2'd0};
            SPRITE_TILE:      w_oam_read_address = {r_eval_index, 2'd2};
            SPRITE_ATTRIBUTE: w_oam_read_address = {r_eval_index, 2'd3};
            SPRITE_X:         w_oam_read_address = {r_eval_index + 6'd1, 2'd0};
            default:          w_oam_read_address = {r_eval_index, 2'd0};
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_sprite_state <= SPRITE_IDLE;
            r_target_scanline <= 9'd0;
            r_eval_index <= 6'd0;
            r_eval_count <= 4'd0;
            r_next_valid <= 8'h00;
            r_next_sprite0 <= 1'b0;
            r_slot_valid <= 8'h00;
            r_slot_sprite0 <= 1'b0;
            r_fetch_active <= 1'b0;
            r_fetch_step <= 4'd0;
            r_fetch_data_valid <= 1'b0;
            r_fetch_data_step <= 4'd0;
        end else begin
            if (i_ppu_tick && (i_dot == 9'd0)) begin
                r_slot_valid <= r_next_valid;
                r_slot_sprite0 <= r_next_sprite0;
            end

            if (i_ppu_tick && (i_dot == 9'd65)) begin
                r_sprite_state <= SPRITE_READ_Y;
                r_target_scanline <= (i_scanline == 9'd261) ? 9'd0 : (i_scanline + 9'd1);
                r_eval_index <= 6'd0;
                r_eval_count <= 4'd0;
                r_next_valid <= 8'h00;
                r_next_sprite0 <= 1'b0;
            end else begin
                case (r_sprite_state)
                    SPRITE_READ_Y:
                        r_sprite_state <= SPRITE_CHECK_Y;
                    SPRITE_CHECK_Y: begin
                        if (w_eval_in_range && (r_eval_count < 4'd8))
                            r_sprite_state <= SPRITE_TILE;
                        else if (r_eval_index == 6'd63)
                            r_sprite_state <= SPRITE_IDLE;
                        else
                            r_eval_index <= r_eval_index + 6'd1;
                    end
                    SPRITE_TILE:
                        r_sprite_state <= SPRITE_ATTRIBUTE;
                    SPRITE_ATTRIBUTE:
                        r_sprite_state <= SPRITE_X;
                    SPRITE_X: begin
                        r_next_valid[r_eval_count[2:0]] <= 1'b1;
                        if (r_eval_index == 6'd0)
                            r_next_sprite0 <= 1'b1;
                        r_eval_count <= r_eval_count + 4'd1;
                        if ((r_eval_index == 6'd63) || (r_eval_count == 4'd7)) begin
                            r_sprite_state <= SPRITE_IDLE;
                        end else begin
                            r_eval_index <= r_eval_index + 6'd1;
                            r_sprite_state <= SPRITE_CHECK_Y;
                        end
                    end
                    default:
                        r_sprite_state <= SPRITE_IDLE;
                endcase
            end

            // Pattern fetch: two reads per slot, the low plane and then the high.
            if (i_ppu_tick && (i_dot == 9'd257)) begin
                r_fetch_active <= 1'b1;
                r_fetch_step <= 4'd0;
            end else if (r_fetch_active) begin
                if (r_fetch_step == 4'd15)
                    r_fetch_active <= 1'b0;
                r_fetch_step <= r_fetch_step + 4'd1;
            end
            r_fetch_data_valid <= r_fetch_active;
            r_fetch_data_step <= r_fetch_step;
        end
    end

    always_ff @(posedge i_clk) begin
        if (r_sprite_state == SPRITE_CHECK_Y)
            r_eval_y <= r_oam_data;
        if (r_sprite_state == SPRITE_TILE)
            r_eval_tile <= r_oam_data;
        if (r_sprite_state == SPRITE_ATTRIBUTE)
            r_eval_attribute <= r_oam_data;
        if (r_sprite_state == SPRITE_X) begin
            r_next_y[r_eval_count[2:0]] <= r_eval_y;
            r_next_tile[r_eval_count[2:0]] <= r_eval_tile;
            r_next_attribute[r_eval_count[2:0]] <= r_eval_attribute;
            r_next_x[r_eval_count[2:0]] <= r_oam_data;
        end
        if (r_fetch_data_valid) begin
            if (r_fetch_data_step[0])
                r_next_pattern_high[r_fetch_data_step[3:1]] <= w_sprite_pattern;
            else
                r_next_pattern_low[r_fetch_data_step[3:1]] <= w_sprite_pattern;
        end
        if (i_ppu_tick && (i_dot == 9'd0)) begin
            for (int slot = 0; slot < 8; slot = slot + 1) begin
                r_slot_attribute[slot] <= r_next_attribute[slot];
                r_slot_x[slot] <= r_next_x[slot];
                r_slot_pattern_low[slot] <= r_next_pattern_low[slot];
                r_slot_pattern_high[slot] <= r_next_pattern_high[slot];
            end
        end
    end

    always_comb begin
        w_fetch_slot = r_fetch_step[3:1];
        w_fetch_row = r_target_scanline[3:0] - r_next_y[w_fetch_slot][3:0] - 4'd1;
        if (!i_ppu_ctrl[5])
            w_fetch_row = {1'b0, w_fetch_row[2:0]};
        if (r_next_attribute[w_fetch_slot][7])
            w_fetch_row = (i_ppu_ctrl[5] ? 4'd15 : 4'd7) - w_fetch_row;
        if (i_ppu_ctrl[5])
            w_sprite_chr_address = (i_mapper1_active ?
                {1'b0, (r_next_tile[w_fetch_slot][0] ? i_chr_bank1 : i_chr_bank0), 12'd0} : 18'd0) +
                {6'd0, r_next_tile[w_fetch_slot][7:1], 5'd0} + {13'd0, w_fetch_row[3], 4'd0} +
                {15'd0, w_fetch_row[2:0]};
        else
            w_sprite_chr_address = (i_mapper1_active ?
                {1'b0, (i_ppu_ctrl[3] ? i_chr_bank1 : i_chr_bank0), 12'd0} :
                (i_ppu_ctrl[3] ? 18'h01000 : 18'h00000)) +
                {6'd0, r_next_tile[w_fetch_slot], 4'd0} + {15'd0, w_fetch_row[2:0]};
        if (i_mapper3_active)
            w_sprite_chr_address = {i_mapper3_chr_bank, 13'd0} +
                                   {6'd0, r_next_tile[w_fetch_slot], 4'd0} +
                                   {15'd0, w_fetch_row[2:0]};
        if (r_fetch_step[0])
            w_sprite_chr_address = w_sprite_chr_address + 18'd8;
    end

    //-----------------------------------------------------------------------------------
    // Storage. No memory or read register is reset, so the nametable and OAM
    // storage map to block RAM.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h2000) && (i_ppu_adr <= 14'h2FFF))
            r_nametable[{f_page(i_ppu_adr[11:10]), i_ppu_adr[9:0]}] <= i_ppu_dat_out;
        r_tile <= r_nametable[w_nametable_address];
        r_attribute <= r_nametable[w_attribute_address];
    end

    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (i_ppu_adr <= 14'h1FFF))
            r_chr[CHR_ADDRESS_WIDTH'(i_ppu_adr[12:0])] <= i_ppu_dat_out;
        r_chr_address_low <= w_chr_address[CHR_ADDRESS_WIDTH-1:0];
        r_chr_address_high <= w_chr_address_high[CHR_ADDRESS_WIDTH-1:0];
        r_chr_address_sprite <= w_sprite_chr_address[CHR_ADDRESS_WIDTH-1:0];
    end

    // The pattern storage has three read ports. Quartus maps all three to block
    // RAM only in this form: the address is registered, cut to the storage's
    // address width (so it wraps at the storage size), and the read follows it.
    // Vivado maps this form to LUT RAM.
    assign w_pattern_low = r_chr[r_chr_address_low];
    assign w_pattern_high = r_chr[r_chr_address_high];
    assign w_sprite_pattern = r_chr[r_chr_address_sprite];

    always_ff @(posedge i_clk) begin
        if (i_oam_wr)
            r_oam[i_oam_adr] <= i_oam_dat;
        r_oam_data <= r_oam[w_oam_read_address];
    end

    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h3F00) && (i_ppu_adr <= 14'h3FFF))
            r_palette[f_palette_address(i_ppu_adr[4:0])] <= i_ppu_dat_out;
    end

endmodule
`default_nettype wire
