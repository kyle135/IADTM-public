//---------------------------------------------------------------------------------------
// File Name: nes_vga_bg_test.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   NES FPGA
// Description: Resource-light VGA bridge for NES background rendering test.
// Keeps timing and CPU-visible PPU register interfaces stable, while using
// a compact test-pattern renderer to avoid fitter overflow.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_chr_rom_dat.svh"
module nes_vga_bg_test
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
    input  wire [7:0]  i_oam_adr,           // OAM address register (0x2003)
    input  wire [7:0]  i_oam_dat,           // OAM data bus (0x2004)
    input  wire [7:0]  i_ppu_scroll_x,      // PPU scroll X register (0x2005)
    input  wire [7:0]  i_ppu_scroll_y,      // PPU scroll Y register (0x2005)
    input  wire [7:0]  i_ppu_adr_hi,        // PPU address high byte (0x2006)
    input  wire [7:0]  i_ppu_adr_lo,        // PPU address low byte (0x2006)
    input  wire        i_ppu_dat_wr,        // PPU data bus write strobe (0x2007)
    input  wire        i_ppu_dat_rd,        // PPU data bus read strobe (0x2007)
    input  wire        i_oam_wr,            // OAM write strobe (0x2004)
    output logic [7:0] o_ppu_dat_in,        // PPU data bus input (0x2007)
    output logic [7:0] o_ppu_dat_underlay,  // PPU data bus input for underlay (0x2007)
    //--------------------------------------//-------------------------------------------
    // VGA output signals                   // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire        o_hsync,             // VGA horizontal sync
    output wire        o_vsync,             // VGA vertical sync
    output wire [7:0]  o_r,                 // VGA red channel
    output wire [7:0]  o_g,                 // VGA green channel
    output wire [7:0]  o_b,                 // VGA blue channel
    output wire        o_ppu_vblank,        // PPU vblank status (active high)
    output logic       o_sprite0_hit,       // PPU sprite 0 hit status (active high)
    output logic       o_sprite_overflow    // PPU sprite overflow status (active high)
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
    localparam integer H_FRONT   = 16;                  // 16 pixel front porch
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
    localparam integer V_BACK    = 33;                  // 33 line back porch
    localparam integer V_TOTAL   = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;
    // NES display parameters                           //-------------------------------
    localparam integer NES_W      = 256;                // NES horizontal pixel width 
    localparam integer NES_H      = 240;                // NES vertical pixel height
    localparam integer NES_SCALE  = 2;                  // NES scaling factor
    localparam integer NES_WIN_W  = NES_W * NES_SCALE;  // NES window width
    localparam integer NES_WIN_H  = NES_H * NES_SCALE;  // NES window height
    localparam integer NES_X_OFF  = (H_VISIBLE - NES_WIN_W) / 2;
    localparam integer NES_X_END  = NES_X_OFF + NES_WIN_W;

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
    reg  [ 7:0] r_nametable [0:4095];               // Nametable RAM (4KB)
    reg  [ 7:0] r_chr [0:8191];                     // Character ROM (8KB)
    reg  [ 7:0] r_oam [0:255];                      // OAM RAM (256 bytes)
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
    wire  [ 1:0] w_v_nt_page_nxt;                   // Next nametable page select (0..3)
    wire  [11:0] w_v_nt_idx_nxt;                    // Next nametable index (0..1023)
    wire  [ 7:0] w_nt_tile_nxt;                     // Next nametable tile value (0..255)
    wire  [13:0] w_pat_adr0_nxt;                    // Next pattern table address for low byte (0..16383)
    wire  [13:0] w_pat_adr1_nxt;                    // Next pattern table address for high byte (0..16383)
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
    wire  [11:0] w_nt_idx;                          // Nametable index (0..1023)
    wire  [11:0] w_ppu_nt_adr;                      // PPU nametable address (0x2000..0x2FFF)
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
    wire  [11:0] w_bg_nt_idx;                       // Nametable index for background rendering (0..1023)
    wire  [11:0] w_bg_attr_idx;                     // Attribute table index for background rendering (0..63)
    wire  [ 1:0] w_bg_nt_page;                      // Nametable page select for background rendering (0..3)
    wire  [ 7:0] w_bg_attr_byte;                    // Attribute table byte for background rendering (0..255)
    logic [1:0]  w_bg_attr_bits;                    // Attribute bits for background rendering (0..3)
    wire  [13:0] w_bg_pattern_base;                 // Pattern table base address for background rendering (0..16383)
    wire  [13:0] w_bg_pattern_adr0;                 // Pattern table address for low byte (0..16383)
    wire  [13:0] w_bg_pattern_adr1;                 // Pattern table address for high byte (0..16383)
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
    logic        w_sprite_visible;                  // Sprite visible flag for rendering (active high)
    logic        w_sprite_behind_bg;                // Sprite behind background flag for rendering (active high)
    logic [23:0] w_sprite_rgb;                      // Sprite RGB output for rendering (0x000000..0xFFFFFF)
    logic [ 1:0] w_sprite_pixel_bits;               // Sprite pixel bits for rendering (0..3)
    logic [ 5:0] w_sprite_idx;                      // Sprite index for rendering (0..63)
    int          sprite_count;                      // Sprite count for rendering (0..64)

    //-----------------------------------------------------------------------------------
    // Tasks and Functions
    //-----------------------------------------------------------------------------------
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
    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;  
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
    assign w_ppu_nt_adr = w_ppu_adr[11:0];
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
    assign w_v_cx_sum   = {1'b0, r_v_scanline[4:0]} + {1'b0, w_nes_x[7:3]};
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
    assign w_bg_nt_page = `NES_CART_FOUR_SCREEN ? w_v_nt_raw : // If four-screen mirroring is enabled, use the raw nametable select directly.
                                (`NES_CART_MIRROR_VERTICAL ? {1'b0, w_v_nt_raw[0]} :  // If vertical mirroring is enabled, use the lower bit of the raw nametable select for the page.
                                    {w_v_nt_raw[1], 1'b0}); // If horizontal mirroring is enabled, use the upper bit of the raw nametable select for the page and set the lower bit to 0.
    assign w_bg_nt_idx   = {w_bg_nt_page,  // Nametable page (2 bits)
                            w_v_coarse_y,  // Coarse Y scroll (5 bits)
                            w_v_coarse_x}; // Coarse X scroll (5 bits)
    assign w_bg_attr_idx = {w_bg_nt_page, 4'b1111, w_v_coarse_y[4:2], w_v_coarse_x[4:2]};
    assign w_bg_attr_byte  = r_nametable[w_bg_attr_idx];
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
    assign w_v_nt_page_nxt  = `NES_CART_FOUR_SCREEN ? w_v_nt_raw_nxt : (`NES_CART_MIRROR_VERTICAL ? {1'b0, w_v_nt_raw_nxt[0]} : {w_v_nt_raw_nxt[1], 1'b0});
    assign w_v_nt_idx_nxt   = {w_v_nt_page_nxt, w_v_coarse_y, w_v_coarse_x_nxt};
    assign w_nt_tile_nxt    = r_nametable[w_v_nt_idx_nxt];
    // Pattern table address calculations for the next tile. 
    assign w_pat_adr0_nxt  = w_bg_pattern_base + {w_nt_tile_nxt, 4'b0000} + {11'b0, w_v_fine_y};
    assign w_pat_adr1_nxt  = w_pat_adr0_nxt + 14'd8;
    assign w_pat_lo_nxt     = r_chr[w_pat_adr0_nxt[12:0]];
    assign w_pat_hi_nxt     = r_chr[w_pat_adr1_nxt[12:0]];
    // Fine X pixel selection and pattern byte selection for background rendering.
    assign w_fine_x_sel    = {1'b0, w_nes_x[2:0]} + {1'b0, r_fine_x};
    assign w_use_nxt_tile = w_fine_x_sel[3];
    assign w_bit_sel       = w_fine_x_sel[2:0];
    assign w_sel_lo        = w_use_nxt_tile ? w_pat_lo_nxt : w_bg_pattern_low;
    assign w_sel_hi        = w_use_nxt_tile ? w_pat_hi_nxt : w_bg_pattern_high;
    // Background pattern table base address selection based on PPU control register.
    assign w_bg_pattern_base = i_ppu_ctrl[4] ? 14'h1000 : 14'h0000;
    assign w_bg_pattern_adr0 = w_bg_pattern_base + {w_nt_tile, 4'b0000} + {11'b0, w_bg_fine_y};
    assign w_bg_pattern_adr1 = w_bg_pattern_adr0 + 14'd8;
    assign w_bg_pattern_low   = r_chr[w_bg_pattern_adr0[12:0]];
    assign w_bg_pattern_high  = r_chr[w_bg_pattern_adr1[12:0]];
    // Background pixel bits and palette index calculations.
    assign w_bg_pixel_bits = {w_sel_hi[7 - w_bit_sel], w_sel_lo[7 - w_bit_sel]};
    assign w_bg_opaque = (w_bg_pixel_bits != 2'b00);
    assign w_bg_palette_idx = (w_bg_pixel_bits == 2'b00) ? 4'h0 : {w_bg_attr_bits, w_bg_pixel_bits};
    assign w_bg_palette_adr  = f_pal_adr({1'b0, w_bg_palette_idx});
    assign w_bg_palette_byte  = r_pal[w_bg_palette_adr];
    assign w_bg_rgb24 = f_nes_rgb(w_bg_palette_byte[5:0]);
    assign w_bg_r8 = w_bg_rgb24[23:16];
    assign w_bg_g8 = w_bg_rgb24[15:8];
    assign w_bg_b8 = w_bg_rgb24[7:0];
    // Output assignments for rendering.
    assign w_nt_idx = w_bg_nt_idx;
    assign w_nt_tile = r_nametable[w_bg_nt_idx];
    assign w_pal_adr = w_bg_palette_adr;
    assign w_pal_dat = w_bg_palette_byte;
    assign w_rgb24 = w_bg_rgb24;
    assign w_r8 = w_bg_r8;
    assign w_g8 = w_bg_g8;
    assign w_b8 = w_bg_b8;
    assign w_nes_x9 = {1'b0, w_nes_x};
    assign w_nes_y9 = {1'b0, w_nes_y};
    // VGA output assignments for rendering.
    assign o_hsync = w_sync_h;
    assign o_vsync = w_sync_v;
    assign o_r     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[23:16] : w_bg_r8) : 8'h00;
    assign o_g     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[15:8]  : w_bg_g8) : 8'h00;
    assign o_b     = (w_visible && w_in_nes_view && (i_ppu_mask[3] | i_ppu_mask[4])) ? ((w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque)) ? w_sprite_rgb[7:0]   : w_bg_b8) : 8'h00;
    assign o_ppu_vblank = w_vblank;

    // NES attribute bytes encode a 2-bit palette selector for each 2x2 tile quadrant.
    always_comb begi n
        unique case ({w_v_coarse_y[1], w_v_coarse_x[1]})   // Select the correct 2-bit palette from the attribute byte based on the coarse X and Y tile coordinates.
            2'b00: w_bg_attr_bits = w_bg_attr_byte[1:0];   // Top-left quadrant (tiles 0,0 to 1,1)
            2'b01: w_bg_attr_bits = w_bg_attr_byte[3:2];   // Top-right quadrant (tiles 2,0 to 3,1)
            2'b10: w_bg_attr_bits = w_bg_attr_byte[5:4];   // Bottom-left quadrant (tiles 0,2 to 1,3)
            default: w_bg_attr_bits = w_bg_attr_byte[7:6]; // Bottom-right quadrant (tiles 2,2 to 3,3)
        endcase
    end

    // Sprite evaluation logic. This block evaluates all 64 sprites in OAM to determine 
    // which sprites are visible on the current scanline, their attributes, and their 
    // pixel data. It also handles sprite overflow and sprite zero hit detection.
    always_comb begin
        sprite_count        = 0;
        w_sprite_visible    = 1'b0;
        w_sprite_behind_bg  = 1'b0;
        w_sprite_rgb        = 24'h000000;
        w_sprite_pixel_bits = 2'b00;
        w_sprite_idx      = 6'd0;
        o_sprite0_hit       = 1'b0;
        o_sprite_overflow   = 1'b0;

        // Iterate through all 64 sprites in OAM to evaluate their visibility and attributes.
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
            logic [13:0] sprite_pattern_adr;
            logic [7:0] sprite_pattern_low;
            logic [7:0] sprite_pattern_high;
            logic [1:0] sprite_pixel;
            logic [4:0] sprite_palette_adr;
            logic       sprite_on_scanline;
            logic       sprite_pixel_visible;

            sprite_y    = r_oam[(sprite_idx * 4) + 0];                  // Y position of the sprite (top-left corner)
            sprite_tile = r_oam[(sprite_idx * 4) + 1];                  // Tile index of the sprite in the pattern table
            sprite_attr = r_oam[(sprite_idx * 4) + 2];                  // Attribute byte of the sprite (palette, flipping, priority)
            sprite_x    = r_oam[(sprite_idx * 4) + 3];                  // X position of the sprite (top-left corner)
            sprite_top = {1'b0, sprite_y} + 9'd1;                       // The top Y coordinate of the sprite (adjusted for NES coordinate system)
            sprite_bottom = sprite_top + (i_ppu_ctrl[5] ? 9'd16 : 9'd8);// The bottom Y coordinate of the sprite (8 or 16 pixels tall depending on PPU control)
            sprite_x_end = {1'b0, sprite_x} + 9'd8;                     // The right X coordinate of the sprite (8 pixels wide)
            sprite_on_scanline = (w_nes_y9 >= sprite_top) && (w_nes_y9 < sprite_bottom);    // Is the sprite on the current scanline?
            
            sprite_row = w_nes_y9 - sprite_top; // When the sprite is on the scanline, calculate the row and column of the sprite pixel to render.
            if (sprite_attr[7])
                sprite_row = (i_ppu_ctrl[5] ? 4'd15 : 4'd7) - sprite_row; // If the sprite is vertically flipped, invert the row index.
            
            sprite_col = w_nes_x9 - {1'b0, sprite_x};                           // Calculate the column of the sprite pixel to render, taking into account horizontal flipping.
            if (!sprite_attr[6])                                                // If the sprite is horizontally flipped,
                sprite_col = 3'd7 - sprite_col;                                 //   invert the column index.

            if (i_ppu_ctrl[5]) begin                                            // 8x16 sprite mode
                sprite_pattern_adr = {1'b0, sprite_tile[0], sprite_tile[7:1], sprite_row[3], 4'b0000} // Base address of the sprite pattern in 8x16 mode
                                      + {11'b0, sprite_row[2:0]};               // Add the row offset within the sprite pattern.
            end else begin                                                      // 8x8 sprite mode
                sprite_pattern_adr = {1'b0, i_ppu_ctrl[3], sprite_tile, 4'b0000}// Base address of the sprite pattern in 8x8 mode, using the pattern table selected by PPU control
                                      + {11'b0, sprite_row[2:0]};               // Add the row offset within the sprite pattern.
            end
            sprite_pattern_low  = r_chr[sprite_pattern_adr[12:0]];              // Fetch the low byte of the sprite pattern from CHR ROM/RAM.
            sprite_pattern_high = r_chr[(sprite_pattern_adr + 14'd8) & 14'h1FFF]; // Fetch the high byte of the sprite pattern from CHR ROM/RAM.
            sprite_pixel = {sprite_pattern_high[sprite_col], sprite_pattern_low[sprite_col]}; // Combine the bits from the low and high pattern bytes to get the 2-bit pixel value for the sprite.
            sprite_palette_adr = 5'h10 + {sprite_attr[1:0], sprite_pixel}; // Calculate the palette address for the sprite pixel, using the sprite's attribute bits and the pixel value.
            sprite_pixel_visible = sprite_on_scanline &&                                            // Is the sprite on the current scanline?
                                   (w_nes_x9 >= {1'b0, sprite_x}) && (w_nes_x9 < sprite_x_end) &&   // Is the sprite within the horizontal bounds of the current pixel?
                                   (sprite_pixel != 2'b00) && i_ppu_mask[4] &&                      // Is the sprite pixel non-transparent and sprite rendering is enabled in the PPU mask?
                                   ((w_nes_x >= 8'd8) || i_ppu_mask[2]);                            // Is the sprite pixel within the visible area (taking into account the left 8-pixel clipping if enabled)?

            if (sprite_on_scanline) begin                                                           // If the sprite is on the current scanline, 
                sprite_count = sprite_count + 1;                                                    // increment the sprite count

                if ((sprite_count <= 8) && sprite_pixel_visible && !w_sprite_visible) begin         // check if it is within the first 8 sprites to be rendered.
                    w_sprite_visible   = 1'b1;                                                      // Set the sprite visible flag to true.
                    w_sprite_behind_bg = sprite_attr[5];                                            // Set the sprite behind background flag based on the sprite's attribute.
                    w_sprite_pixel_bits = sprite_pixel;                                             // Set the sprite pixel bits to the calculated pixel value.
                    w_sprite_idx      = sprite_idx[5:0];                                          // Set the sprite index to the current sprite index.
                    w_sprite_rgb        = f_nes_rgb(r_pal[f_pal_adr(sprite_palette_adr)][5:0]);     // Set the sprite RGB value based on the palette data for the sprite pixel.
                end
            end
        end

        // Sprite overflow detection logic.                     //-----------------------
        if (sprite_count > 8)                                   // If more than 8 sprites are found on the scanline, 
            o_sprite_overflow = 1'b1;                           //    set the sprite overflow flag to true.                       
        // Sprite zero hit detection logic (first sprite in OAM)//-----------------------
        o_sprite0_hit = w_sprite_visible &&                     // Check if any sprite is visible on the current pixel.
                        w_sprite_idx == 6'd0 &&                 // Check if the visible sprite is sprite zero (index 0).
                        w_bg_opaque &&                          // Check if the background pixel is opaque (non-transparent).
                        i_ppu_mask[3] &&                        // Check if background rendering is enabled in the PPU mask.
                        ((w_nes_x >= 8'd8) || i_ppu_mask[1]) && // Check if the current pixel is within the visible area (taking into account the left 8-pixel clipping if enabled).
                        (w_nes_x != 8'd255);                    // Check if the current pixel is not at the right edge of the screen (x=255), as sprite zero hit does not occur at the right edge.
    end


    always_comb begin
        // Maintain minimal PPUDATA read contract for palette + nametable data.
        if ((w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1FFF)) begin           // Pattern table range (0x0000 - 0x1FFF)
            o_ppu_dat_in = r_chr[w_ppu_adr[12:0]];                              // Read the pattern table data from CHR ROM/RAM based on the PPU address.
            o_ppu_dat_underlay = r_chr[w_ppu_adr[12:0]];                        // Provide the same data for underlay rendering.
        end else if ((w_ppu_adr >= 14'h3F00) && (w_ppu_adr <= 14'h3FFF)) begin  // Palette range (0x3F00 - 0x3FFF)
            o_ppu_dat_in = r_pal[f_pal_adr(w_ppu_adr[4:0])];                    // Read the palette data from the palette RAM based on the PPU address, using the palette address function to handle mirroring.
            o_ppu_dat_underlay = r_pal[f_pal_adr(w_ppu_adr[4:0])];              // Provide the same data for underlay rendering.
        end else if ((w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h2FFF)) begin  // Nametable range (0x2000 - 0x2FFF)
            o_ppu_dat_in = r_nametable[w_ppu_nt_adr];                           // Read the nametable data from the nametable RAM based on the PPU address.
            o_ppu_dat_underlay = r_nametable[w_ppu_nt_adr];                     // Provide the same data for underlay rendering.
        end else begin                                                          // For addresses outside the defined ranges, return 0x00 for both data outputs.
            o_ppu_dat_in = 8'h00;                                               // Return 0x00 for PPUDATA read.
            o_ppu_dat_underlay = 8'h00;                                         // Return 0x00 for underlay rendering.
        end                                                                     //
    end


    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // The sequential logic block handles the main PPU state updates on each pixel clock 
    // cycle. It manages the horizontal and vertical counters, scanline and frame 
    // registers, palette and nametable memory, and sprite evaluation. The logic also 
    // handles writes to CHR ROM/RAM, palette RAM, and nametable RAM based on the PPU 
    // address bus and control signals. Additionally, it initializes the CHR ROM/RAM 
    // with a default pattern set if no external CHR data is provided. The reset 
    // condition clears all relevant registers and memory to their initial states.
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

            if (`NES_CHR_ROM_HAS_dat) begin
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
            if (i_ppu_dat_wr && (w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1FFF)) begin // Pattern table range (0x0000 - 0x1FFF)
                r_chr[w_ppu_adr[12:0]] <= i_ppu_dat_out;                            // Write the data to the CHR ROM/RAM based on the PPU address.
            end

            if (i_ppu_dat_wr && (w_ppu_adr >= 14'h3F00) && (w_ppu_adr <= 14'h3FFF)) begin   // Palette range (0x3F00 - 0x3FFF)
                r_pal[f_pal_adr(w_ppu_adr[4:0])] <= i_ppu_dat_out;                          // Write the data to the palette RAM based on the PPU address, using the palette address function to handle mirroring.
            end     

            if (i_ppu_dat_wr && (w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h2FFF)) begin   // Nametable range (0x2000 - 0x2FFF)
                r_nametable[w_ppu_nt_adr] <= i_ppu_dat_out;                                 // Write the data to the nametable RAM based on the PPU address.
            end

            if (i_oam_wr) begin                                                             // OAM write operation
                r_oam[i_oam_adr] <= i_oam_dat;                                              // Write the data to the OAM based on the OAM address.
            end

            // Horizontal and vertical counters update logic.                               //----------------------
            if (r_h == (H_TOTAL - 1)) begin                                                 // If the horizontal counter reaches the end of the line,
                r_h <= 10'd0;                                                               // reset the horizontal counter to 0
                if (r_v == (V_TOTAL - 1))                                                   // If the vertical counter reaches the end of the frame,
                    r_v <= 10'd0;                                                           // reset the vertical counter to 0.
                else                                                                        // Otherwise, 
                    r_v <= r_v + 10'd1;                                                     // increment the vertical counter.
            end else begin                                                                  // Otherwise, if the horizontal counter has not reached the end of the line,
                r_h <= r_h + 10'd1;                                                         // increment the horizontal counter.
            end

            // Update the vertical frame register 
            if (r_v == 10'd522 && r_h == 10'd0) // Are we at the end of the last scanline of the frame? (scanline 261 in 0-based counting)
                r_v_frame <= w_t_reg; // Update the vertical frame register with the temporary register value (w_t_reg) at the end of the last scanline of the frame.

            // Update the vertical scanline register and fine X scroll at the start of each visible scanline.
            if (r_v < NES_WIN_H && 
                r_v[0] == 1'b0) begin // Only update on even scanlines (NES has 240 visible scanlines, but we only update on even ones for rendering)
                if (r_h == NES_X_OFF) begin // At the start of the visible area (NES_X_OFF)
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
        end
    end

endmodule : nes_vga_bg_test
`default_nettype wire
