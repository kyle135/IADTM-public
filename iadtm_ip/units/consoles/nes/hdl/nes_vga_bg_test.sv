//---------------------------------------------------------------------------------------
// File Name: nes_vga_bg_test.sv
// Module:      nes_vga_bg_test
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
// Description: Resource-light VGA bridge for NES background rendering test.
// Keeps timing and CPU-visible PPU register interfaces stable, while using
// a compact test-pattern renderer to avoid fitter overflow.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_chr_rom_data.svh"
`include "nes_mmc5.svh"
`include "nes_mmc2.svh"
`include "nes_runtime_cart.svh"
`ifndef NES_CHR_LO_HEX_FILE
`define NES_CHR_LO_HEX_FILE "nes_chr_lo.hex"
`endif
`ifndef NES_CHR_HI_HEX_FILE
`define NES_CHR_HI_HEX_FILE "nes_chr_hi.hex"
`endif
`ifndef NES_CHR_ROM_HEX_FILE
`define NES_CHR_ROM_HEX_FILE "nes_chr_rom_data.hex"
`endif
`ifdef NES_CART_CHR_BANKS
`define NES_DEFAULT_CHR_STORAGE_BANKS `NES_CART_CHR_BANKS
`else
`define NES_DEFAULT_CHR_STORAGE_BANKS 1
`endif
module nes_vga_bg_test #(
    parameter integer CHR_STORAGE_BANKS = `NES_DEFAULT_CHR_STORAGE_BANKS,
    parameter bit FOUR_SCREEN = `NES_CART_FOUR_SCREEN,
    parameter bit MMC5 = 1'b0,                   // Mapper 5: ExRAM, fill, MMC5 CHR banking
    parameter bit MMC2 = 1'b0                    // Mapper 9: the fetch-driven CHR latches
)
(   //--------------------------------------//-------------------------------------------
    // Global signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_pix_clk,           // Pixel clock (25.175 MHz for 640x480 VGA)
    input  wire        i_rst_n,             // Asynchronous reset (active low)
    //--------------------------------------//-------------------------------------------
    // CPU-visible PPU register interface   // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0]  i_ppu_ctrl,          // PPU control register (0x2000)
    input  wire [7:0]  i_ppu_mask,          // PPU mask register (0x2001)
    input wire [4:0]  i_cart_chr_bank0,
    input wire [4:0]  i_cart_chr_bank1,
    input wire [1:0]  i_cart_mirror_mode,
    input wire        i_cart_mapper1_active,
    input wire        i_cart_chr_4k_mode,
    input wire [4:0]  i_cart_mapper3_chr_bank,
    input wire        i_cart_mapper3_active,
    input wire        i_cart_mapper4_active,
    input wire        i_cart_mapper4_chr_2k_mode,
    input wire [7:0]  i_cart_mapper4_chr_bank0_2k,
    input wire [7:0]  i_cart_mapper4_chr_bank1_2k,
    input wire [7:0]  i_cart_mapper4_chr_bank2_1k,
    input wire [7:0]  i_cart_mapper4_chr_bank3_1k,
    input wire [7:0]  i_cart_mapper4_chr_bank4_1k,
    input wire [7:0]  i_cart_mapper4_chr_bank5_1k,
    input wire [`NES_MMC5_W-1:0] i_cart_mmc5, // MMC5 state bus (nes_mmc5.svh)
    input wire [`NES_MMC2_W-1:0] i_cart_mmc2, // MMC2 CHR banks (nes_mmc2.svh)
    input wire        i_exram_wr,          // MMC5 ExRAM write strobe (CPU clock)
    input wire [9:0]  i_exram_adr,         // ... address ($5C00-$5FFF offset)
    input wire [7:0]  i_exram_wdat,        // ... data
    output wire [7:0] o_exram_rdat,        // ExRAM byte at i_exram_adr
    input  wire [7:0]  i_oam_adr,           // OAM address register (0x2003)
    input  wire [7:0]  i_oam_dat,           // OAM data bus (0x2004)
    input  wire [7:0]  i_ppu_scroll_x,      // PPU scroll X register (0x2005)
    input  wire [7:0]  i_ppu_scroll_y,      // PPU scroll Y register (0x2005)
    input  wire [7:0]  i_ppu_adr_hi,        // PPU address high byte (0x2006)
    input  wire [7:0]  i_ppu_adr_lo,        // PPU address low byte (0x2006)
    input  wire [7:0]  i_ppu_dat_out,       // PPU data bus write data (0x2007)
    input  wire        i_ppu_dat_wr,        // PPU data bus write strobe (0x2007)
    input  wire        i_ppu_dat_rd,        // PPU data bus read strobe (0x2007)
    input  wire        i_oam_wr,            // OAM write strobe (0x2004)
    output logic [7:0] o_ppu_dat_in,        // PPU data bus input (0x2007)
    output logic [7:0] o_ppu_dat_underlay,  // PPU data bus input for underlay (0x2007)
    output wire        o_ppu_vblank,        // PPU vblank status (active high)
    //--------------------------------------//-------------------------------------------
    // VGA output signals                   // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        o_hsync,             // VGA horizontal sync
    output wire        o_vsync,             // VGA vertical sync
    output wire [7:0]  o_r,                 // VGA red channel
    output wire [7:0]  o_g,                 // VGA green channel
    output wire [7:0]  o_b,                 // VGA blue channel

    output logic       o_sprite0_hit,       // PPU sprite 0 hit status (active high)
    output logic       o_sprite_overflow    // PPU sprite overflow status (active high)
`ifdef NES_FRAME_BUFFER
    //--------------------------------------//-------------------------------------------
    // Frame buffer output (NES_FRAME_BUFFER) // Descriptions
    //--------------------------------------//-------------------------------------------
    ,input  wire       i_line_go,           // Start drawing the next scanline (2C02 dot LOCK_DOT
                                            // of the scanline before it, scanlines 0-238)
    input  wire        i_frame_go,          // Start drawing the frame (dot LOCK_DOT of line 261)
    input  wire [8:0]  i_ppu_dot,           // 2C02 dot (sprite 0 hit is reported on its dot)
    input  wire [8:0]  i_ppu_scanline,      // 2C02 scanline
    input  wire [14:0] i_ppu_v,             // 2C02 v: the scroll each scanline starts from
    output wire        o_fb_we,             // One NES pixel this clock
    output wire [7:0]  o_fb_x,              // ... its x (0-255)
    output wire [7:0]  o_fb_y,              // ... its y (0-239)
    output wire [5:0]  o_fb_idx             // ... its NES palette index
`endif
    `NES_RT_PORTS
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Horizontal timing parameters                     //-------------------------------
    // ┌────────────────────────────────────────────────────────────────────────────────┐
    // │                  ┌──────────────────────────────────────────┐                  │
    // │   H back porch   │               V visible                  │  H front porch   │
    // │   (48 pixels)    │              (640 pixels)                │   (16 pixels)    │
    // │◄────────────────►│◄────────────────────────────────────────►│◄────────────────►│
    // │                  │                                          │                  │
    // │                  │                                          │                  │
    // │                  └──────────────────────────────────────────┘                  │
    // └────────────────────────────────────────────────────────────────────────────────┘
    localparam integer H_VISIBLE = 640;                 // 640 pixel visible area
`ifdef NES_FRAME_BUFFER
    localparam integer H_FRONT   = 4;                   // Line-locked: two lines fit one NES scanline
`else
    localparam integer H_FRONT   = 16;                  // 16 pixel front porch
`endif
    localparam integer H_SYNC    = 96;                  // 96 pixel sync pulse
    localparam integer H_BACK    = 48;                  // 48 pixel back porch
    localparam integer H_TOTAL   = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;
    // Vertical timing parameters                       //-------------------------------
    // ┌───────────────────────────────────────────────────────────────────────┐
    // │                                   ▲                                   │
    // │           V back porch (33 lines) │                                   │
    // │                                   ▼                                   │
    // │  ┌─────────────────────────────────────────────────────────────────┐  │
    // │  │                                ▲                                │  │
    // │  │                                │                                │  │
    // │  │        V visible (480 lines)   │                                │  │
    // │  │                                │                                │  │
    // │  │                                ▼                                │  │
    // │  └─────────────────────────────────────────────────────────────────┘  │
    // │                                   ▲                                   │
    // │       V front porch (10 lines)    │                                   │
    // │                                   ▼                                   │
    // └───────────────────────────────────────────────────────────────────────┘
    localparam integer V_VISIBLE = 480;                 // 480 line visible area
    localparam integer V_FRONT   = 10;                  // 10 line front porch
    localparam integer V_SYNC    = 2;                   // 2 line sync pulse
`ifdef NES_FRAME_BUFFER
    localparam integer V_BACK    = 8;                   // 500 lines in all (see NES_FRAME_BUFFER)
`else
    localparam integer V_BACK    = 33;                  // 33 line back porch
`endif
    localparam integer V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;
    // NES display parameters                           //-------------------------------
    localparam integer NES_W      = 256;                // NES horizontal pixel width 
    localparam integer NES_H      = 240;                // NES vertical pixel height
    localparam integer NES_SCALE  = 2;                  // NES scaling factor
    localparam integer NES_WIN_W  = NES_W * NES_SCALE;  // NES window width
    localparam integer NES_WIN_H  = NES_H * NES_SCALE;  // NES window height
    localparam integer NES_X_OFF  = (H_VISIBLE - NES_WIN_W) / 2;
    localparam integer NES_X_END  = NES_X_OFF + NES_WIN_W;
    // Sprite evaluation and pattern fetch run in the horizontal blanking interval, after
    // the visible NES window closes: 64 clocks to scan OAM, then 8 to fetch patterns.
    localparam integer SPR_EVAL_START  = NES_X_END + 1;
    localparam integer SPR_FETCH_START = SPR_EVAL_START + 64;

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    // Counters                                     //-----------------------------------
    reg  [ 9:0] r_h = 10'd0;                        // Horizontal pixel counter (0..H_TOTAL-1)
    reg  [ 9:0] r_v = 10'd0;                        // Vertical line counter (0..V_TOTAL-1)
    reg  [14:0] r_v_frame    = 15'd0;               // Video frame counter (0..V_TOTAL-1)
    reg  [14:0] r_v_scanline = 15'd0;               // Video scanline counter (0..V_TOTAL-1)
    reg  [ 2:0] r_fine_x     = 3'd0;                // Fine X scroll (0..7)
    // Minimal PPU-visible storage for staged demos.//-----------------------------------
    reg  [ 7:0] r_pal [0:31];                       // Palette RAM (32 bytes)
    localparam logic [7:0] PAL_POWER_UP [0:31] = '{
        8'h09, 8'h01, 8'h00, 8'h01, 8'h00, 8'h02, 8'h02, 8'h0D, 8'h08, 8'h10, 8'h08, 8'h24, 8'h00, 8'h00, 8'h04, 8'h2C,
        8'h09, 8'h01, 8'h34, 8'h03, 8'h00, 8'h04, 8'h00, 8'h14, 8'h08, 8'h3A, 8'h00, 8'h02, 8'h00, 8'h20, 8'h2C, 8'h08};
    reg  [ 7:0] r_nametable [0:(FOUR_SCREEN ? 4095 : 2047)];
    reg  [ 7:0] r_exram [0:1023];                   // MMC5 ExRAM (MMC5 builds only)
`ifndef NES_SYNC_CHR
    reg  [ 7:0] r_chr [0:(CHR_STORAGE_BANKS * 8192) - 1]; // Character ROM/RAM
`else
    // NES_SYNC_CHR: the pattern tables in block RAM. A tile row's low and high
    // bytes are 8 apart, so the low plane (address bit 3 = 0) and the high plane
    // are separate dual-port memories, each read at {adr[17:4], adr[2:0]}: port A
    // fetches the current tile's two bytes (the sprite fetch in horizontal
    // blanking), port B the next tile's (the CPU's PPUDATA access outside the
    // NES window, and CHR RAM writes). The reads are registered, so the per-pixel
    // signals they combine with are delayed one clock (r_d_*) to stay aligned. A
    // cartridge with CHR ROM gets only the space its ROM needs.
`ifdef NES_CART_CHR_BANKS
    localparam integer CHR_ROM_BANKS = `NES_CART_CHR_BANKS;
`else
    localparam integer CHR_ROM_BANKS = CHR_STORAGE_BANKS;
`endif
`ifdef NES_RUNTIME_CART
    // Run-time cartridges: room for the largest CHR ROM (CHR_STORAGE_BANKS x 8 KB), the
    // game's own size set by i_rt_chr_mask; the build-time cartridge's planes load first.
    localparam integer CHR_BYTES     = CHR_STORAGE_BANKS * 8192;
    localparam integer CHR_INIT_BYTES = (`NES_CHR_ROM_HAS_DATA ? CHR_ROM_BANKS : 0) * 8192;
`else
    localparam integer CHR_BYTES     = (`NES_CHR_ROM_HAS_DATA ? CHR_ROM_BANKS : CHR_STORAGE_BANKS) * 8192;
    localparam integer CHR_INIT_BYTES = CHR_BYTES;
`endif
    // log2 of the plane size, spelled out: XST 14.7 does not take $clog2.
    localparam integer CHR_PLANE_AW  = (CHR_BYTES > 131072) ? 17 : (CHR_BYTES > 65536) ? 16 :
                                       (CHR_BYTES > 32768)  ? 15 : (CHR_BYTES > 16384) ? 14 :
                                       (CHR_BYTES > 8192)   ? 13 : 12;
    reg  [ 7:0] r_chr_lo [0:(CHR_BYTES / 2) - 1];   // Low pattern plane
    reg  [ 7:0] r_chr_hi [0:(CHR_BYTES / 2) - 1];   // High pattern plane
    reg  [ 7:0] r_chr_a_lo, r_chr_a_hi;             // Port A read data
    reg  [ 7:0] r_chr_b_lo, r_chr_b_hi;             // Port B read data
    reg         r_d_use_nxt;                        // Per-pixel signals, one clock late
    reg  [ 2:0] r_d_bit_sel;
    reg  [ 1:0] r_d_attr_bits;
    reg         r_d_x_ok;
    reg         r_d_view;
    reg         r_d_spr_vis;
    reg         r_d_spr_behind;
    reg  [23:0] r_d_spr_rgb;
    reg         r_d_spr0;
    reg         r_d_x_not255;
    reg         r_d_hsync;
    reg         r_d_vsync;
    reg         r_d_fetch_act;                      // Sprite fetch, one clock late
    reg         r_d_fetch_valid;
    reg  [ 2:0] r_d_fetch_slot;
    reg         r_d_cpu_plane;                      // CPU read: high plane
`endif
    reg  [ 7:0] r_oam [0:255];                      // OAM RAM (256 bytes)
    reg         r_sprite_overflow_status;           // Latched PPUSTATUS overflow bit
    reg         r_sprite0_hit_status;               // Latched PPUSTATUS sprite-0-hit bit
    // Video timing signals                         //-----------------------------------
    wire         w_visible;                         // Visible area (active high)
    wire         w_vblank;                          // VBlank area (active high)
    wire         w_sync_h;                          // Horizontal sync (active high)
    wire         w_sync_v;                          // Vertical sync (active high)
    wire         w_in_nes_view;                     // NES window area (active high)
    wire  [13:0] w_ppu_adr;                         // PPU address bus (14 bits)
    wire  [ 9:0] w_src_x;                           // Source X coordinate (0..639)
    wire  [ 9:0] w_src_y;                           // Source Y coordinate (0..479)
    wire  [ 7:0] w_nes_x;                           // NES X coordinate (0..255)
    wire  [ 7:0] w_nes_y;                           // NES Y coordinate (0..239)
    wire  [ 5:0] w_v_cx_sum;                        // Coarse X sum for scrolling (0..63)
    wire  [ 4:0] w_v_coarse_x;                      // Coarse X scroll (0..31)
    wire  [ 1:0] w_v_nt_raw;                        // Raw nametable select (0..3)
    wire  [ 2:0] w_v_fine_y;                        // Fine Y scroll (0..7)
    wire  [ 4:0] w_v_coarse_y;                      // Coarse Y scroll (0..29)
    wire  [ 5:0] w_v_cx_nxt_sum;                    // Next coarse X sum for scrolling (0..63)
    wire  [ 4:0] w_v_coarse_x_nxt;                  // Next coarse X scroll (0..31)
    wire  [ 1:0] w_v_nt_raw_nxt;                    // Next raw nametable select (0..3)
    wire  [ 1:0] w_v_nt_page_nxt;
    wire  [11:0] w_v_nt_idx_nxt;
    wire  [ 7:0] w_nt_tile_nxt;                     // Next nametable tile value (0..255)
    wire  [17:0] w_pat_adr0_nxt;                    // Next pattern table address for low byte
    wire  [17:0] w_pat_adr1_nxt;                    // Next pattern table address for high byte
    wire  [ 7:0] w_pat_lo_nxt;                      // Next pattern table low byte (0..255)
    wire  [ 7:0] w_pat_hi_nxt;                      // Next pattern table high byte (0..255)
    wire  [ 3:0] w_fine_x_sel;                      // Fine X pixel select (0..7)
    wire         w_use_nxt_tile;                    // Use next tile for pixel generation (active high)
    wire  [ 2:0] w_bit_sel;                         // Bit select for pixel generation (0..7)
    wire  [ 7:0] w_sel_lo;                          // Selected low pattern byte for pixel generation (0..255)
    wire  [ 7:0] w_sel_hi;                          // Selected high pattern byte for pixel generation (0..255)
    wire  [14:0] w_t_reg;                           // Temporary register for PPU address (15 bits)
    wire  [ 4:0] w_tile_col;                        // Tile column within nametable (0..31)
    wire  [ 5:0] w_tile_row_raw;                    // Tile row within nametable (0..29)
    wire  [ 5:0] w_tile_row;                        // Tile row within nametable (0..29)
    wire  [11:0] w_nt_idx;
    wire  [11:0] w_ppu_nt_adr;
    wire  [ 7:0] w_nt_tile;                         // Nametable tile value (0..255)    
    wire  [ 4:0] w_pal_adr;                         // Palette address (0..31)
    wire  [7:0]  w_pal_dat;                         // Palette data (0..255)
    wire  [23:0] w_rgb24;                           // 24-bit RGB output (0x000000..0xFFFFFF)
    wire  [ 7:0] w_r8;                              // Red channel output (0..255)
    wire  [ 7:0] w_g8;                              // Green channel output (0..255)
    wire  [ 7:0] w_b8;                              // Blue channel output (0..255)
    wire  [ 8:0] w_nes_x9;                          // NES X coordinates extended to 9 bits for scaling (0..511) 
    wire  [ 8:0] w_nes_y9;                          // NES Y coordinates extended to 9 bits for scaling (0..511)
    wire  [ 2:0] w_bg_fine_y;                       // Fine Y scroll for background rendering (0..7)
    wire  [11:0] w_bg_nt_idx;
    wire  [11:0] w_bg_attr_idx;
    wire  [ 4:0] w_attr_coarse_x;                   // Coarse X of the tile this pixel is in
    wire  [ 1:0] w_attr_nt_page;                    // ... and its nametable page
    wire  [ 1:0] w_bg_nt_page;
    wire  [ 7:0] w_bg_attr_byte;                    // Attribute table byte for background rendering (0..255)
    logic [1:0]  w_bg_attr_bits;                    // Attribute bits for background rendering (0..3)
    wire  [17:0] w_bg_pattern_base;                 // Pattern table base address for background rendering
    wire  [17:0] w_bg_pattern_base_nxt;             // ... for the next tile (the MMC2 may switch it)
    wire  [17:0] w_bg_pattern_adr0;                 // Pattern table address for low byte
    wire  [17:0] w_bg_pattern_adr1;                 // Pattern table address for high byte
    wire  [ 7:0] w_bg_pattern_low;                  // Pattern table low byte for background rendering (0..255)
    wire  [ 7:0] w_bg_pattern_high;                 // Pattern table high byte for background rendering (0..255)
    wire  [ 1:0] w_bg_pixel_bits;                   // Background pixel bits for rendering (0..3)
    wire  [ 3:0] w_bg_palette_idx;                  // Background palette index for rendering (0..15)
    wire  [ 4:0] w_bg_palette_adr;                  // Background palette address for rendering (0..31)
    wire  [ 7:0] w_bg_palette_byte;                 // Background palette byte for rendering (0..255)
    wire  [23:0] w_bg_rgb24;                        // Background RGB output for rendering (0x000000..0xFFFFFF)
    wire  [ 7:0] w_bg_r8;                           // Background red channel output for rendering (0..255)
    wire  [ 7:0] w_bg_g8;                           // Background green channel output for rendering (0..255)
    wire  [ 7:0] w_bg_b8;                           // Background blue channel output for rendering (0..255)
    logic        w_bg_opaque;                       // Background opaque flag for rendering (active high)
    logic        w_bg_visible;                      // Background visible after PPUMASK gating
    logic        w_sprite_visible;                  // Sprite visible flag for rendering (active high)
    logic        w_sprite_behind_bg;                // Sprite behind background flag for rendering (active high)
    logic [23:0] w_sprite_rgb;                      // Sprite RGB output for rendering (0x000000..0xFFFFFF)
    logic [ 1:0] w_sprite_pixel_bits;               // Sprite pixel bits for rendering (0..3)
    logic        w_sprite_is_spr0;                  // Winning sprite is OAM sprite 0
    logic [ 2:0] w_sprite_idx;                      // Winning secondary OAM slot index
    // Secondary OAM: up to 8 sprites latched per scanline during horizontal blanking.
    reg  [ 7:0] r_sec_tile   [0:7];                 // Tile index per slot
    reg  [ 7:0] r_sec_attr   [0:7];                 // Attribute byte per slot
    reg  [ 7:0] r_sec_x      [0:7];                 // X position per slot
    reg  [ 3:0] r_sec_row    [0:7];                 // Row within sprite, vertical flip applied
    reg         r_sec_spr0   [0:7];                 // Slot holds OAM sprite 0
    reg  [ 7:0] r_sec_pat_lo [0:7];                 // Fetched pattern low byte per slot
    reg  [ 7:0] r_sec_pat_hi [0:7];                 // Fetched pattern high byte per slot
    reg  [ 3:0] r_sec_cnt;                          // Sprites latched this scanline (0..8)
    reg         r_sec_overflow;                     // More than 8 sprites on the scanline
    wire [ 9:0] w_spr_eval_step;                    // Clocks into the evaluation window
    wire [ 9:0] w_spr_fetch_step;                   // Clocks into the pattern fetch window
    wire        w_spr_eval_act;                     // Evaluation window active
    wire        w_spr_fetch_act;                    // Pattern fetch window active
    wire [ 5:0] w_spr_eval_idx;                     // OAM sprite index under evaluation
    wire [ 2:0] w_spr_fetch_slot;                   // Secondary OAM slot being fetched
    wire [ 4:0] w_spr_height;                       // Sprite height (8 or 16)
    wire [ 9:0] w_eval_v;                           // VGA line the evaluation targets
    wire [ 8:0] w_eval_y9;                          // NES scanline the evaluation targets
    wire        w_eval_in_view;                     // Target line falls inside the NES window

    //-----------------------------------------------------------------------------------
    // Tasks and Functions
    //-----------------------------------------------------------------------------------
    // Maps raw NES palette addresses to the correct internal palette index.
    function automatic [4:0] f_pal_adr;
        input [4:0] i_raw;
        begin
            case (i_raw)
                5'h10: f_pal_adr = 5'h00;
                5'h14: f_pal_adr = 5'h04;
                5'h18: f_pal_adr = 5'h08;
                5'h1C: f_pal_adr = 5'h0C;
                default: f_pal_adr = i_raw;
            endcase
        end
    endfunction

    wire        w_mmc5_on       = MMC5 && i_cart_mmc5[`NES_MMC5_ACTIVE];
    wire [1:0]  w_mmc5_chr_mode = i_cart_mmc5[`NES_MMC5_CHR_MODE];
    wire        w_mmc5_last_b   = i_cart_mmc5[`NES_MMC5_LAST_B];
    wire [7:0]  w_mmc5_nt_map   = i_cart_mmc5[`NES_MMC5_NT_MAP];
    wire [7:0]  w_mmc5_fill_tile= i_cart_mmc5[`NES_MMC5_FILL_TILE];
    wire [1:0]  w_mmc5_fill_attr= i_cart_mmc5[`NES_MMC5_FILL_ATTR];
    wire [1:0]  w_mmc5_exram_mode = i_cart_mmc5[`NES_MMC5_EXRAM_MODE];
    wire [1:0]  w_mmc5_chr_hi   = i_cart_mmc5[`NES_MMC5_CHR_HI];
    wire        w_mmc5_ext_attr = w_mmc5_on && (w_mmc5_exram_mode == 2'd1);
    // The background set ($5128-$512B) applies to background fetches only with 8x16
    // sprites and rendering on; otherwise everything uses the sprite set.
    wire        w_mmc5_bg_b     = i_ppu_ctrl[5] && (i_ppu_mask[3] || i_ppu_mask[4]);

    // MMC2 (mapper 9): two latches, one a pattern table, each choosing between two 4 KB CHR
    // banks. The pattern fetches set them (MMC2_LATCH below); w_chr_bank0 and w_chr_bank1
    // are the banks of the moment, and for every other mapper just the cartridge's.
    wire        w_mmc2_on = MMC2 && i_cart_mmc2[`NES_MMC2_ACTIVE];
    wire        w_raster_step;                      // r_h moves on this clock (LINE_LOCK can hold it)
    reg  [1:0]  r_mmc2_lat;                         // [table]: 0 = $FD, 1 = $FE
    reg  [1:0]  r_mmc2_lat_nxt;                     // ... after the current background tile
    wire [4:0]  w_mmc2_bank0  = r_mmc2_lat[0] ? i_cart_mmc2[`NES_MMC2_FE0] : i_cart_mmc2[`NES_MMC2_FD0];
    wire [4:0]  w_mmc2_bank1  = r_mmc2_lat[1] ? i_cart_mmc2[`NES_MMC2_FE1] : i_cart_mmc2[`NES_MMC2_FD1];
    wire [4:0]  w_chr_bank0   = w_mmc2_on ? w_mmc2_bank0 : i_cart_chr_bank0;
    wire [4:0]  w_chr_bank1   = w_mmc2_on ? w_mmc2_bank1 : i_cart_chr_bank1;
    wire [4:0]  w_mmc2_bg_bank_nxt = i_ppu_ctrl[4] ?
                                (r_mmc2_lat_nxt[1] ? i_cart_mmc2[`NES_MMC2_FE1] : i_cart_mmc2[`NES_MMC2_FD1]) :
                                (r_mmc2_lat_nxt[0] ? i_cart_mmc2[`NES_MMC2_FE0] : i_cart_mmc2[`NES_MMC2_FD0]);

    // The latches after both bytes of one tile row are fetched. Table $0000 answers to one
    // address a tile ($0FD8 and $0FE8, the tile's top row), table $1000 to every row.
    function automatic [1:0] f_mmc2_step;
        input [1:0] i_lat;
        input       i_table;
        input [7:0] i_tile;
        input [2:0] i_row;
        begin
            f_mmc2_step = i_lat;
            if (((i_tile == 8'hFD) || (i_tile == 8'hFE)) && (i_table || (i_row == 3'd0)))
                f_mmc2_step[i_table] = (i_tile == 8'hFE);
        end
    endfunction

    // Resolves a raw 2-bit logical nametable select (from PPUCTRL/scroll-derived
    // state, or from a CPU $2007 address's top two nametable-relative bits) to the
    // single physical page bit that indexes r_nametable's real 2KB of storage.
    // Applied identically on every access path (current-tile fetch, next-tile
    // prefetch, and the CPU PPUDATA path) so a write through any raw page reaches
    // the same physical byte its mirror partner reads, matching real hardware's
    // single 2KB VRAM behind the cartridge's mirroring wire. Four-screen carts
    // need independent on-cart VRAM per quadrant, which isn't modeled yet (see the
    // NES README's production-accuracy gaps); they fall back to the same resolution
    // horizontal mirroring uses so behavior stays deterministic.
    function automatic f_nt_page;
        input [1:0] i_raw;
        input       i_mirror_vertical;
        begin
            f_nt_page = i_mirror_vertical ? i_raw[0] : i_raw[1];
        end
    endfunction

    function automatic [1:0] f_cart_nt_page;
        input [1:0] i_raw;
        begin
            if (FOUR_SCREEN)
                f_cart_nt_page = i_raw;
            else if (MMC5 && w_mmc5_on)                 // $5105: 0/1 CIRAM, 2 ExRAM, 3 fill
                f_cart_nt_page = w_mmc5_nt_map[2*i_raw +: 2];
            else if (!i_cart_mapper1_active && !i_cart_mapper4_active)
`ifdef NES_RUNTIME_CART
                f_cart_nt_page = {1'b0, f_nt_page(i_raw, i_rt_mirror_v)};
`else
                f_cart_nt_page = {1'b0, f_nt_page(i_raw, `NES_CART_MIRROR_VERTICAL)};
`endif
            else begin
                case (i_cart_mirror_mode)
                    2'b00: f_cart_nt_page = 2'b00;
                    2'b01: f_cart_nt_page = 2'b01;
                    2'b10: f_cart_nt_page = {1'b0, i_raw[0]};
                    default: f_cart_nt_page = {1'b0, i_raw[1]};
                endcase
            end
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // MMC5 (mapper 5): CHR banking, nametable quadrants, ExRAM, fill, extended attributes
    //-----------------------------------------------------------------------------------
    // CHR byte address for PPU pattern address i_adr ([12] table, [11:4] tile, [3] plane,
    // [2:0] row) through bank set A (sprites) or B (background, 8x16 mode).
    function automatic [17:0] f_mmc5_chr_adr;
        input [13:0] i_adr;
        input        i_set_b;
        reg   [3:0]  idx;
        reg   [9:0]  bank;
        reg   [19:0] adr;
        begin
            case (w_mmc5_chr_mode)
                2'd3:    idx = i_set_b ? {2'b10, i_adr[11:10]} : {1'b0, i_adr[12:10]};
                2'd2:    idx = i_set_b ? {2'b10, i_adr[11], 1'b1} : {1'b0, i_adr[12:11], 1'b1};
                2'd1:    idx = i_set_b ? 4'd11 : {1'b0, i_adr[12], 2'b11};
                default: idx = i_set_b ? 4'd11 : 4'd7;
            endcase
            bank = i_cart_mmc5[`NES_MMC5_BANK_LSB + 10*idx +: 10];
            case (w_mmc5_chr_mode)
                2'd3:    adr = {bank, i_adr[9:0]};
                2'd2:    adr = {bank[8:0], i_adr[10:0]};
                2'd1:    adr = {bank[7:0], i_adr[11:0]};
                default: adr = {bank[6:0], i_adr[12:0]};
            endcase
            f_mmc5_chr_adr = adr[17:0];
        end
    endfunction

    // Extended attributes: a 4 KB bank from the tile's ExRAM byte (bits 5-0) under $5130.
    function automatic [17:0] f_mmc5_ext_adr;
        input [7:0]  i_ex;
        input [11:0] i_adr;
        reg   [19:0] adr;
        begin
            adr = {w_mmc5_chr_hi, i_ex[5:0], i_adr};
            f_mmc5_ext_adr = adr[17:0];
        end
    endfunction

    // What a resolved nametable page is: 0 CIRAM, 1 fill, 2 ExRAM (MMC5 only).
    function automatic [1:0] f_mmc5_nt_sel;
        input [1:0] i_page;
        begin
            if (!(MMC5 && w_mmc5_on) || !i_page[1]) f_mmc5_nt_sel = 2'd0;
            else if (i_page[0])                     f_mmc5_nt_sel = 2'd1;
            else                                    f_mmc5_nt_sel = 2'd2;
        end
    endfunction

    // CIRAM index: with MMC5 the page's top bit means ExRAM/fill, not a third page.
    function automatic [11:0] f_nt_idx;
        input [11:0] i_idx;
        begin
            f_nt_idx = MMC5 ? {1'b0, i_idx[10:0]} : i_idx;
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

    // Apply PPUMASK grayscale and emphasis to the digital palette approximation.
    // Grayscale keeps only the palette index's row (AND $30), as the 2C02 does;
    // emphasis attenuates the two non-emphasized channels as the 2C02 output
    // matrix does.
    function automatic [23:0] f_nes_rgb_masked;
        input [5:0] i_idx;
        input [7:0] i_mask;
        reg [23:0] rgb;
        reg [7:0] red;
        reg [7:0] green;
        reg [7:0] blue;
            begin
            rgb = f_nes_rgb(i_mask[0] ? {i_idx[5:4], 4'b0000} : i_idx);
            red = rgb[23:16];
            green = rgb[15:8];
            blue = rgb[7:0];
            if (i_mask[5]) begin
                green = (green * 10'd3) >> 2;
                blue = (blue * 10'd3) >> 2;
            end
            if (i_mask[6]) begin
                red = (red * 10'd3) >> 2;
                blue = (blue * 10'd3) >> 2;
            end
            if (i_mask[7]) begin
                red = (red * 10'd3) >> 2;
                green = (green * 10'd3) >> 2;
            end
            f_nes_rgb_masked = {red, green, blue};
        end
    endfunction

    // i_adr is a PPU pattern address: [12] table, [11:4] tile, [3] plane, [2:0] row.
    // (The background's two calls passed {table, tile, row} without the plane bit
    // until 2026-11-28, which shifted the tile number and made +8 the next tile.)
    function automatic [17:0] f_mapper4_chr_adr;
        input [13:0] i_adr;
        reg [7:0] bank;
        begin
            if (!i_cart_mapper4_chr_2k_mode) begin
                case (i_adr[12:10])
                    3'd0, 3'd1: bank = i_cart_mapper4_chr_bank0_2k + i_adr[10];
                    3'd2, 3'd3: bank = i_cart_mapper4_chr_bank1_2k + i_adr[10];
                    3'd4: bank = i_cart_mapper4_chr_bank2_1k;
                    3'd5: bank = i_cart_mapper4_chr_bank3_1k;
                    3'd6: bank = i_cart_mapper4_chr_bank4_1k;
                    default: bank = i_cart_mapper4_chr_bank5_1k;
                endcase
            end else begin
                case (i_adr[12:10])
                    3'd0: bank = i_cart_mapper4_chr_bank2_1k;
                    3'd1: bank = i_cart_mapper4_chr_bank3_1k;
                    3'd2: bank = i_cart_mapper4_chr_bank4_1k;
                    3'd3: bank = i_cart_mapper4_chr_bank5_1k;
                    3'd4, 3'd5: bank = i_cart_mapper4_chr_bank0_2k + i_adr[10];
                    default: bank = i_cart_mapper4_chr_bank1_2k + i_adr[10];
                endcase
            end
            f_mapper4_chr_adr = {bank, i_adr[9:0]};
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Visible area, vblank, and PPU address bus.
    // The PPU address bus is formed by concatenating the high and low bytes of the
    // PPU address register (0x2006). The high byte is the upper 6 bits of the address, 
    // and the low byte is the lower 8 bits of the address. The visible area is 
    // determined by checking if the current horizontal and vertical counters are within 
    // the visible range. The vblank signal is asserted when the vertical counter is 
    // greater than or equal to the visible vertical range. The PPU address bus is used
    // to access the nametable and pattern table data for rendering the background and 
    // sprites.
    assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
    assign w_vblank  = (r_v >= V_VISIBLE);
    assign w_ppu_adr = {i_ppu_adr_hi[5:0], i_ppu_adr_lo};
    // Horizontal and vertical sync signals.
    // The horizontal sync signal is asserted when the horizontal counter is within the
    // sync pulse range, which is defined by the visible area, front porch, and sync
    // pulse width. The vertical sync signal is asserted when the vertical counter is
    // within the sync pulse range, which is defined by the visible area, front porch,
    // and sync pulse width. The sync signals are used to synchronize the VGA display
    // with the pixel clock and ensure proper timing for rendering the NES background
    // and sprites. The sync signals are active low, meaning they are asserted when low.
`ifndef NES_SYNC_CHR
    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
`else
    assign o_hsync = r_d_hsync;
    assign o_vsync = r_d_vsync;
`endif
    assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < (H_VISIBLE + H_FRONT + H_SYNC)));
    assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < (V_VISIBLE + V_FRONT + V_SYNC)));
    // NES window area and source coordinates.
    // The NES window area is defined by the horizontal and vertical offsets and the NES 
    // window width and height. The source coordinates are calculated by subtracting the
    // horizontal offset from the current horizontal counter and using the current 
    // vertical counter as the source Y coordinate.
    assign w_in_nes_view = (r_h >= NES_X_OFF) && (r_h < NES_X_END) && (r_v < NES_WIN_H);
    assign w_src_x = r_h - NES_X_OFF;
    assign w_src_y = r_v;
    assign w_nes_x = w_src_x[8:1];
    assign w_nes_y = w_src_y[8:1];
    // PPU nametable index and address calculations.
    // The PPU nametable index is calculated by combining the coarse X and Y scroll 
    // values and the nametable page select. The PPU nametable address is formed by 
    // concatenating the nametable index with the base address of the nametable (0x2000).
    // The nametable index is used to access the nametable data for rendering the 
    // background tiles, while the PPU nametable address is used by the PPU to fetch the
    // data.
    assign w_ppu_nt_adr = {f_cart_nt_page(w_ppu_adr[11:10]), w_ppu_adr[9:0]};
    // MMC5 ExRAM: the current and next tile's bytes (nametable or extended attributes),
    // and the CPU's PPUDATA view of a nametable mapped to ExRAM or fill. In ExRAM modes
    // 2 and 3 an ExRAM nametable reads as zero.
    wire [9:0]  w_ex_cur_idx     = {w_v_coarse_y, w_v_coarse_x};
    wire [9:0]  w_ex_nxt_idx     = {w_v_coarse_y, w_v_coarse_x_nxt};
    wire [7:0]  w_exram_ext_cur  = r_exram[w_ex_cur_idx];
    wire [7:0]  w_exram_ext_nxt  = r_exram[w_ex_nxt_idx];
    wire [7:0]  w_exram_tile     = w_mmc5_exram_mode[1] ? 8'h00 : w_exram_ext_cur;
    wire [7:0]  w_exram_tile_nxt = w_mmc5_exram_mode[1] ? 8'h00 : w_exram_ext_nxt;
    wire [7:0]  w_exram_attr     = w_mmc5_exram_mode[1] ? 8'h00 :
                                   r_exram[{4'b1111, w_v_coarse_y[4:2], w_attr_coarse_x[4:2]}];
    wire [7:0]  w_ppu_nt_rdat    = f_mmc5_nt_sel(w_ppu_nt_adr[11:10]) == 2'd1 ?
                                   ((w_ppu_adr[9:6] == 4'hF) ? {4{w_mmc5_fill_attr}} : w_mmc5_fill_tile) :
                                   f_mmc5_nt_sel(w_ppu_nt_adr[11:10]) == 2'd2 ?
                                   (w_mmc5_exram_mode[1] ? 8'h00 : r_exram[w_ppu_adr[9:0]]) :
                                   r_nametable[f_nt_idx(w_ppu_nt_adr)];
    assign o_exram_rdat = r_exram[i_exram_adr];
    // The coarse X scroll is derived from the lower 5 bits of the temporary register, 
    // while the coarse Y scroll is derived from the upper 5 bits of the temporary 
    // register.
    assign w_t_reg      = {i_ppu_scroll_y[2:0],         // Fine Y scroll (3 bits)
                           i_ppu_ctrl[1:0],             // Nametable select (2 bits)
                           i_ppu_scroll_y[7:3],         // Coarse Y scroll (5 bits)
                           i_ppu_scroll_x[7:3]};        // Coarse X scroll (5 bits)
    assign w_v_fine_y   = r_v_scanline[14:12];          // Fine Y scroll (3 bits)
    // The coarse Y scroll is derived from the upper 5 bits of the scanline counter and 
    // the NES Y coordinate.
    assign w_v_coarse_y = r_v_scanline[9:5];
    // w_src_x[9:4] is w_nes_x[7:3] in the window and 32 and 33 just after it, the two
    // tiles past the last whole one that the 2C02 also fetches (MMC2_LATCH below).
    assign w_v_cx_sum   = {1'b0, r_v_scanline[4:0]} + w_src_x[9:4];
    // The coarse X scroll is derived from the lower 5 bits of the sum of the scanline 
    // counter and the NES X coordinate.
    assign w_v_coarse_x = w_v_cx_sum[4:0];
    assign w_v_nt_raw   = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_sum[5]};
    // Background rendering calculations.
    // The background rendering calculations involve determining the nametable page,
    // nametable index, attribute index, and pattern table addresses for the current
    // pixel being rendered. The nametable page is selected based on the cartridge
    // configuration (four-screen or vertical mirroring). The nametable index is formed
    // by combining the nametable page, coarse Y scroll, and coarse X scroll. The
    // attribute index is formed by combining the nametable page, coarse Y scroll 
    // (upper 3 bits), and coarse X scroll (upper 3 bits). The attribute byte is fetched 
    // from the nametable using the attribute index.
    assign w_bg_fine_y = w_v_fine_y;
    assign w_bg_nt_page = f_cart_nt_page(w_v_nt_raw);
    assign w_bg_nt_idx   = {w_bg_nt_page,
                            w_v_coarse_y,  // Coarse Y scroll (5 bits)
                            w_v_coarse_x}; // Coarse X scroll (5 bits)
    // With a fine X scroll the last pixels of each eight belong to the next tile, and so
    // does their attribute.
    assign w_bg_attr_idx = {w_attr_nt_page, 4'b1111, w_v_coarse_y[4:2], w_attr_coarse_x[4:2]};
    assign w_bg_attr_byte  = f_mmc5_nt_sel(w_attr_nt_page) == 2'd1 ? {4{w_mmc5_fill_attr}} :
                             f_mmc5_nt_sel(w_attr_nt_page) == 2'd2 ? w_exram_attr :
                             r_nametable[f_nt_idx(w_bg_attr_idx)];
    // The next coarse X scroll is calculated by incrementing the current coarse X sum and
    // handling any potential carry into the nametable page.
    assign w_v_cx_nxt_sum   = w_v_cx_sum + 6'd1;
    assign w_v_coarse_x_nxt = w_v_cx_nxt_sum[4:0];
    // The next raw nametable select is calculated by combining the current scanline
    // bits and the next coarse X sum to determine if there is a carry into the nametable
    // page. The next nametable page is then selected based on the cartridge configuration
    // (four-screen or vertical mirroring). The next nametable index is formed by
    // combining the next nametable page, coarse Y scroll, and next coarse X scroll.
    assign w_v_nt_raw_nxt   = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_nxt_sum[5]};
    assign w_v_nt_page_nxt  = f_cart_nt_page(w_v_nt_raw_nxt);
    assign w_v_nt_idx_nxt   = {w_v_nt_page_nxt, w_v_coarse_y, w_v_coarse_x_nxt};
    assign w_nt_tile_nxt    = f_mmc5_nt_sel(w_v_nt_page_nxt) == 2'd1 ? w_mmc5_fill_tile :
                              f_mmc5_nt_sel(w_v_nt_page_nxt) == 2'd2 ? w_exram_tile_nxt :
                              r_nametable[f_nt_idx(w_v_nt_idx_nxt)];
    // Pattern table address calculations for the next tile. 
    assign w_pat_adr0_nxt  = w_mmc5_on ?
                             (w_mmc5_ext_attr ?
                              f_mmc5_ext_adr(w_exram_ext_nxt, {w_nt_tile_nxt, 1'b0, w_v_fine_y}) :
                              f_mmc5_chr_adr({i_ppu_ctrl[4], w_nt_tile_nxt, 1'b0, w_v_fine_y}, w_mmc5_bg_b)) :
                             i_cart_mapper4_active ?
                             f_mapper4_chr_adr({i_ppu_ctrl[4], w_nt_tile_nxt, 1'b0, w_v_fine_y}) :
                             w_bg_pattern_base_nxt + {w_nt_tile_nxt, 4'b0000} + {14'b0, w_v_fine_y};
    assign w_pat_adr1_nxt  = w_pat_adr0_nxt + 18'd8;
`ifndef NES_SYNC_CHR
    assign w_pat_lo_nxt     = r_chr[w_pat_adr0_nxt];
    assign w_pat_hi_nxt     = r_chr[w_pat_adr1_nxt];
`else
    assign w_pat_lo_nxt     = r_chr_b_lo;           // Read at the previous clock's address
    assign w_pat_hi_nxt     = r_chr_b_hi;
`endif
    // Fine X pixel selection and pattern byte selection for background rendering.
    assign w_fine_x_sel    = {1'b0, w_nes_x[2:0]} + {1'b0, r_fine_x};
    assign w_use_nxt_tile = w_fine_x_sel[3];
    assign w_bit_sel       = w_fine_x_sel[2:0];
    assign w_attr_coarse_x = w_use_nxt_tile ? w_v_coarse_x_nxt : w_v_coarse_x;
    assign w_attr_nt_page  = w_use_nxt_tile ? w_v_nt_page_nxt  : w_bg_nt_page;
`ifndef NES_SYNC_CHR
    assign w_sel_lo        = w_use_nxt_tile ? w_pat_lo_nxt : w_bg_pattern_low;
    assign w_sel_hi        = w_use_nxt_tile ? w_pat_hi_nxt : w_bg_pattern_high;
`else
    assign w_sel_lo        = r_d_use_nxt ? w_pat_lo_nxt : w_bg_pattern_low;
    assign w_sel_hi        = r_d_use_nxt ? w_pat_hi_nxt : w_bg_pattern_high;
`endif
    // MMC1 sprite banks for pattern tables $0000 and $1000, as the background's: two 4 KB
    // banks, or in 8 KB mode the two halves of one (CHR bank 0 without its low bit, PPU
    // A12 picking the half). AxROM reports itself as MMC1 in 8 KB mode, bank 0.
    wire [4:0] w_m1_spr_bank0 = i_cart_chr_4k_mode ? w_chr_bank0 : {i_cart_chr_bank0[4:1], 1'b0};
    wire [4:0] w_m1_spr_bank1 = i_cart_chr_4k_mode ? w_chr_bank1 : {i_cart_chr_bank0[4:1], 1'b1};
    // Background pattern table base address selection based on PPU control register.
    // CNROM (mapper 3) switches all 8 KB: the bank is CHR A17-A13 and PPUCTRL picks the
    // half (A12), as without a mapper.
    assign w_bg_pattern_base = i_cart_mapper3_active ?
                                {i_cart_mapper3_chr_bank, i_ppu_ctrl[4], 12'b0} :
                               i_cart_mapper1_active ?
                                (i_cart_chr_4k_mode ?
                                 (i_ppu_ctrl[4] ? {1'b0, w_chr_bank1, 12'b0} :
                                                  {1'b0, w_chr_bank0, 12'b0}) :
                                 {1'b0, i_cart_chr_bank0[4:1], i_ppu_ctrl[4], 12'b0}) :
                                (i_ppu_ctrl[4] ? 18'h01000 : 18'h00000);
    // The next tile's base: the same, but for the MMC2, whose current tile may switch it.
    assign w_bg_pattern_base_nxt = w_mmc2_on ? {1'b0, w_mmc2_bg_bank_nxt, 12'b0} : w_bg_pattern_base;
    assign w_bg_pattern_adr0 = w_mmc5_on ?
                                (w_mmc5_ext_attr ?
                                 f_mmc5_ext_adr(w_exram_ext_cur, {w_nt_tile, 1'b0, w_bg_fine_y}) :
                                 f_mmc5_chr_adr({i_ppu_ctrl[4], w_nt_tile, 1'b0, w_bg_fine_y}, w_mmc5_bg_b)) :
                                i_cart_mapper4_active ?
                                f_mapper4_chr_adr({i_ppu_ctrl[4], w_nt_tile, 1'b0, w_bg_fine_y}) :
                                w_bg_pattern_base + {w_nt_tile, 4'b0000} + {14'b0, w_bg_fine_y};
    assign w_bg_pattern_adr1 = w_bg_pattern_adr0 + 18'd8;
`ifndef NES_SYNC_CHR
    assign w_bg_pattern_low   = r_chr[w_bg_pattern_adr0];
    assign w_bg_pattern_high  = r_chr[w_bg_pattern_adr1];
`else
    assign w_bg_pattern_low   = r_chr_a_lo;         // Read at the previous clock's address
    assign w_bg_pattern_high  = r_chr_a_hi;
`endif
    // Background pixel bits and palette index calculations.
`ifndef NES_SYNC_CHR
    assign w_bg_pixel_bits = {w_sel_hi[7 - w_bit_sel], w_sel_lo[7 - w_bit_sel]};
    assign w_bg_opaque = (w_bg_pixel_bits != 2'b00);
    assign w_bg_palette_idx = w_bg_visible ? {w_bg_attr_bits, w_bg_pixel_bits} : 4'h0;    // else the backdrop, $3F00
`else
    assign w_bg_pixel_bits = {w_sel_hi[7 - r_d_bit_sel], w_sel_lo[7 - r_d_bit_sel]};
    assign w_bg_opaque = (w_bg_pixel_bits != 2'b00);
    assign w_bg_palette_idx = w_bg_visible ? {r_d_attr_bits, w_bg_pixel_bits} : 4'h0;     // else the backdrop, $3F00
`endif
    assign w_bg_palette_adr  = f_pal_adr({1'b0, w_bg_palette_idx});
    assign w_bg_palette_byte  = r_pal[w_bg_palette_adr];
    assign w_bg_rgb24 = f_nes_rgb_masked(w_bg_palette_byte[5:0], i_ppu_mask);
    assign w_bg_r8 = w_bg_rgb24[23:16];
    assign w_bg_g8 = w_bg_rgb24[15:8];
    assign w_bg_b8 = w_bg_rgb24[7:0];
    // Output assignments for rendering.
    assign w_nt_idx = w_bg_nt_idx;
    assign w_nt_tile = f_mmc5_nt_sel(w_bg_nt_page) == 2'd1 ? w_mmc5_fill_tile :
                       f_mmc5_nt_sel(w_bg_nt_page) == 2'd2 ? w_exram_tile :
                       r_nametable[f_nt_idx(w_bg_nt_idx)];
    assign w_pal_adr = w_bg_palette_adr;
    assign w_pal_dat = w_bg_palette_byte;
    assign w_rgb24 = w_bg_rgb24;
    assign w_r8 = w_bg_r8;
    assign w_g8 = w_bg_g8;
    assign w_b8 = w_bg_b8;
    // Sprite evaluation window control.
    assign w_spr_eval_step  = 10'(r_h - SPR_EVAL_START);
    assign w_spr_fetch_step = 10'(r_h - SPR_FETCH_START);
    assign w_spr_eval_act   = (r_h >= SPR_EVAL_START)  && (r_h < (SPR_EVAL_START + 64));
    assign w_spr_fetch_act  = (r_h >= SPR_FETCH_START) && (r_h < (SPR_FETCH_START + 8));
    assign w_spr_eval_idx   = w_spr_eval_step[5:0];
    assign w_spr_fetch_slot = w_spr_fetch_step[2:0];
    assign w_spr_height     = i_ppu_ctrl[5] ? 5'd16 : 5'd8;
    // Evaluation targets the NES scanline the *next* VGA line will display.
    assign w_eval_v         = (r_v == (V_TOTAL - 1)) ? 10'd0 : (r_v + 10'd1);
    assign w_eval_y9        = {1'b0, w_eval_v[8:1]};
    assign w_eval_in_view   = (w_eval_v < NES_WIN_H);
    assign w_nes_x9 = {1'b0, w_nes_x};
    assign w_nes_y9 = {1'b0, w_nes_y};
    // VGA output assignments for rendering.
`ifndef NES_SYNC_CHR
    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
`else
    assign o_hsync = r_d_hsync;
    assign o_vsync = r_d_vsync;
`endif
`ifndef NES_SYNC_CHR
    assign o_r     = (w_visible && w_in_nes_view && w_sprite_visible && (!w_sprite_behind_bg || !w_bg_visible)) ? w_sprite_rgb[23:16] :
                     (w_visible && w_in_nes_view) ? w_bg_r8 : 8'h00;
    assign o_g     = (w_visible && w_in_nes_view && w_sprite_visible && (!w_sprite_behind_bg || !w_bg_visible)) ? w_sprite_rgb[15:8] :
                     (w_visible && w_in_nes_view) ? w_bg_g8 : 8'h00;
    assign o_b     = (w_visible && w_in_nes_view && w_sprite_visible && (!w_sprite_behind_bg || !w_bg_visible)) ? w_sprite_rgb[7:0] :
                     (w_visible && w_in_nes_view) ? w_bg_b8 : 8'h00;
`else
    assign o_r     = (r_d_view && r_d_spr_vis && (!r_d_spr_behind || !w_bg_visible)) ? r_d_spr_rgb[23:16] :
                     r_d_view ? w_bg_r8 : 8'h00;
    assign o_g     = (r_d_view && r_d_spr_vis && (!r_d_spr_behind || !w_bg_visible)) ? r_d_spr_rgb[15:8] :
                     r_d_view ? w_bg_g8 : 8'h00;
    assign o_b     = (r_d_view && r_d_spr_vis && (!r_d_spr_behind || !w_bg_visible)) ? r_d_spr_rgb[7:0] :
                     r_d_view ? w_bg_b8 : 8'h00;
`endif
    assign o_ppu_vblank = w_vblank;

    // NES attribute bytes encode a 2-bit palette selector for each 2x2 tile quadrant.
    always_comb begin
        unique case ({w_v_coarse_y[1], w_attr_coarse_x[1]})   // Select the correct 2-bit palette from the attribute byte based on the coarse X and Y tile coordinates.
            2'b00: w_bg_attr_bits = w_bg_attr_byte[1:0];   // Top-left quadrant (tiles 0,0 to 1,1)
            2'b01: w_bg_attr_bits = w_bg_attr_byte[3:2];   // Top-right quadrant (tiles 2,0 to 3,1)
            2'b10: w_bg_attr_bits = w_bg_attr_byte[5:4];   // Bottom-left quadrant (tiles 0,2 to 1,3)
            default: w_bg_attr_bits = w_bg_attr_byte[7:6]; // Bottom-right quadrant (tiles 2,2 to 3,3)
        endcase
        if (w_mmc5_ext_attr)                                // MMC5 extended attributes: the tile's own ExRAM byte
            w_bg_attr_bits = w_use_nxt_tile ? w_exram_ext_nxt[7:6] : w_exram_ext_cur[7:6];

`ifndef NES_SYNC_CHR
        w_bg_visible = w_bg_opaque && i_ppu_mask[3] && ((w_nes_x >= 8'd8) || i_ppu_mask[1]);
`else
        w_bg_visible = w_bg_opaque && i_ppu_mask[3] && r_d_x_ok;
`endif
    end

    // Sprite rendering on the pixel path. Evaluation and pattern fetch happen
    // sequentially during horizontal blanking (see the sprite evaluation block below),
    // so this reduces to an 8-way compare against latched secondary OAM.
    //
    // Expressed as continuous assigns (per-slot terms plus a priority fold), not a
    // procedural always_comb loop, because XST's HDL compiler rejects a memory array
    // (r_pal here) appearing in an always block's sensitivity list; continuous
    // assignments never construct one, so array reads are safe there regardless of
    // index width. Also fully unrolled rather than generate/genvar, since XST
    // mishandles sv2v's genvar-to-localparam translation when the genvar is
    // bit-selected (the old g_slot[2:0] usage).
    wire [8:0] w_spr_col      [0:7];
    wire       w_spr_in_range [0:7];
    wire [2:0] w_spr_bit      [0:7];
    wire [1:0] w_spr_pix      [0:7];
    wire       w_spr_opaque   [0:7];
    wire [4:0] w_spr_pal_adr  [0:7];
    wire [7:0] w_spr_pal_byte [0:7];

    // Per-slot combinational terms, fully unrolled (not a generate/genvar loop):
    // XST's HDL compiler mishandles sv2v's genvar-to-localparam translation when the
    // genvar is bit-selected (g_slot[2:0] below), so slots are spelled out explicitly.
    assign w_spr_col[0]      = w_nes_x9 - {1'b0, r_sec_x[0]};
    assign w_spr_in_range[0] = (0 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[0]}) &&
                                 (w_spr_col[0] < 9'd8);
    assign w_spr_bit[0]      = r_sec_attr[0][6] ? w_spr_col[0][2:0]
                                                   : (3'd7 - w_spr_col[0][2:0]);
    assign w_spr_pix[0]      = {r_sec_pat_hi[0][w_spr_bit[0]],
                                  r_sec_pat_lo[0][w_spr_bit[0]]};
    assign w_spr_opaque[0]   = w_spr_in_range[0] && (w_spr_pix[0] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[0]  = 5'h10 + {r_sec_attr[0][1:0], w_spr_pix[0]};
    assign w_spr_pal_byte[0] = r_pal[f_pal_adr(w_spr_pal_adr[0])];

    assign w_spr_col[1]      = w_nes_x9 - {1'b0, r_sec_x[1]};
    assign w_spr_in_range[1] = (1 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[1]}) &&
                                 (w_spr_col[1] < 9'd8);
    assign w_spr_bit[1]      = r_sec_attr[1][6] ? w_spr_col[1][2:0]
                                                   : (3'd7 - w_spr_col[1][2:0]);
    assign w_spr_pix[1]      = {r_sec_pat_hi[1][w_spr_bit[1]],
                                  r_sec_pat_lo[1][w_spr_bit[1]]};
    assign w_spr_opaque[1]   = w_spr_in_range[1] && (w_spr_pix[1] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[1]  = 5'h10 + {r_sec_attr[1][1:0], w_spr_pix[1]};
    assign w_spr_pal_byte[1] = r_pal[f_pal_adr(w_spr_pal_adr[1])];

    assign w_spr_col[2]      = w_nes_x9 - {1'b0, r_sec_x[2]};
    assign w_spr_in_range[2] = (2 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[2]}) &&
                                 (w_spr_col[2] < 9'd8);
    assign w_spr_bit[2]      = r_sec_attr[2][6] ? w_spr_col[2][2:0]
                                                   : (3'd7 - w_spr_col[2][2:0]);
    assign w_spr_pix[2]      = {r_sec_pat_hi[2][w_spr_bit[2]],
                                  r_sec_pat_lo[2][w_spr_bit[2]]};
    assign w_spr_opaque[2]   = w_spr_in_range[2] && (w_spr_pix[2] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[2]  = 5'h10 + {r_sec_attr[2][1:0], w_spr_pix[2]};
    assign w_spr_pal_byte[2] = r_pal[f_pal_adr(w_spr_pal_adr[2])];

    assign w_spr_col[3]      = w_nes_x9 - {1'b0, r_sec_x[3]};
    assign w_spr_in_range[3] = (3 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[3]}) &&
                                 (w_spr_col[3] < 9'd8);
    assign w_spr_bit[3]      = r_sec_attr[3][6] ? w_spr_col[3][2:0]
                                                   : (3'd7 - w_spr_col[3][2:0]);
    assign w_spr_pix[3]      = {r_sec_pat_hi[3][w_spr_bit[3]],
                                  r_sec_pat_lo[3][w_spr_bit[3]]};
    assign w_spr_opaque[3]   = w_spr_in_range[3] && (w_spr_pix[3] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[3]  = 5'h10 + {r_sec_attr[3][1:0], w_spr_pix[3]};
    assign w_spr_pal_byte[3] = r_pal[f_pal_adr(w_spr_pal_adr[3])];

    assign w_spr_col[4]      = w_nes_x9 - {1'b0, r_sec_x[4]};
    assign w_spr_in_range[4] = (4 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[4]}) &&
                                 (w_spr_col[4] < 9'd8);
    assign w_spr_bit[4]      = r_sec_attr[4][6] ? w_spr_col[4][2:0]
                                                   : (3'd7 - w_spr_col[4][2:0]);
    assign w_spr_pix[4]      = {r_sec_pat_hi[4][w_spr_bit[4]],
                                  r_sec_pat_lo[4][w_spr_bit[4]]};
    assign w_spr_opaque[4]   = w_spr_in_range[4] && (w_spr_pix[4] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[4]  = 5'h10 + {r_sec_attr[4][1:0], w_spr_pix[4]};
    assign w_spr_pal_byte[4] = r_pal[f_pal_adr(w_spr_pal_adr[4])];

    assign w_spr_col[5]      = w_nes_x9 - {1'b0, r_sec_x[5]};
    assign w_spr_in_range[5] = (5 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[5]}) &&
                                 (w_spr_col[5] < 9'd8);
    assign w_spr_bit[5]      = r_sec_attr[5][6] ? w_spr_col[5][2:0]
                                                   : (3'd7 - w_spr_col[5][2:0]);
    assign w_spr_pix[5]      = {r_sec_pat_hi[5][w_spr_bit[5]],
                                  r_sec_pat_lo[5][w_spr_bit[5]]};
    assign w_spr_opaque[5]   = w_spr_in_range[5] && (w_spr_pix[5] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[5]  = 5'h10 + {r_sec_attr[5][1:0], w_spr_pix[5]};
    assign w_spr_pal_byte[5] = r_pal[f_pal_adr(w_spr_pal_adr[5])];

    assign w_spr_col[6]      = w_nes_x9 - {1'b0, r_sec_x[6]};
    assign w_spr_in_range[6] = (6 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[6]}) &&
                                 (w_spr_col[6] < 9'd8);
    assign w_spr_bit[6]      = r_sec_attr[6][6] ? w_spr_col[6][2:0]
                                                   : (3'd7 - w_spr_col[6][2:0]);
    assign w_spr_pix[6]      = {r_sec_pat_hi[6][w_spr_bit[6]],
                                  r_sec_pat_lo[6][w_spr_bit[6]]};
    assign w_spr_opaque[6]   = w_spr_in_range[6] && (w_spr_pix[6] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[6]  = 5'h10 + {r_sec_attr[6][1:0], w_spr_pix[6]};
    assign w_spr_pal_byte[6] = r_pal[f_pal_adr(w_spr_pal_adr[6])];

    assign w_spr_col[7]      = w_nes_x9 - {1'b0, r_sec_x[7]};
    assign w_spr_in_range[7] = (7 < int'(r_sec_cnt)) &&
                                 (w_nes_x9 >= {1'b0, r_sec_x[7]}) &&
                                 (w_spr_col[7] < 9'd8);
    assign w_spr_bit[7]      = r_sec_attr[7][6] ? w_spr_col[7][2:0]
                                                   : (3'd7 - w_spr_col[7][2:0]);
    assign w_spr_pix[7]      = {r_sec_pat_hi[7][w_spr_bit[7]],
                                  r_sec_pat_lo[7][w_spr_bit[7]]};
    assign w_spr_opaque[7]   = w_spr_in_range[7] && (w_spr_pix[7] != 2'b00) &&
                                 i_ppu_mask[4] && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
    assign w_spr_pal_adr[7]  = 5'h10 + {r_sec_attr[7][1:0], w_spr_pix[7]};
    assign w_spr_pal_byte[7] = r_pal[f_pal_adr(w_spr_pal_adr[7])];

    // Priority fold: chain[8] is the "nothing opaque" base case; chain[i] takes slot i
    // if it's opaque, otherwise falls through to chain[i+1]. chain[0] is therefore the
    // lowest-index (highest-priority) opaque slot, matching NES sprite priority.
    wire        w_sprite_visible_chain    [0:8];
    wire        w_sprite_behind_bg_chain  [0:8];
    wire [1:0]  w_sprite_pixel_bits_chain [0:8];
    wire        w_sprite_is_spr0_chain    [0:8];
    wire [2:0]  w_sprite_idx_chain        [0:8];
    wire [23:0] w_sprite_rgb_chain        [0:8];

    assign w_sprite_visible_chain[8]    = 1'b0;
    assign w_sprite_behind_bg_chain[8]  = 1'b0;
    assign w_sprite_pixel_bits_chain[8] = 2'b00;
    assign w_sprite_is_spr0_chain[8]    = 1'b0;
    assign w_sprite_idx_chain[8]        = 3'd0;
    assign w_sprite_rgb_chain[8]        = 24'h000000;

    assign w_sprite_visible_chain[7]    = w_spr_opaque[7] ? 1'b1
                                             : w_sprite_visible_chain[8];
    assign w_sprite_behind_bg_chain[7]  = w_spr_opaque[7] ? r_sec_attr[7][5]
                                             : w_sprite_behind_bg_chain[8];
    assign w_sprite_pixel_bits_chain[7] = w_spr_opaque[7] ? w_spr_pix[7]
                                             : w_sprite_pixel_bits_chain[8];
    assign w_sprite_is_spr0_chain[7]    = w_spr_opaque[7] ? r_sec_spr0[7]
                                             : w_sprite_is_spr0_chain[8];
    assign w_sprite_idx_chain[7]        = w_spr_opaque[7] ? 3'd7
                                             : w_sprite_idx_chain[8];
    assign w_sprite_rgb_chain[7]        = w_spr_opaque[7] ? f_nes_rgb_masked(w_spr_pal_byte[7][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[8];

    assign w_sprite_visible_chain[6]    = w_spr_opaque[6] ? 1'b1
                                             : w_sprite_visible_chain[7];
    assign w_sprite_behind_bg_chain[6]  = w_spr_opaque[6] ? r_sec_attr[6][5]
                                             : w_sprite_behind_bg_chain[7];
    assign w_sprite_pixel_bits_chain[6] = w_spr_opaque[6] ? w_spr_pix[6]
                                             : w_sprite_pixel_bits_chain[7];
    assign w_sprite_is_spr0_chain[6]    = w_spr_opaque[6] ? r_sec_spr0[6]
                                             : w_sprite_is_spr0_chain[7];
    assign w_sprite_idx_chain[6]        = w_spr_opaque[6] ? 3'd6
                                             : w_sprite_idx_chain[7];
    assign w_sprite_rgb_chain[6]        = w_spr_opaque[6] ? f_nes_rgb_masked(w_spr_pal_byte[6][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[7];

    assign w_sprite_visible_chain[5]    = w_spr_opaque[5] ? 1'b1
                                             : w_sprite_visible_chain[6];
    assign w_sprite_behind_bg_chain[5]  = w_spr_opaque[5] ? r_sec_attr[5][5]
                                             : w_sprite_behind_bg_chain[6];
    assign w_sprite_pixel_bits_chain[5] = w_spr_opaque[5] ? w_spr_pix[5]
                                             : w_sprite_pixel_bits_chain[6];
    assign w_sprite_is_spr0_chain[5]    = w_spr_opaque[5] ? r_sec_spr0[5]
                                             : w_sprite_is_spr0_chain[6];
    assign w_sprite_idx_chain[5]        = w_spr_opaque[5] ? 3'd5
                                             : w_sprite_idx_chain[6];
    assign w_sprite_rgb_chain[5]        = w_spr_opaque[5] ? f_nes_rgb_masked(w_spr_pal_byte[5][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[6];

    assign w_sprite_visible_chain[4]    = w_spr_opaque[4] ? 1'b1
                                             : w_sprite_visible_chain[5];
    assign w_sprite_behind_bg_chain[4]  = w_spr_opaque[4] ? r_sec_attr[4][5]
                                             : w_sprite_behind_bg_chain[5];
    assign w_sprite_pixel_bits_chain[4] = w_spr_opaque[4] ? w_spr_pix[4]
                                             : w_sprite_pixel_bits_chain[5];
    assign w_sprite_is_spr0_chain[4]    = w_spr_opaque[4] ? r_sec_spr0[4]
                                             : w_sprite_is_spr0_chain[5];
    assign w_sprite_idx_chain[4]        = w_spr_opaque[4] ? 3'd4
                                             : w_sprite_idx_chain[5];
    assign w_sprite_rgb_chain[4]        = w_spr_opaque[4] ? f_nes_rgb_masked(w_spr_pal_byte[4][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[5];

    assign w_sprite_visible_chain[3]    = w_spr_opaque[3] ? 1'b1
                                             : w_sprite_visible_chain[4];
    assign w_sprite_behind_bg_chain[3]  = w_spr_opaque[3] ? r_sec_attr[3][5]
                                             : w_sprite_behind_bg_chain[4];
    assign w_sprite_pixel_bits_chain[3] = w_spr_opaque[3] ? w_spr_pix[3]
                                             : w_sprite_pixel_bits_chain[4];
    assign w_sprite_is_spr0_chain[3]    = w_spr_opaque[3] ? r_sec_spr0[3]
                                             : w_sprite_is_spr0_chain[4];
    assign w_sprite_idx_chain[3]        = w_spr_opaque[3] ? 3'd3
                                             : w_sprite_idx_chain[4];
    assign w_sprite_rgb_chain[3]        = w_spr_opaque[3] ? f_nes_rgb_masked(w_spr_pal_byte[3][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[4];

    assign w_sprite_visible_chain[2]    = w_spr_opaque[2] ? 1'b1
                                             : w_sprite_visible_chain[3];
    assign w_sprite_behind_bg_chain[2]  = w_spr_opaque[2] ? r_sec_attr[2][5]
                                             : w_sprite_behind_bg_chain[3];
    assign w_sprite_pixel_bits_chain[2] = w_spr_opaque[2] ? w_spr_pix[2]
                                             : w_sprite_pixel_bits_chain[3];
    assign w_sprite_is_spr0_chain[2]    = w_spr_opaque[2] ? r_sec_spr0[2]
                                             : w_sprite_is_spr0_chain[3];
    assign w_sprite_idx_chain[2]        = w_spr_opaque[2] ? 3'd2
                                             : w_sprite_idx_chain[3];
    assign w_sprite_rgb_chain[2]        = w_spr_opaque[2] ? f_nes_rgb_masked(w_spr_pal_byte[2][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[3];

    assign w_sprite_visible_chain[1]    = w_spr_opaque[1] ? 1'b1
                                             : w_sprite_visible_chain[2];
    assign w_sprite_behind_bg_chain[1]  = w_spr_opaque[1] ? r_sec_attr[1][5]
                                             : w_sprite_behind_bg_chain[2];
    assign w_sprite_pixel_bits_chain[1] = w_spr_opaque[1] ? w_spr_pix[1]
                                             : w_sprite_pixel_bits_chain[2];
    assign w_sprite_is_spr0_chain[1]    = w_spr_opaque[1] ? r_sec_spr0[1]
                                             : w_sprite_is_spr0_chain[2];
    assign w_sprite_idx_chain[1]        = w_spr_opaque[1] ? 3'd1
                                             : w_sprite_idx_chain[2];
    assign w_sprite_rgb_chain[1]        = w_spr_opaque[1] ? f_nes_rgb_masked(w_spr_pal_byte[1][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[2];

    assign w_sprite_visible_chain[0]    = w_spr_opaque[0] ? 1'b1
                                             : w_sprite_visible_chain[1];
    assign w_sprite_behind_bg_chain[0]  = w_spr_opaque[0] ? r_sec_attr[0][5]
                                             : w_sprite_behind_bg_chain[1];
    assign w_sprite_pixel_bits_chain[0] = w_spr_opaque[0] ? w_spr_pix[0]
                                             : w_sprite_pixel_bits_chain[1];
    assign w_sprite_is_spr0_chain[0]    = w_spr_opaque[0] ? r_sec_spr0[0]
                                             : w_sprite_is_spr0_chain[1];
    assign w_sprite_idx_chain[0]        = w_spr_opaque[0] ? 3'd0
                                             : w_sprite_idx_chain[1];
    assign w_sprite_rgb_chain[0]        = w_spr_opaque[0] ? f_nes_rgb_masked(w_spr_pal_byte[0][5:0], i_ppu_mask)
                                             : w_sprite_rgb_chain[1];


    assign w_sprite_visible    = w_sprite_visible_chain[0];
    assign w_sprite_behind_bg  = w_sprite_behind_bg_chain[0];
    assign w_sprite_pixel_bits = w_sprite_pixel_bits_chain[0];
    assign w_sprite_is_spr0    = w_sprite_is_spr0_chain[0];
    assign w_sprite_idx        = w_sprite_idx_chain[0];
    assign w_sprite_rgb        = w_sprite_rgb_chain[0];

    assign o_sprite_overflow = r_sprite_overflow_status;
    // Sprite zero hit detection (first sprite in OAM).
`ifndef NES_SYNC_CHR
    wire w_sprite0_hit_event = w_sprite_visible &&                // A sprite pixel is showing here.
                    w_sprite_is_spr0 &&                     // It came from OAM sprite 0.
                    w_bg_visible &&                         // The background pixel is visible and opaque.
                    (w_nes_x != 8'd255);                    // Sprite zero hit never fires at x=255.
`else
    wire w_sprite0_hit_event = r_d_spr_vis && r_d_spr0 && w_bg_visible && r_d_x_not255;
`endif
`ifdef NES_FRAME_BUFFER
    assign o_sprite0_hit = r_sprite0_hit_status;
`else
    assign o_sprite0_hit = r_sprite0_hit_status | w_sprite0_hit_event;
`endif

    //-----------------------------------------------------------------------------------
    // Sprite Evaluation and Pattern Fetch
    //-----------------------------------------------------------------------------------
    // Runs during horizontal blanking for the scanline the next VGA line will show: one
    // OAM entry per clock for 64 clocks, then one pattern fetch per occupied slot. The
    // buffer is single-ported in time -- evaluation starts only after the visible window
    // closes, and the results are consumed by the pixel path on the following line.
    always_ff @(posedge i_pix_clk) begin
        // PPUSTATUS sprite overflow clears at the pre-render line, with sprite 0 hit
        // (the same point r_sprite0_hit_status clears). It used to have no reset and no
        // clear: once a scanline overflowed it stayed set for good (and was X from power-
        // on in a 4-state simulator, which is how Questa found it).
        if (!i_rst_n || ((r_v == 10'(V_TOTAL - 3)) && (r_h == 10'd0)))
            r_sprite_overflow_status <= 1'b0;

        if (!i_rst_n) begin
            r_sec_cnt      <= 4'd0;
            r_sec_overflow <= 1'b0;
        end else if (r_h == NES_X_END) begin
            r_sec_cnt      <= 4'd0;
            r_sec_overflow <= 1'b0;
        end else if (w_spr_eval_act && w_eval_in_view) begin
            logic [7:0] spr_y;
            logic [7:0] spr_tile;
            logic [7:0] spr_attr;
            logic [7:0] spr_x;
            logic [8:0] spr_top;
            logic [8:0] spr_row_raw;
            logic [3:0] spr_row;

            spr_y       = r_oam[{w_spr_eval_idx, 2'b00}];
            spr_tile    = r_oam[{w_spr_eval_idx, 2'b01}];
            spr_attr    = r_oam[{w_spr_eval_idx, 2'b10}];
            spr_x       = r_oam[{w_spr_eval_idx, 2'b11}];
            spr_top     = {1'b0, spr_y} + 9'd1;
            spr_row_raw = w_eval_y9 - spr_top;

            if ((w_eval_y9 >= spr_top) && (w_eval_y9 < (spr_top + {4'd0, w_spr_height}))) begin
                spr_row = spr_attr[7] ? ((i_ppu_ctrl[5] ? 5'd15 : 5'd7) - spr_row_raw[3:0])
                                      : spr_row_raw[3:0];
                if (r_sec_cnt < 4'd8) begin
                    r_sec_tile[r_sec_cnt[2:0]] <= spr_tile;
                    r_sec_attr[r_sec_cnt[2:0]] <= spr_attr;
                    r_sec_x   [r_sec_cnt[2:0]] <= spr_x;
                    r_sec_row [r_sec_cnt[2:0]] <= spr_row;
                    r_sec_spr0[r_sec_cnt[2:0]] <= (w_spr_eval_idx == 6'd0);
                    r_sec_cnt                  <= r_sec_cnt + 4'd1;
                end else begin
                    r_sec_overflow <= 1'b1;
                    r_sprite_overflow_status <= 1'b1;
                end
            end
        end else if (w_spr_fetch_act) begin
            logic [7:0]  fet_tile;
            logic [3:0]  fet_row;
            logic [17:0] fet_adr;

            fet_tile = r_sec_tile[w_spr_fetch_slot];
            fet_row  = r_sec_row [w_spr_fetch_slot];

            if (w_mmc5_on)                                      // MMC5: sprite set
                fet_adr = i_ppu_ctrl[5] ?
                          f_mmc5_chr_adr({1'b0, fet_tile[0], fet_tile[7:1], fet_row[3], 4'b0000}, 1'b0) :
                          f_mmc5_chr_adr({1'b0, i_ppu_ctrl[3], fet_tile, 4'b0000}, 1'b0);
            else if (i_ppu_ctrl[5])                             // 8x16 sprite mode
                fet_adr = i_cart_mapper4_active ?
                          f_mapper4_chr_adr({1'b0, fet_tile[0], fet_tile[7:1], fet_row[3], 4'b0000}) :
                          i_cart_mapper3_active ?
                          {i_cart_mapper3_chr_bank, fet_tile[0], fet_tile[7:1], fet_row[3], 4'b0000} :
                          i_cart_mapper1_active ?
                          {(fet_tile[0] ? w_m1_spr_bank1 : w_m1_spr_bank0),
                           fet_tile[7:1], fet_row[3], 4'b0000} :
                          {5'b00000, fet_tile[0], fet_tile[7:1], fet_row[3], 4'b0000};
            else                                                // 8x8 sprite mode
                fet_adr = i_cart_mapper4_active ?
                          f_mapper4_chr_adr({1'b0, i_ppu_ctrl[3], fet_tile, 4'b0000}) :
                          i_cart_mapper3_active ?
                          {i_cart_mapper3_chr_bank, i_ppu_ctrl[3], fet_tile, 4'b0000} :
                          i_cart_mapper1_active ?
                          (i_ppu_ctrl[3] ? {w_m1_spr_bank1, fet_tile, 4'b0000} :
                           {w_m1_spr_bank0, fet_tile, 4'b0000}) :
                          {3'b000, i_ppu_ctrl[3], fet_tile, 4'b0000};

            fet_adr = fet_adr + {15'b0, fet_row[2:0]};

`ifndef NES_SYNC_CHR
            if ({1'b0, w_spr_fetch_slot} < r_sec_cnt) begin
                r_sec_pat_lo[w_spr_fetch_slot] <= r_chr[fet_adr];
                r_sec_pat_hi[w_spr_fetch_slot] <= r_chr[fet_adr + 18'd8];
            end else begin
                r_sec_pat_lo[w_spr_fetch_slot] <= 8'h00;
                r_sec_pat_hi[w_spr_fetch_slot] <= 8'h00;
            end
`endif
        end
    end


    // MMC2 latches, stepped in the 2C02's fetch order: the sprites of a scanline, then its
    // 34 background tiles (33 can show). The renderer differs from the 2C02 in three ways:
    //   - It reads a tile and the one after it together. r_mmc2_lat holds the latches
    //     before the current tile and r_mmc2_lat_nxt after it; the second is a clock late,
    //     which the next tile's pixels (never a tile's first two clocks) do not see.
    //   - It draws each scanline on two raster lines. The even line's blanking fetches the
    //     same scanline's sprites again, so it first goes back to the latches as they were
    //     before those sprites (r_mmc2_lat_spr), and the repeat comes out the same.
    //   - It fetches nothing on the pre-render line, where the 2C02's fetches show nothing
    //     but can set a latch. CPU reads of CHR ($2007) do not set one here either.
    // An unused sprite slot fetches tile $FF, which sets nothing, except with 8x16 sprites:
    // there it is the pair $FE/$FF of table $1000, upside down (its attribute byte is $FF
    // too), so on every other eight scanlines it sets latch 1 to $FE.
    generate if (MMC2) begin : g_mmc2
        wire        w_rendering = i_ppu_mask[3] || i_ppu_mask[4];
        wire        w_last_line = (r_v == 10'(V_TOTAL - 1));
        wire        w_bg_walk   = (r_v < 10'(NES_WIN_H)) && (r_h >= 10'(NES_X_OFF)) &&
                                  (r_h < 10'(NES_X_END + 32));
        wire [1:0]  w_bg_step   = f_mmc2_step(r_mmc2_lat, i_ppu_ctrl[4], w_nt_tile, w_v_fine_y);
        wire        w_slot_used = ({1'b0, w_spr_fetch_slot} < r_sec_cnt);
        wire [7:0]  w_slot_tile = r_sec_tile[w_spr_fetch_slot];
        wire [3:0]  w_slot_row  = r_sec_row [w_spr_fetch_slot];
        wire        w_spr_table = !i_ppu_ctrl[5] ? i_ppu_ctrl[3] : (!w_slot_used || w_slot_tile[0]);
        wire [7:0]  w_spr_tile  = !w_slot_used   ? {7'h7F, !(i_ppu_ctrl[5] && w_eval_y9[3])} :
                                  i_ppu_ctrl[5]  ? {w_slot_tile[7:1], w_slot_row[3]} : w_slot_tile;
        reg  [1:0]  r_mmc2_lat_spr;                 // Before the next scanline's sprites

        always_ff @(posedge i_pix_clk) begin : MMC2_LATCH
            r_mmc2_lat_nxt <= w_bg_step;
            if (!i_rst_n || !w_mmc2_on) begin
                r_mmc2_lat     <= 2'b11;
                r_mmc2_lat_spr <= 2'b11;
            end else if (w_rendering && w_raster_step) begin
                if (w_bg_walk && (w_src_x[3:0] == 4'd15))
                    r_mmc2_lat <= w_bg_step;
                else if ((r_h == 10'(SPR_FETCH_START - 1)) && w_eval_in_view) begin
                    if (r_v[0] || w_last_line)
                        r_mmc2_lat_spr <= r_mmc2_lat;
                    else
                        r_mmc2_lat     <= r_mmc2_lat_spr;
                end else if (w_spr_fetch_act && w_eval_in_view)
                    r_mmc2_lat <= f_mmc2_step(r_mmc2_lat, w_spr_table, w_spr_tile, w_slot_row[2:0]);
            end
        end : MMC2_LATCH
    end else begin : g_no_mmc2
        always_comb begin
            r_mmc2_lat     = 2'b11;
            r_mmc2_lat_nxt = 2'b11;
        end
    end endgenerate

    // Maintain minimal PPUDATA read contract for palette + nametable data. Continuous
    // assigns (not always_comb) for the same XST memory-array-in-sensitivity-list
    // reason as the sprite priority mux above.
    wire [17:0] w_chr_cpu_adr = w_mmc5_on ?
                                 f_mmc5_chr_adr(w_ppu_adr, i_ppu_ctrl[5] && w_mmc5_last_b) :
                                i_cart_mapper4_active ?
                                 f_mapper4_chr_adr(w_ppu_adr) :
                                i_cart_mapper3_active ?
                                 {i_cart_mapper3_chr_bank, w_ppu_adr[12:0]} :
                                i_cart_mapper1_active ?
                                 (i_cart_chr_4k_mode ?
                                  (w_ppu_adr[12] ? {1'b0, w_chr_bank1, w_ppu_adr[11:0]} :
                                                   {1'b0, w_chr_bank0, w_ppu_adr[11:0]}) :
                                  {1'b0, i_cart_chr_bank0[4:1], w_ppu_adr[12:0]}) :
                                 {4'b0000, w_ppu_adr};
`ifndef NES_SYNC_CHR
    assign o_ppu_dat_in = ((w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1FFF)) ? r_chr[w_chr_cpu_adr] :          // Pattern table range
`else
    assign o_ppu_dat_in = ((w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1FFF)) ? (r_d_cpu_plane ? r_chr_b_hi : r_chr_b_lo) :
`endif
                           ((w_ppu_adr >= 14'h3F00) && (w_ppu_adr <= 14'h3FFF)) ? r_pal[f_pal_adr(w_ppu_adr[4:0])] : // Palette range
                           ((w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h3EFF)) ? w_ppu_nt_rdat :                  // Nametable range ($3000-$3EFF mirrors $2000-$2EFF)
                           8'h00;
    // A palette read also loads the read buffer from the nametable byte "under" it
    // ($3F00-$3FFF mirrors $2F00-$2FFF; w_ppu_nt_adr already ignores bits 13:12).
    assign o_ppu_dat_underlay = ((w_ppu_adr >= 14'h3F00) && (w_ppu_adr <= 14'h3FFF)) ? w_ppu_nt_rdat : o_ppu_dat_in;

`ifdef NES_FRAME_BUFFER
`ifndef NES_SYNC_CHR
    NES_FRAME_BUFFER_needs_NES_SYNC_CHR u_check ();   // the outputs use the r_d_* signals
`endif
    // NES_FRAME_BUFFER: the raster is locked to the 2C02's scanlines (LINE_LOCK,
    // below). Each NES pixel (the first of its 2x2 VGA pixels) is put out
    // for a frame buffer as its palette index, from the same one-clock-late signals as
    // o_r/o_g/o_b (greyscale as f_nes_rgb_masked applies it; colour emphasis is not
    // carried).
    // Line lock. The frame buffer, not this raster, drives the monitor, so the raster
    // follows the 2C02: each NES scanline is drawn on two lines of the raster that start
    // when i_line_go (or i_frame_go, for scanline 0) says, about 50 dots before the 2C02
    // reaches that scanline. Each odd visible line, and the frame's last, waits at the end
    // of its front porch for the next go, so hsync-to-picture spacing is unchanged. The
    // picture is drawn a little ahead of the 2C02's dots, and sprite 0 hit is reported
    // on the dot the 2C02 would report it (below).
    reg         r_go_line;                          // i_line_go seen, not yet used
    reg         r_go_frame;                         // i_frame_go seen, not yet used
    wire        w_hold_point = (r_h == 10'(H_VISIBLE + H_FRONT - 1)) && r_v[0] &&
                               ((r_v < 10'(NES_WIN_H - 1)) || (r_v == 10'(V_TOTAL - 1)));
    wire        w_frame_line = (r_v == 10'(V_TOTAL - 1));
    wire        w_hold       = w_hold_point && (w_frame_line ? !r_go_frame : !r_go_line);
    wire        w_frame_release = w_hold_point && w_frame_line && r_go_frame;
    assign      w_raster_step = !w_hold;
    reg  [14:0] r_v_lock;                           // v for the scanline the last go started
    reg         r_d_fb_we;
    reg  [ 7:0] r_d_fb_x;
    reg  [ 7:0] r_d_fb_y;
    reg  [ 5:0] r_d_spr_idx6;
    reg         r_d_grey;
    wire [ 5:0] w_fb_idx_raw;
    // The pixel the hit event belongs to (the event is a clock late with NES_SYNC_CHR).
    reg         r_hit_pending;                      // A hit drawn, its dot not yet reached
    reg  [ 7:0] r_hit_x;
    reg  [ 7:0] r_hit_y;
  `ifdef NES_SYNC_CHR
    wire [ 7:0] w_hit_x = r_d_fb_x;
    wire [ 7:0] w_hit_y = r_d_fb_y;
  `else
    wire [ 7:0] w_hit_x = w_nes_x;
    wire [ 7:0] w_hit_y = w_nes_y;
  `endif

    always_ff @(posedge i_pix_clk) begin : LINE_LOCK
        if (!i_rst_n) begin
            r_go_line  <= 1'b0;
            r_go_frame <= 1'b0;
        end
        else if (w_frame_release) begin
            r_go_line  <= 1'b0;
            r_go_frame <= 1'b0;
        end
        else begin
            if (i_line_go)
                r_go_line <= 1'b1;
            else if (w_hold_point && !w_frame_line && r_go_line)
                r_go_line <= 1'b0;
            if (i_frame_go)
                r_go_frame <= 1'b1;
        end
    end : LINE_LOCK

    // The go comes after the 2C02 has copied t to v for the scanline (dot 257; vertically
    // dots 280-304 of the pre-render line) and before it fetches its first tile (dot 321).
    always_ff @(posedge i_pix_clk) begin : LINE_SCROLL
        if (!i_rst_n)
            r_v_lock <= 15'd0;
        else if (i_line_go || i_frame_go)
            r_v_lock <= i_ppu_v;
    end : LINE_SCROLL

    always_ff @(posedge i_pix_clk) begin : FRAME_BUFFER_PIXEL
        r_d_fb_we    <= w_visible && w_in_nes_view && !w_src_x[0] && !r_v[0];
        r_d_fb_x     <= w_nes_x;
        r_d_fb_y     <= w_nes_y;
        r_d_spr_idx6 <= w_spr_pal_byte[w_sprite_idx][5:0];
        r_d_grey     <= i_ppu_mask[0];
    end : FRAME_BUFFER_PIXEL

    assign w_fb_idx_raw = (r_d_spr_vis && (!r_d_spr_behind || !w_bg_visible)) ? r_d_spr_idx6 :
                          w_bg_palette_byte[5:0];
    assign o_fb_we  = r_d_fb_we;
    assign o_fb_x   = r_d_fb_x;
    assign o_fb_y   = r_d_fb_y;
    assign o_fb_idx = r_d_grey ? {w_fb_idx_raw[5:4], 4'b0000} : w_fb_idx_raw;
`else
    assign w_raster_step = 1'b1;
`endif

`ifdef NES_SYNC_CHR
    // Sprite fetch address (the same as fet_adr in the evaluation block above).
    wire [ 7:0] w_fet_tile = r_sec_tile[w_spr_fetch_slot];
    wire [ 3:0] w_fet_row  = r_sec_row [w_spr_fetch_slot];
    wire [17:0] w_fet_base = w_mmc5_on ?
                             (i_ppu_ctrl[5] ?
                              f_mmc5_chr_adr({1'b0, w_fet_tile[0], w_fet_tile[7:1], w_fet_row[3], 4'b0000}, 1'b0) :
                              f_mmc5_chr_adr({1'b0, i_ppu_ctrl[3], w_fet_tile, 4'b0000}, 1'b0)) :
                             i_ppu_ctrl[5] ?
                             (i_cart_mapper4_active ?
                              f_mapper4_chr_adr({1'b0, w_fet_tile[0], w_fet_tile[7:1], w_fet_row[3], 4'b0000}) :
                              i_cart_mapper3_active ? {i_cart_mapper3_chr_bank, w_fet_tile[0], w_fet_tile[7:1], w_fet_row[3], 4'b0000} :
                              i_cart_mapper1_active ?
                              {(w_fet_tile[0] ? w_m1_spr_bank1 : w_m1_spr_bank0),
                               w_fet_tile[7:1], w_fet_row[3], 4'b0000} :
                              {5'b00000, w_fet_tile[0], w_fet_tile[7:1], w_fet_row[3], 4'b0000}) :
                             (i_cart_mapper4_active ?
                              f_mapper4_chr_adr({1'b0, i_ppu_ctrl[3], w_fet_tile, 4'b0000}) :
                              i_cart_mapper3_active ? {i_cart_mapper3_chr_bank, i_ppu_ctrl[3], w_fet_tile, 4'b0000} :
                              i_cart_mapper1_active ?
                              (i_ppu_ctrl[3] ? {w_m1_spr_bank1, w_fet_tile, 4'b0000} :
                               {w_m1_spr_bank0, w_fet_tile, 4'b0000}) :
                              {3'b000, i_ppu_ctrl[3], w_fet_tile, 4'b0000});
    wire [17:0] w_fet_adr  = w_fet_base + {15'b0, w_fet_row[2:0]};

    // Plane address: drop address bit 3 (the plane) and keep what the planes hold.
    wire [16:0] w_chr_a_full = (w_spr_fetch_act ? {w_fet_adr[17:4], w_fet_adr[2:0]}
                                                : {w_bg_pattern_adr0[17:4], w_bg_pattern_adr0[2:0]})
`ifdef NES_RUNTIME_CART
                               & {i_rt_chr_mask[16:4], i_rt_chr_mask[2:0]}
`endif
                               ;
`ifdef NES_RUNTIME_CART
    // CHR RAM when the loaded game has no CHR ROM; the board's CHR bytes (in reset) take
    // port B; every address is masked to the game's CHR size, so its banks mirror.
    wire        w_chr_wr     = (i_ppu_dat_wr && i_rt_chr_ram && (w_ppu_adr <= 14'h1FFF)) || i_rt_chr_we;
    // Port B is the CPU's ($2007) outside the NES view, for a CHR write, and whenever
    // background rendering is off: the raster is locked to the 2C02 in the frame-buffer
    // build, so the view covers every visible scanline even with $2001 = 0, and a $2007
    // read of CHR there returned the next-tile prefetch byte (dmc_dma_during_read4's
    // readback, ppu_read_buffer #9). With the background off its next-tile bytes are
    // never shown.
    wire        w_chr_b_cpu  = !w_in_nes_view || w_chr_wr || !i_ppu_mask[3];
    wire [17:0] w_chr_b_src  = i_rt_chr_we ? {1'b0, i_rt_chr_adr} : w_chr_cpu_adr;
    // The board's bytes go where it says (the mask is still the last game's while it loads)
    wire [16:0] w_plane_mask = i_rt_chr_we ? 17'h0FFFF : {1'b0, i_rt_chr_mask[16:4], i_rt_chr_mask[2:0]};
    wire [16:0] w_chr_b_full = (w_chr_b_cpu ? {w_chr_b_src[17:4], w_chr_b_src[2:0]}
                                            : {w_pat_adr0_nxt[17:4], w_pat_adr0_nxt[2:0]}) & w_plane_mask;
    wire        w_chr_b_plane = i_rt_chr_we ? i_rt_chr_adr[3] : w_chr_cpu_adr[3];
    wire [ 7:0] w_chr_b_wdat  = i_rt_chr_we ? i_rt_chr_dat : i_ppu_dat_out;
`else
    wire        w_chr_wr     = i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (w_ppu_adr <= 14'h1FFF);
    // Port B is the CPU's ($2007) outside the NES view, for a CHR write, and whenever
    // background rendering is off: the raster is locked to the 2C02 in the frame-buffer
    // build, so the view covers every visible scanline even with $2001 = 0, and a $2007
    // read of CHR there returned the next-tile prefetch byte (dmc_dma_during_read4's
    // readback, ppu_read_buffer #9). With the background off its next-tile bytes are
    // never shown.
    wire        w_chr_b_cpu  = !w_in_nes_view || w_chr_wr || !i_ppu_mask[3];
    wire [16:0] w_chr_b_full = w_chr_b_cpu ? {w_chr_cpu_adr[17:4], w_chr_cpu_adr[2:0]}
                                           : {w_pat_adr0_nxt[17:4], w_pat_adr0_nxt[2:0]};
    wire        w_chr_b_plane = w_chr_cpu_adr[3];
    wire [ 7:0] w_chr_b_wdat  = i_ppu_dat_out;
`endif
    // keep: one net per address bit. Vivado otherwise builds the address logic again for
    // each RAMB36 of a 64K-deep plane's cascaded pair, and place_design rejects a pair
    // whose ADDR15 pins are not the same net (DRC REQP-1962).
    (* keep = "true" *) wire [CHR_PLANE_AW-1:0] w_chr_a_adr = w_chr_a_full[CHR_PLANE_AW-1:0];
    (* keep = "true" *) wire [CHR_PLANE_AW-1:0] w_chr_b_adr = w_chr_b_full[CHR_PLANE_AW-1:0];

    always_ff @(posedge i_pix_clk) begin : CHR_PORT_A
        r_chr_a_lo <= r_chr_lo[w_chr_a_adr];
        r_chr_a_hi <= r_chr_hi[w_chr_a_adr];
    end : CHR_PORT_A

    always_ff @(posedge i_pix_clk) begin : CHR_PORT_B
        if (w_chr_wr && !w_chr_b_plane) r_chr_lo[w_chr_b_adr] <= w_chr_b_wdat;
        if (w_chr_wr &&  w_chr_b_plane) r_chr_hi[w_chr_b_adr] <= w_chr_b_wdat;
        r_chr_b_lo <= r_chr_lo[w_chr_b_adr];
        r_chr_b_hi <= r_chr_hi[w_chr_b_adr];
    end : CHR_PORT_B

    // The per-pixel signals that meet the pattern bytes, one clock late with them.
    always_ff @(posedge i_pix_clk) begin : CHR_PIXEL_DELAY
        r_d_use_nxt     <= w_use_nxt_tile;
        r_d_bit_sel     <= w_bit_sel;
        r_d_attr_bits   <= w_bg_attr_bits;
        r_d_x_ok        <= (w_nes_x >= 8'd8) || i_ppu_mask[1];
        r_d_view        <= w_visible && w_in_nes_view;
        r_d_spr_vis     <= w_sprite_visible;
        r_d_spr_behind  <= w_sprite_behind_bg;
        r_d_spr_rgb     <= w_sprite_rgb;
        r_d_spr0        <= w_sprite_is_spr0;
        r_d_x_not255    <= (w_nes_x != 8'd255);
        r_d_hsync       <= w_sync_h;
        r_d_vsync       <= w_sync_v;
        r_d_fetch_act   <= w_spr_fetch_act;
        r_d_fetch_valid <= ({1'b0, w_spr_fetch_slot} < r_sec_cnt);
        r_d_fetch_slot  <= w_spr_fetch_slot;
        r_d_cpu_plane   <= w_chr_cpu_adr[3];
    end : CHR_PIXEL_DELAY

    // Sprite patterns, from port A one clock after their fetch address.
    always_ff @(posedge i_pix_clk) begin : SPRITE_PATTERN_STORE
        if (r_d_fetch_act) begin
            r_sec_pat_lo[r_d_fetch_slot] <= r_d_fetch_valid ? r_chr_a_lo : 8'h00;
            r_sec_pat_hi[r_d_fetch_slot] <= r_d_fetch_valid ? r_chr_a_hi : 8'h00;
        end
    end : SPRITE_PATTERN_STORE
`endif


    //-----------------------------------------------------------------------------------
    // Memory Initialization
    //-----------------------------------------------------------------------------------
    // Arrays are initialized here rather than in the reset path so they infer block RAM
    // instead of ~98k reset-driven flip-flops. A runtime reset no longer clears them,
    // which matches real PPU/cart memory behavior.
    initial begin
        // Power-up palette: the values blargg read from his NES (power_up_palette.nes
        // checks them; the contents differ between consoles, and emulators use these).
        for (int idx = 0; idx < 32; idx = idx + 1)
            r_pal[idx] = PAL_POWER_UP[idx];
        for (int idx = 0; idx < 1024; idx = idx + 1)
            r_exram[idx] = 8'h00;
        for (int idx = 0; idx < (FOUR_SCREEN ? 4096 : 2048); idx = idx + 1)
            r_nametable[idx] = 8'h00;
`ifdef NES_SYNC_CHR
        if (`NES_CHR_ROM_HAS_DATA) begin
            $readmemh(`NES_CHR_LO_HEX_FILE, r_chr_lo, 0, (CHR_INIT_BYTES / 2) - 1);
            $readmemh(`NES_CHR_HI_HEX_FILE, r_chr_hi, 0, (CHR_INIT_BYTES / 2) - 1);
        end
`elsif XILINX_ISE
        // XST 14.7 keeps none of this array's contents when they come from the
        // assignments below (the cartridge CHR ROM rendered as all zeros), so ISE
        // builds load the same bytes with $readmemh, whose address range XST also
        // needs, from NES_CHR_ROM_HEX_FILE (the board build writes it from
        // NES_CHR_ROM_INIT_FILE). Without cartridge CHR data the array stays zero.
        if (`NES_CHR_ROM_HAS_DATA)
            $readmemh(`NES_CHR_ROM_HEX_FILE, r_chr, 0, (CHR_STORAGE_BANKS * 8192) - 1);
`else
        for (int bank = 0; bank < CHR_STORAGE_BANKS; bank = bank + 1) begin
            for (int idx = 0; idx < 4096; idx = idx + 1)
                r_chr[(bank * 8192) + idx] = 8'h00;
            for (int idx = 4096; idx < 8192; idx = idx + 1)
                r_chr[(bank * 8192) + idx] = 8'h00;
        end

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
`endif
        for (int idx = 0; idx < 256; idx = idx + 1)
            r_oam[idx] = 8'hFF;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // Writes to CHR RAM, palette RAM, nametable RAM, ExRAM and OAM, outside reset. These
    // arrays also take their power-up contents from the initial block above, so they are
    // written from a plain always block: always_ff may not share a variable with another
    // process (IEEE 1800-2017 9.2.2.4; Questa vlog-7061, VER-061).
    always @(posedge i_pix_clk) begin : MEMORY_WRITES
        if (i_rst_n) begin
`ifndef NES_SYNC_CHR
            if (i_ppu_dat_wr && !`NES_CHR_ROM_HAS_DATA && (w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1FFF)) begin // Pattern table range (0x0000 - 0x1FFF)
                r_chr[w_chr_cpu_adr] <= i_ppu_dat_out;                            // Write the data to the CHR ROM/RAM based on the PPU address.
            end
`endif

            if (i_ppu_dat_wr && (w_ppu_adr >= 14'h3F00) && (w_ppu_adr <= 14'h3FFF)) begin   // Palette range (0x3F00 - 0x3FFF)
                r_pal[f_pal_adr(w_ppu_adr[4:0])] <= i_ppu_dat_out;                          // Write the data to the palette RAM based on the PPU address, using the palette address function to handle mirroring.
            end     

            if (i_ppu_dat_wr && (w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h3EFF)) begin   // Nametable range (0x2000 - 0x3EFF; 0x3000 up mirrors 0x2000)
                if (f_mmc5_nt_sel(w_ppu_nt_adr[11:10]) == 2'd0)                             // CIRAM (MMC5: not ExRAM or fill)
                    r_nametable[f_nt_idx(w_ppu_nt_adr)] <= i_ppu_dat_out;                   // Write the data to the nametable RAM based on the PPU address.
            end

            if (MMC5 && i_exram_wr)                                                         // MMC5 ExRAM, CPU $5C00-$5FFF
                r_exram[i_exram_adr] <= i_exram_wdat;
            else if (MMC5 && i_ppu_dat_wr && (w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h3EFF) &&
                     (f_mmc5_nt_sel(w_ppu_nt_adr[11:10]) == 2'd2) && !w_mmc5_exram_mode[1])
                r_exram[w_ppu_adr[9:0]] <= i_ppu_dat_out;                                   // PPUDATA into an ExRAM nametable

            if (i_oam_wr) begin                                                             // OAM write operation
                r_oam[i_oam_adr] <= i_oam_dat;                                              // Write the data to the OAM based on the OAM address.
            end
        end
    end : MEMORY_WRITES

    // Handles the main PPU state updates on each pixel clock: horizontal and vertical
    // counters and the scanline and frame registers; reset clears only the timing
    // counters.
    always_ff @(posedge i_pix_clk) begin
        if (!i_rst_n) begin
            r_h          <= 10'd0;
            r_v          <= 10'd0;
            r_v_frame    <= 15'd0;
            r_v_scanline <= 15'd0;
            r_fine_x     <= 3'd0;
            r_sprite0_hit_status <= 1'b0;
`ifdef NES_FRAME_BUFFER
            r_hit_pending        <= 1'b0;
            r_hit_x              <= 8'd0;
            r_hit_y              <= 8'd0;
`endif
        end else begin
`ifdef NES_FRAME_BUFFER
            // Sprite 0 hit on the 2C02's dot: the line-locked raster draws pixel x before
            // the 2C02 reaches dot x + 1, so the first hit of the frame is held until then.
            // It clears at the pre-render line's dot 1.
            if ((i_ppu_scanline == 9'd261) && (i_ppu_dot == 9'd1)) begin
                r_sprite0_hit_status <= 1'b0;
                r_hit_pending        <= 1'b0;
            end else begin
                if (w_sprite0_hit_event && !r_v[0] && !r_hit_pending && !r_sprite0_hit_status) begin
                    r_hit_pending <= 1'b1;
                    r_hit_x       <= w_hit_x;
                    r_hit_y       <= w_hit_y;
                end
                if (r_hit_pending && (i_ppu_scanline == {1'b0, r_hit_y}) &&
                    (i_ppu_dot > {1'b0, r_hit_x})) begin
                    r_sprite0_hit_status <= 1'b1;
                    r_hit_pending        <= 1'b0;
                end
            end
`else
            if ((r_v == 10'(V_TOTAL - 3)) && (r_h == 10'd0))
                r_sprite0_hit_status <= 1'b0;
            else if (w_sprite0_hit_event)
                r_sprite0_hit_status <= 1'b1;
`endif

            // Horizontal and vertical counters update logic.                               //----------------------
`ifdef NES_FRAME_BUFFER
            if (w_hold) begin
                // Wait for the 2C02 (see LINE_LOCK).
            end else
`endif
            if (r_h == (H_TOTAL - 1)) begin                                                 // If the horizontal counter reaches the end of the line,
                r_h <= 10'd0;                                                               // reset the horizontal counter to 0
                if (r_v == (V_TOTAL - 1)) begin                                             // If the vertical counter reaches the end of the frame,
                    r_v <= 10'd0;                                                           // reset the vertical counter to 0.
                end
                else                                                                        // Otherwise, 
                    r_v <= r_v + 10'd1;                                                     // increment the vertical counter.
            end else begin                                                                  // Otherwise, if the horizontal counter has not reached the end of the line,
                r_h <= r_h + 10'd1;                                                         // increment the horizontal counter.
            end

`ifdef NES_FRAME_BUFFER
            // Each scanline starts from the 2C02's own v (r_v_lock), so whatever moved it shows:
            // $2005 and $2006 writes between scanlines, $2007 accesses while rendering, and
            // rendering switched off and on. Changes within a scanline show from the next one.
            if ((r_v < 10'(NES_WIN_H)) && !r_v[0] && (r_h == 10'(NES_X_OFF - 1))) begin
                r_v_scanline <= r_v_lock;
                r_fine_x     <= i_ppu_scroll_x[2:0];
            end
`else
            // The VGA-scan raster is not in step with the 2C02, so it keeps its own copy of v.
            // Update the vertical frame register 
            if (r_v == 10'(V_TOTAL - 3) && r_h == 10'd0) // Are we at the end of the last scanline of the frame? (scanline 261 in 0-based counting; line 522 of 525)
                r_v_frame <= w_t_reg; // Update the vertical frame register with the temporary register value (w_t_reg) at the end of the last scanline of the frame.

            // Update the vertical scanline register and fine X scroll at the start of each visible scanline.
            if (r_v < NES_WIN_H && 
                r_v[0] == 1'b0) begin // Only update on even scanlines (NES has 240 visible scanlines, but we only update on even ones for rendering)
                if (r_h == NES_X_OFF - 1) begin // Just before the visible area (NES_X_OFF), for its first pixel
                    r_v_scanline <= {r_v_frame[14:11], w_t_reg[10], r_v_frame[9:5], w_t_reg[4:0]}; // update the vertical scanline register and
                    r_fine_x <= i_ppu_scroll_x[2:0]; //  fine X scroll.
                end

                if (r_h == NES_X_END) begin // At the end of the visible area (NES_X_END)
                    if (r_v_frame[14:12] < 3'd7) begin // If the fine Y scroll is less than 7, increment it.
                        r_v_frame[14:12] <= r_v_frame[14:12] + 3'd1; // Increment the fine Y scroll (r_v_frame[14:12]) by 1.
                    end else begin // If the fine Y scroll is 7, reset it to 0 and increment the coarse Y scroll (r_v_frame[9:5]).
                        r_v_frame[14:12] <= 3'd0; // Reset the fine Y scroll to 0.
                        if (r_v_frame[9:5] == 5'd29) begin // If the coarse Y scroll is 29, reset it to 0 and toggle the vertical nametable select bit (r_v_frame[11]).
                            r_v_frame[9:5] <= 5'd0; // Reset the coarse Y scroll to 0.
                            r_v_frame[11]  <= ~r_v_frame[11]; // Toggle the vertical nametable select bit (r_v_frame[11]) to switch between nametables.
                        end else if (r_v_frame[9:5] == 5'd31) begin // If the coarse Y scroll is 31, reset it to 0 (this is a special case for the NES PPU).
                            r_v_frame[9:5] <= 5'd0; // Reset the coarse Y scroll to 0.
                        end else begin // Otherwise, increment the coarse Y scroll (r_v_frame[9:5]) by 1.
                            r_v_frame[9:5] <= r_v_frame[9:5] + 5'd1; // Increment the coarse Y scroll (r_v_frame[9:5]) by 1. 
                        end
                    end
                end
            end
`endif

        end
    end

endmodule : nes_vga_bg_test
`default_nettype wire
