// Author: Kyle D. Gilsdorf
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
//              The pattern storage is two memories, one per bit plane (address bit
//              3), each with one write port and one registered read port, so both
//              Vivado and Quartus map them to block RAM. The sprite fetch borrows
//              the background's read ports from dot 257, when the background
//              pixels being read are off screen.
//              With cartridge CHR ROM (NES_CHR_ROM_HAS_DATA) the pattern storage
//              starts with the ROM's contents and is not written; it holds at least
//              the whole ROM, whatever CHR_STORAGE_BANKS says.
//--------------------------------------------------------------------------------------
`default_nettype none
`include "nes_cart_data.svh"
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
    output logic [8:0]  o_pixel_color,  // {emphasis, palette index}; see nes_2c02_rgb.svh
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

`ifdef NES_CART_CHR_BANKS
    localparam integer CHR_ROM_BANKS = `NES_CART_CHR_BANKS;
`else
    localparam integer CHR_ROM_BANKS = 0;
`endif
    // 8 KB banks of pattern storage: CHR_STORAGE_BANKS, or the whole CHR ROM.
    localparam integer CHR_BANKS = (`NES_CHR_ROM_HAS_DATA && (CHR_ROM_BANKS > CHR_STORAGE_BANKS)) ?
                                   CHR_ROM_BANKS : CHR_STORAGE_BANKS;
    localparam integer CHR_ADDRESS_WIDTH = $clog2(CHR_BANKS * 8192);
    localparam integer CHR_PLANE_ADDRESS_WIDTH = CHR_ADDRESS_WIDTH - 1;

    // Pattern bytes with address bit 3 clear (r_chr_lo) and set (r_chr_hi), at
    // the address with bit 3 removed.
    logic [7:0] r_chr_lo [0:(CHR_BANKS * 4096) - 1];
    logic [7:0] r_chr_hi [0:(CHR_BANKS * 4096) - 1];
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
    logic [17:0] w_chr_read_address;
    logic [CHR_PLANE_ADDRESS_WIDTH-1:0] w_chr_plane_address;
    // Clock 3: pattern data and pixel composition
    logic [7:0]  r_pattern_low;
    logic [7:0]  r_pattern_high;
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
    logic [2:0]  r_fetch_step;
    logic        r_fetch_data_valid;
    logic [2:0]  r_fetch_data_step;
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

    `include "nes_2c02_rgb.svh"

    //-----------------------------------------------------------------------------------
    // Clock 1: nametable and attribute addresses
    //-----------------------------------------------------------------------------------
    // Dot d draws pixel x = d - 1. The scrolled x carries into the nametable select at
    // 256; the scrolled y wraps at 240 into the other nametable.
    logic [8:0] w_scroll_sum_x;
    logic [8:0] w_scroll_sum_y;
    logic       w_wrap_y;
    always_comb begin
        w_scroll_sum_x = {1'b0, i_scroll_x} + {1'b0, i_dot[7:0] - 8'd1};
        w_scroll_sum_y = {1'b0, i_scroll_y} + {1'b0, i_scanline[7:0]};
        w_wrap_y = (i_scroll_y < 8'd240) && (w_scroll_sum_y >= 9'd240);
        if (w_wrap_y)
            w_scroll_sum_y = w_scroll_sum_y - 9'd240;
        w_coarse_x = w_scroll_sum_x[7:3];
        w_coarse_y = w_scroll_sum_y[7:3];
        w_fine_x = w_scroll_sum_x[2:0];
        w_fine_y = w_scroll_sum_y[2:0];
        w_nametable_page = {i_ppu_ctrl[1] ^ w_wrap_y,
                             i_ppu_ctrl[0] ^ w_scroll_sum_x[8]};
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
                        {r1_mapper3_chr_bank, r1_pattern_table, r_tile, 4'b0000} :
                r1_mapper1_active ?
                        (r1_chr_4k_mode ?
                         (r1_pattern_table ? {r1_chr_bank1, r_tile, 4'b0000} :
                                             {r1_chr_bank0, r_tile, 4'b0000}) :
                         {r1_chr_bank0[4:1], r1_pattern_table, r_tile, 4'b0000}) :
                        {3'b000, r1_pattern_table, r_tile, 4'b0000};
        w_chr_address = w_chr_address + {14'b0, r1_fine_y};
        // Address bit 3 is clear here and in the sprite address: it selects the
        // plane, and each plane memory is read at the address without it.
        w_chr_read_address = r_fetch_active ? w_sprite_chr_address : w_chr_address;
        w_chr_plane_address = {w_chr_read_address[CHR_ADDRESS_WIDTH-1:4],
                               w_chr_read_address[2:0]};
    end

    //-----------------------------------------------------------------------------------
    // Clock 3: background and sprite pixel composition
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_bg_bits = {r_pattern_high[3'd7 - r2_fine_x], r_pattern_low[3'd7 - r2_fine_x]};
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
        o_pixel_color = f_color(r_palette[w_pixel_palette_address][5:0], r2_ppu_mask);
        o_pixel_rgb = f_rgb_color(o_pixel_color);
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
            r_fetch_step <= 3'd0;
            r_fetch_data_valid <= 1'b0;
            r_fetch_data_step <= 3'd0;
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

            // Pattern fetch: one read of both planes per slot. It takes the
            // background's read ports for eight clocks from dot 257; the
            // background pixels read then (dot 257 onwards) are not visible.
            if (i_ppu_tick && (i_dot == 9'd257)) begin
                r_fetch_active <= 1'b1;
                r_fetch_step <= 3'd0;
            end else if (r_fetch_active) begin
                if (r_fetch_step == 3'd7)
                    r_fetch_active <= 1'b0;
                r_fetch_step <= r_fetch_step + 3'd1;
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
            r_next_pattern_low[r_fetch_data_step] <= r_pattern_low;
            r_next_pattern_high[r_fetch_data_step] <= r_pattern_high;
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

    // MMC1 sprite banks for tables $0000 and $1000: in 8 KB mode (AxROM too) the two
    // halves of one bank.
    wire [4:0] w_m1_spr_bank0 = i_chr_4k_mode ? i_chr_bank0 : {i_chr_bank0[4:1], 1'b0};
    wire [4:0] w_m1_spr_bank1 = i_chr_4k_mode ? i_chr_bank1 : {i_chr_bank0[4:1], 1'b1};

    always_comb begin
        w_fetch_slot = r_fetch_step;
        w_fetch_row = r_target_scanline[3:0] - r_next_y[w_fetch_slot][3:0] - 4'd1;
        if (!i_ppu_ctrl[5])
            w_fetch_row = {1'b0, w_fetch_row[2:0]};
        if (r_next_attribute[w_fetch_slot][7])
            w_fetch_row = (i_ppu_ctrl[5] ? 4'd15 : 4'd7) - w_fetch_row;
        if (i_ppu_ctrl[5])
            w_sprite_chr_address = (i_mapper1_active ?
                {1'b0, (r_next_tile[w_fetch_slot][0] ? w_m1_spr_bank1 : w_m1_spr_bank0), 12'd0} :
                {5'd0, r_next_tile[w_fetch_slot][0], 12'd0}) +
                {6'd0, r_next_tile[w_fetch_slot][7:1], 5'd0} + {13'd0, w_fetch_row[3], 4'd0} +
                {15'd0, w_fetch_row[2:0]};
        else
            w_sprite_chr_address = (i_mapper1_active ?
                {1'b0, (i_ppu_ctrl[3] ? w_m1_spr_bank1 : w_m1_spr_bank0), 12'd0} :
                (i_ppu_ctrl[3] ? 18'h01000 : 18'h00000)) +
                {6'd0, r_next_tile[w_fetch_slot], 4'd0} + {15'd0, w_fetch_row[2:0]};
        if (i_mapper3_active)
            w_sprite_chr_address = i_ppu_ctrl[5] ?
                ({i_mapper3_chr_bank, r_next_tile[w_fetch_slot][0], 12'd0} +
                 {6'd0, r_next_tile[w_fetch_slot][7:1], 5'd0} + {13'd0, w_fetch_row[3], 4'd0} +
                 {15'd0, w_fetch_row[2:0]}) :
                ({i_mapper3_chr_bank, i_ppu_ctrl[3], 12'd0} +
                 {6'd0, r_next_tile[w_fetch_slot], 4'd0} + {15'd0, w_fetch_row[2:0]});
    end

    //-----------------------------------------------------------------------------------
    // Storage. No memory or read register is reset, so the nametable and OAM
    // storage map to block RAM.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (i_ppu_dat_wr && (i_ppu_adr >= 14'h2000) && (i_ppu_adr <= 14'h3EFF))  // $3000-$3EFF mirrors $2000
            r_nametable[{f_page(i_ppu_adr[11:10]), i_ppu_adr[9:0]}] <= i_ppu_dat_out;
        r_tile <= r_nametable[w_nametable_address];
        r_attribute <= r_nametable[w_attribute_address];
    end

    // Pattern storage: one write port and one registered read port per plane. The
    // read address is cut to the storage's width, so it wraps at the storage size.
    logic                               w_chr_wr;
    logic [CHR_PLANE_ADDRESS_WIDTH-1:0] w_chr_wr_address;

    assign w_chr_wr = i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (i_ppu_adr <= 14'h1FFF);
    assign w_chr_wr_address = CHR_PLANE_ADDRESS_WIDTH'({i_ppu_adr[12:4], i_ppu_adr[2:0]});

    // Plain always, not always_ff: the initial block below also writes the planes.
    always @(posedge i_clk) begin
        if (w_chr_wr && !i_ppu_adr[3])
            r_chr_lo[w_chr_wr_address] <= i_ppu_dat_out;
        r_pattern_low <= r_chr_lo[w_chr_plane_address];
    end

    always @(posedge i_clk) begin
        if (w_chr_wr && i_ppu_adr[3])
            r_chr_hi[w_chr_wr_address] <= i_ppu_dat_out;
        r_pattern_high <= r_chr_hi[w_chr_plane_address];
    end

    // Initial contents: zero, then the cartridge's CHR ROM. The cart generator
    // writes the ROM as plane assignments (NES_CHR_ROM_PLANES_FILE): synthesis keeps
    // only constant initial values, so the planes cannot be filled by copying from
    // the byte-addressed NES_CHR_ROM_INIT_FILE. Quartus stops a constant loop after
    // 5000 iterations, so the zero fill runs 4096 at a time.
    initial begin
        for (int bank = 0; bank < CHR_BANKS; bank = bank + 1)
            for (int offset = 0; offset < 4096; offset = offset + 1) begin
                r_chr_lo[(bank * 4096) + offset] = 8'h00;
                r_chr_hi[(bank * 4096) + offset] = 8'h00;
            end
`ifdef NES_CHR_ROM_PLANES_FILE
        if (`NES_CHR_ROM_HAS_DATA) begin
            `include `NES_CHR_ROM_PLANES_FILE
        end
`endif
    end

`ifndef NES_CHR_ROM_PLANES_FILE
    // A cart header from before the planes file: regenerate it with
    // sw/nes_tools/nes_ines_to_cart.py rather than render blank patterns. The
    // elaboration $fatal stops synthesis; Verilator demotes it under -Wno-fatal,
    // so the initial one stops the simulation.
    if (`NES_CHR_ROM_HAS_DATA) begin : g_chr_rom_planes_missing
        $fatal(1, "nes_2c02_background: NES_CHR_ROM_PLANES_FILE is not defined; regenerate the cartridge headers");
        initial
            $fatal(1, "nes_2c02_background: NES_CHR_ROM_PLANES_FILE is not defined; regenerate the cartridge headers");
    end
`endif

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
