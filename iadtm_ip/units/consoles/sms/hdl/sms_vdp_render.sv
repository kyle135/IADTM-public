//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_vdp_render.sv
//  Module:      sms_vdp_render
//  Description:
//      THE VIDEO DISPLAY PROCESSOR (VDP) - SMS VDP tile + sprite renderer (P4).
//      ---------------------------------
//
// The Mk3 uses an advanced video controller chip called the VDP (Video Display 
// Processor).  The VDP is a Sega designed custom  chip whose architecture resembles an 
// enhanced TMS9918A.
//
// The screen resolution of the VDP is 256 pixels horizontal, and 192 pixels vertical.  
// A pixel can be shown as one of sixteen colors, selected from a palette of 64 different
// colors. SMS 256x192 at 2x scale (512x384), centered at (64,48) within the 640x480 VGA
// active area.
// 
//       ┌───────────────┐
//       │               │ address
//       │               │ 12x32 = 384
//       ├───────────────┤◄───────────┐
//       │    32 bytes   │────────────┼──────────────────────────────────────┐
//       ├───────────────┤            │                                      │
//       │               │            │                                      │
//       │    Pattern    │            │                                      │
//       │    Memory     │            │                                      │
//       │               │            │                                   │
//       │               │            │                                   │
//       │               │            │                                   │
//       │               │            │                                   │
//       ├───────────────┤            │                                   │
// $3F00 │ V POS #0      │ ───────┐   │                            │
//       ├───────────────┤        │   │                                   │
// $3f01 │ V POS #1      │        │   │                  ┌──────────────────┼────────────────────┐
//       ├───────────────┤        │   │          ▲ │                  │                    │
// $3f02 │ V POS #1      │        │   │          │ │
//       ├───────────────┤        └───┼─────────►│
// $3f01 │ V POS #3 $08  │            │          │
//       │               │
//       │               │
//       │               │
//       ├───────────────┤
//       │               │
//       ├───────────────┤


// ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼►▼▲◄


//
///
//  Date:        2026-07-14
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_vdp_render
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter string CRAM_INIT_FILE = ""        // Optional simulation-only CRAM init file
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                  // Pixel clock (board 50 MHz)
    input  wire        i_rst_n,                 // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU VRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_vram_wr,              // VRAM write enable
    input  wire [13:0] i_vram_addr,            // VRAM write address
    input  wire [7:0]  i_vram_wdata,           // VRAM write data
    //------------------------------------------//---------------------------------------
    // CPU CRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_cram_wr,              // CRAM write enable
    input  wire [4:0]  i_cram_addr,            // CRAM write address
    input  wire [7:0]  i_cram_wdata,           // CRAM write data
    //------------------------------------------//---------------------------------------
    // CPU VRAM read port (combinational)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [13:0] i_vram_cpu_rd_addr,     // VRAM CPU read address
    output wire [7:0]  o_vram_cpu_rdata,       // VRAM CPU read data
    //------------------------------------------//---------------------------------------
    // VDP register inputs                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [7:0]  i_reg0,                 // Reg 0  (mode ctrl 1: VSI/HSI/LCB/SS/IE1)
    input  wire [7:0]  i_reg1,                 // Reg 1  (mode ctrl 2: bit1=8x16 spr)
    input  wire [7:0]  i_reg2,                 // Reg 2  (name table base)
    input  wire [7:0]  i_reg5,                 // Reg 5  (sprite attr table base)
    input  wire [7:0]  i_reg6,                 // Reg 6  (sprite pattern page sel)
    input  wire [7:0]  i_reg7,                 // Reg 7  (border/backdrop color)
    input  wire [7:0]  i_reg8,                 // Reg 8  (horizontal fine scroll)
    input  wire [7:0]  i_reg9,                 // Reg 9  (vertical scroll)
    input  wire [7:0]  i_reg10,                // Reg 10 (line counter initial value)
    input  wire        i_status_clr,           // Clear sticky sprite status bits on VDP status read
    //------------------------------------------//---------------------------------------
    // VGA timing inputs                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [10:0] i_h_count,              // Horizontal pixel counter
    input  wire [10:0] i_v_count,              // Vertical line counter
    input  wire        i_active_video,         // High during active display area
    //------------------------------------------//---------------------------------------
    // Pixel output (8-bit per channel)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [7:0]  o_r,                    // VGA red output (8-bit)
    output wire [7:0]  o_g,                    // VGA green output (8-bit)
    output wire [7:0]  o_b,                    // VGA blue output (8-bit)
    //------------------------------------------//---------------------------------------
    // Line counter interrupt                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_line_int_n,           // Line counter interrupt (active-low)
    output wire        o_sprite_ovr,           // Sticky sprite overflow status
    output wire        o_sprite_col            // Sticky sprite collision status
);

    //------------------------------------------------------------------------------------
    //  Local parameters
    //------------------------------------------------------------------------------------
    localparam int SMS_XOFF = 64;             // SMS image X offset inside VGA active area
    localparam int SMS_YOFF = 48;             // SMS image Y offset inside VGA active area
    localparam int SMS_XW   = 512;            // SMS render width after 2x horizontal scale
    localparam int SMS_YH   = 384;            // SMS render height after 2x vertical scale

    // The VDP implements two independent graphic systems, a background
    // system and a sprite system.
    //
    //      BG renderer (P2):
    //        - Mode 4 BG tiles: name table -> 4 bit-planes -> CRAM palette -> 8-bit RGB
    //        - H/V tile flip support
    //        - BG horizontal scroll (reg8) and vertical scroll (reg9, wraps at 224)
    //
    //      Sprite renderer (P4):
    //        - Sprite attribute table (SAT) base from reg5[6:0]
    //        - Sprite pattern page from reg6[2] (0x0000 or 0x2000)
    //        - 8x8 or 8x16 sprite mode (reg1[1])
    //        - Per-line sprite cache of slots 0-7 (filled at SMS line transition)
    //        - First non-transparent sprite pixel wins; sprites always use upper CRAM

    // High-level renderer pipeline (data flows top -> bottom):
    //
    //                      +------------------------------+
    //    CPU write --->    | VRAM (true dual-port)        |
    //                      | Port A          Port B       | --> render reads, scheduled
    //                      +---------------+--------------+     by NT_FETCH / sprite preload
    //                                      |
    //                                      v
    //                      +------------------------------+
    //                      | NT_FETCH / preload sequencer |
    //                      +---------------+--------------+
    //                                      |
    //                                      v
    //                      +------------------------------+
    //                      | BG / sprite pattern row regs |
    //                      +---------------+--------------+
    //                                      |
    //                                      v   BG vs sprite priority -> final CRAM index
    //                      +------------------------------+
    //    CPU write --->    | CRAM (dual-port)             |
    //                      | Port A          Port B       |
    //                      +---------------+--------------+
    //                                      |
    //                                      v
    //                      RGB decode (xxBBGGRR -> 8-bit) -> output gate (SMS window only)

    //------------------------------------------------------------------------------------
    // Local nets
    //------------------------------------------------------------------------------------
    // SAT bases                                //---------------------------------------
    logic [13:0] c_sat_base;                 // Sprite attribute table base address
    logic [13:0] c_sat_xn_base;              // SAT X/tile sub-table base address
    // Sprite preload / VRAM fetch / BG addrs   //---------------------------------------
    logic        c_preload_sprite_23;        // Sprite preload window for slots 2..7
    logic        c_preload_sprite_01;        // Sprite preload window for slots 0..1
    logic        c_preload_sprite_line;      // Asserted during any sprite preload window
    logic [ 4:0] c_preload_sprite_01_off;    // Offset within slot-0/1 preload window
    logic [ 5:0] c_vram_fetch_sel_req;       // Requested VRAM micro-sequencer phase
    logic [13:0] c_pat0_addr;                // BG pattern plane-0 byte address
    logic [13:0] c_pat1_addr;                // BG pattern plane-1 byte address
    logic [13:0] c_pat2_addr;                // BG pattern plane-2 byte address
    logic [13:0] c_pat3_addr;                // BG pattern plane-3 byte address

    wire  [ 7:0] w_vram_cpu_rdata_i;         // VRAM Port-A read data to CPU-facing output
    wire  [ 7:0] w_vram_render_rdata;        // VRAM Port-B read data for renderer
    wire  [ 7:0] w_cram_pix_rdata;           // CRAM read data for current pixel
    wire  [ 7:0] w_cram_cpu_rdata_unused;    // CRAM Port-A readback (unused)
    logic [13:0] c_vram_cpu_addr;            // VRAM Port-A address muxed between read/write
    logic [13:0] c_vram_render_addr;         // VRAM Port-B render fetch address
    logic [ 5:0] r_vram_fetch_sel;           // Registered fetch selector aligned to VRAM latency
    logic [ 4:0] r_cram_rd_addr;             // Registered CRAM read address
    logic [ 7:0] r_nt_lo;                    // Name-table low byte latch
    logic [ 8:0] r_bg_tile_num;              // Current BG tile number including high bit
    logic [ 2:0] r_bg_py;                    // Y row index within current BG tile
    logic        r_bg_pal;                   // BG palette bank select bit
    logic [ 7:0] r_bg_pat0;                  // BG pattern plane-0 byte
    logic [ 7:0] r_bg_pat1;                  // BG pattern plane-1 byte
    logic [ 7:0] r_bg_pat2;                  // BG pattern plane-2 byte
    logic [ 7:0] r_bg_pat3;                  // BG pattern plane-3 byte
    logic        r_bg_hf;                    // Fetched tile's H-flip bit
    logic [ 4:0] r_bg_col;                   // Fetched tile's name-table column
    // Two fetched tiles waiting to be shown (buffer 0 the older): each window shows at
    // most two tile columns, chosen by tag against the live scrolled column
    logic [31:0] r_bgb_pat [0:1];            // {plane3, plane2, plane1, plane0}
    logic        r_bgb_hf  [0:1];            // H-flip
    logic        r_bgb_pal [0:1];            // Palette bank
    logic [ 4:0] r_bgb_col [0:1];            // Name-table column (tag)
    logic        c_bgb_sel;                  // Buffer holding the current pixel's column
    logic [ 2:0] c_bg_bit;                   // Bit index within the plane bytes
    logic        c_bg_fetch_win;             // BG fetch windows (two before the image)
    logic [ 7:0] c_fx;                       // Scrolled X of the tile fetched this window
    logic        c_fvsi;                     // VSI for the fetched column
    logic [ 8:0] c_fraw_y;                   // Fetch row before the 224-line wrap
    logic [ 7:0] c_fscr_y;                   // Fetch row, wrapped
    logic [ 7:0] r_spr_pat0 [0:7];           // Cached sprite plane-0 bytes for 8 slots
    logic [ 7:0] r_spr_pat1 [0:7];           // Cached sprite plane-1 bytes for 8 slots
    logic [ 7:0] r_spr_pat2 [0:7];           // Cached sprite plane-2 bytes for 8 slots
    logic [ 7:0] r_spr_pat3 [0:7];           // Cached sprite plane-3 bytes for 8 slots
    logic [ 7:0] r_sat_y_shadow [0:63];      // SAT Y-coordinate shadow entries
    logic [ 7:0] r_sat_x_shadow [0:63];      // SAT X-coordinate shadow entries
    logic [ 7:0] r_sat_n_shadow [0:63];      // SAT tile-number shadow entries
    logic        r_sprite_ovr;               // Sticky sprite overflow status bit
    logic        r_sprite_col;               // Sticky sprite collision status bit

    // BG tile renderer (scrolled coordinates)
    logic [ 4:0] c_tile_col;                 // Scrolled BG tile column index
    logic [ 4:0] c_tile_row;                 // Scrolled BG tile row index
    logic [ 2:0] c_bit_x;                    // Pixel X offset within tile
    logic [ 2:0] c_bit_y;                    // Pixel Y offset within tile
    logic [13:0] c_name_base;                // Name-table base address from reg2
    logic [13:0] c_name_addr;                // Name-table word address for current pixel

    logic        c_in_sms_v;                 // Current line is within SMS vertical window
    logic        c_in_sms_h;                 // Current pixel is within SMS horizontal window
    logic        c_in_sms;                   // Current pixel is inside SMS active window

    logic [ 8:0] c_sms_x_full;               // SMS X before truncation to 8-bit wrap domain
    logic [ 8:0] c_sms_y_full;               // SMS Y before truncation to 8-bit wrap domain
    logic [ 7:0] c_sms_x;                    // SMS pixel X coordinate (0..255)
    logic [ 7:0] c_sms_y;                    // SMS pixel Y coordinate (0..191)
    // Sprite Cache                             //---------------------------------------
    logic [ 7:0] r_spr_x [0:7];              // Cached sprite X for active line slots
    logic [ 7:0] r_spr_tile [0:7];           // Cached sprite tile number for active line slots
    logic [ 7:0] r_spr_row [0:7];            // Pixel row within tile (y - sy - 1)
    logic        r_spr_valid [0:7];          // Active-line validity bit per sprite slot
    logic [ 7:0] r_prev_sms_y;               // Previous SMS Y used for new-line detect
    // Sprite evaluation (one SAT entry per clock, in the blanking before each SMS line)
    logic [ 7:0] r_stg_x [0:7];              // Staged sprite X for the next SMS line
    logic [ 7:0] r_stg_tile [0:7];           // Staged sprite tile number for the next SMS line
    logic [ 7:0] r_stg_row [0:7];            // Staged pixel row within tile
    logic        r_stg_valid [0:7];          // Staged validity bit per sprite slot
    logic [ 3:0] r_stg_count;                // Active sprites found, saturating at 9
    logic        r_scan_busy;                // Evaluation in progress
    logic [ 5:0] r_scan_idx;                 // SAT entry being evaluated
    logic [ 7:0] r_scan_y;                   // SMS line being evaluated for
    logic [10:0] c_next_v;                   // Next VGA line
    logic [10:0] c_next_v_rel;               // Next VGA line relative to the SMS window
    logic        c_scan_start;               // Start evaluating for the next SMS line
    logic [ 7:0] c_scan_sy;                  // Y of the SAT entry being evaluated
    // Sprite pixel computation                 //---------------------------------------
    logic [ 7:0] c_in_x;                     // Per-slot in-range mask for current X
    logic [ 8:0] c_sms_x_spr9;                // c_sms_x with Sprite-Shift (reg0[3]) applied
    logic        c_lcb_active;                // Left-Column-Blank (reg0[5]): leftmost 8px

    // Derived combinational nets
    logic [ 7:0] c_scr_x;                    // Horizontally scrolled BG X coordinate
    logic [ 8:0] c_raw_y;                    // Pre-wrap vertical scroll sum
    logic [ 7:0] c_scr_y;                    // 224-line wrapped BG Y
    logic [ 7:0] r_hscroll_latched;          // reg8 sampled once per SMS scanline
    logic        c_hsi_active;               // HSI (reg0[6]): top 2 rows never H-scroll
    logic [ 7:0] r_vscroll_latched;          // reg9 sampled once per frame (at vblank)
    logic        c_vsi_active;               // VSI (reg0[7]): right 8 columns never V-scroll
    logic        c_bg_patbit;                // BG plane-0 bit at current pixel
    logic        c_bg_patbit1;               // BG plane-1 bit at current pixel
    logic        c_bg_patbit2;               // BG plane-2 bit at current pixel
    logic        c_bg_patbit3;               // BG plane-3 bit at current pixel
    logic [ 3:0] c_bg_cidx;                  // BG color index
    logic [ 4:0] c_bg_cram;                  // BG CRAM index with palette bank
    logic [ 4:0] c_spr_h;                    // Sprite height in lines
    logic        c_new_sms_line;             // Pulses on SMS line transition
    logic        c_spr_cand;                 // Any non-transparent sprite candidate present
    logic [ 2:0] c_spr_sel;                  // Selected sprite slot (lowest visible index)
    logic [ 7:0] c_spr_sel_x;                // X coordinate of selected sprite slot
    logic [ 7:0] c_spr_dx0;                  // Pixel X offset within sprite slot 0
    logic [ 7:0] c_spr_dx1;                  // Pixel X offset within sprite slot 1
    logic [ 7:0] c_spr_dx2;                  // Pixel X offset within sprite slot 2
    logic [ 7:0] c_spr_dx3;                  // Pixel X offset within sprite slot 3
    logic [ 7:0] c_spr_dx4;                  // Pixel X offset within sprite slot 4
    logic [ 7:0] c_spr_dx5;                  // Pixel X offset within sprite slot 5
    logic [ 7:0] c_spr_dx6;                  // Pixel X offset within sprite slot 6
    logic [ 7:0] c_spr_dx7;                  // Pixel X offset within sprite slot 7
    logic [ 7:0] c_spr_pix;                  // Opaque-hit bit per sprite slot
    logic [ 3:0] c_spr_cidx;                 // Color index from selected sprite slot
    logic        c_spr_hit;                  // Selected sprite is opaque
    logic [ 3:0] c_spr_cidx0;                // Slot-0 sprite color index
    logic [ 3:0] c_spr_cidx1;                // Slot-1 sprite color index
    logic [ 3:0] c_spr_cidx2;                // Slot-2 sprite color index
    logic [ 3:0] c_spr_cidx3;                // Slot-3 sprite color index
    logic [ 3:0] c_spr_cidx4;                // Slot-4 sprite color index
    logic [ 3:0] c_spr_cidx5;                // Slot-5 sprite color index
    logic [ 3:0] c_spr_cidx6;                // Slot-6 sprite color index
    logic [ 3:0] c_spr_cidx7;                // Slot-7 sprite color index
    logic [ 3:0] c_spr_cover_count;          // Opaque sprite count at pixel
    logic [ 4:0] c_spr_cram;                 // Sprite CRAM index (upper palette bank)
    logic [ 4:0] c_border_cram;              // Border/backdrop CRAM index (upper bank, reg7)
    logic [ 4:0] c_final_cram;               // Final palette index for current pixel
    logic [ 7:0] c_r_px;                     // Expanded red channel
    logic [ 7:0] c_g_px;                     // Expanded green channel
    logic [ 7:0] c_b_px;                     // Expanded blue channel
    logic        c_line_tick;                // Per-SMS-line decrement event
    logic        c_vblank;                   // VBlank region entry detect
    logic        c_line_after_active;        // The one SMS line immediately after active display
    logic        c_decrement_window;         // Active display, incl. the line right after it
    logic        c_reload_window;            // Rest of border/vblank (excl. that one line)
    logic        c_reload_tick;              // Per-SMS-line reload event within c_reload_window

    // Line counter state (see 'Line counter interrupt' below)
    logic [ 7:0] r_line_cnt;                 // Line interrupt down-counter state
    logic        r_line_int;                 // One-cycle line interrupt pulse (active-high internal)

    //-----------------------------------------------------------------------------------
    // Tasks and functions
    //-----------------------------------------------------------------------------------

    // Build the base sprite pattern address (plane 0) for the current sprite row.
    // Address layout:
    //   {pattern_page, tile_index, row_within_tile[2:0], plane_select[1:0]}
    // where plane_select is forced to 2'b00 here and added later by fetch logic.
    //
    // 8x16 mode details:
    //   - Sprite patterns are fetched from an even-aligned tile pair.
    //   - row[3] selects top (0) or bottom (1) tile of the 16-pixel sprite.
    //   - row[2:0] selects the line within that 8-line tile.
    //
    // `automatic` ensures per-call temporary storage (no shared static locals).
    function automatic [13:0] f_spr_pat0_addr;
        input [7:0] i_tile;
        input [7:0] i_row;
        input       i_sprite_8x16;
        input       i_pat_page;
        logic [7:0] base_tile;                  // Base/even-aligned tile index in 8x16 mode
        begin
            base_tile = i_sprite_8x16 ? ({i_tile[7:1], 1'b0} + {7'b0, i_row[3]}) : i_tile;
            f_spr_pat0_addr = {i_pat_page, base_tile, i_row[2:0], 2'b0};
        end
    endfunction

    // Select sprite slot base and append the bit-plane byte offset (0..3).
    // During sprite-preload cycles, this function is used by the VRAM render-address
    // scheduler to convert {slot, plane} into a concrete VRAM byte address.
    function automatic [13:0] f_spr_fetch_addr;
        input [2:0] i_slot;
        input [1:0] i_plane;
        input       i_sprite_8x16;
        input       i_pat_page;
        begin
            case (i_slot)
                3'd0: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[0], r_spr_row[0],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd1: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[1], r_spr_row[1],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd2: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[2], r_spr_row[2],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd3: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[3], r_spr_row[3],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd4: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[4], r_spr_row[4],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd5: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[5], r_spr_row[5],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd6: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[6], r_spr_row[6],
                                                         i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                default: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[7], r_spr_row[7],
                                                            i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
            endcase
        end
    endfunction

    // Return whether sprite Y entry `sy` is active on the current SMS scanline.
    // SMS SAT semantics:
    //   - sy == 8'hD0 is treated as an end marker (inactive).
    //   - Visible range is [sy + 1, sy + 1 + h), where h is 8 or 16.
    // This result gates per-line sprite cache validity for each candidate slot.
    function automatic logic f_act;
        input [7:0] sy, line;
        input [4:0] h;
        logic [8:0] t, b;                        // Inclusive top / exclusive bottom sprite bounds
        begin
            t = {1'b0, sy} + 9'd1;
            b = t + {4'b0, h};
            f_act = (sy != 8'hD0) && ({1'b0, line} >= t) && ({1'b0, line} < b);
        end
    endfunction

    // CRAM format: 0bxxBBGGRR, where each channel is 2 bits.
    // Use a slightly perceptual transfer curve instead of linear replication.
    function automatic [7:0] f_sms_ch2_to_u8;
        input [1:0] i_ch;
        begin
            case (i_ch)
                2'b00: f_sms_ch2_to_u8 = 8'h00;
                2'b01: f_sms_ch2_to_u8 = 8'h5B;
                2'b10: f_sms_ch2_to_u8 = 8'hB2;
                default: f_sms_ch2_to_u8 = 8'hFF;
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    // VRAM/CRAM address generation and fetch scheduling.
    // (The actual memory instances are near the bottom of the file.)
    // Sprite pattern preload runs in the LEFT VGA border (h_count 0..39), before the
    // SMS image window that starts at SMS_XOFF=64, so all 8 slots x 4 planes are read
    // ahead of time: slots 2..7 during h_count 0..23, slots 0..1 during 32..39.
    assign c_preload_sprite_23 = c_in_sms_v && i_active_video && (i_h_count < 11'd24);
    assign c_preload_sprite_01 = c_in_sms_v && i_active_video && (i_h_count >= 11'd24) && (i_h_count < 11'd32);
    assign c_preload_sprite_line = c_preload_sprite_23 || c_preload_sprite_01;
    assign c_preload_sprite_01_off = 5'(i_h_count[4:0] - 5'd24);
    assign c_vram_fetch_sel_req = c_preload_sprite_23 ? (6'd40 + i_h_count[4:0]) :
                                      c_preload_sprite_01 ? (6'd32 + c_preload_sprite_01_off) :
                                      {2'b00, i_h_count[3:0]};
    // Pattern byte address = tile*32 + row*4: {tile,5'b0}=tile*32 (32 bytes/char),
    // {row,2'b0}=row*4 (4 bytes per pixel row); planes 0..3 are the +0..+3 bytes.
    assign c_pat0_addr = {r_bg_tile_num, 5'b0} + {9'b0, r_bg_py, 2'b0};
    assign c_pat1_addr = c_pat0_addr + 14'd1;
    assign c_pat2_addr = c_pat0_addr + 14'd2;
    assign c_pat3_addr = c_pat0_addr + 14'd3;
    assign c_vram_cpu_addr = i_vram_wr ? i_vram_addr : i_vram_cpu_rd_addr;

    // VRAM render-address scheduler (drives Port-B read address):
    //   - Normal BG path (c_preload_sprite_line=0) uses a 7-step micro-sequence
    //     selected by c_vram_fetch_sel_req[3:0]:
    //       0: name table low byte      (tile number[7:0])
    //       1: name table high/attrs    (tile[8], H/V flip, palette)
    //       2: idle (the attrs land this clock; the plane addresses need them)
    //       3: pattern plane 0 byte
    //       4: pattern plane 1 byte
    //       5: pattern plane 2 byte
    //       6: pattern plane 3 byte
    //     Other selector values fall back to plane-3 address.
    //     A BG tile spans 16 VGA pixels (8 SMS px x 2x scale), so h_count[3:0] indexes
    //     this 7-of-16 sequence; selectors 7..15 idle on the plane-3 address. The tile
    //     fetched is two tiles ahead of the one shown (see c_fx).
    //
    //   - Sprite preload windows repurpose early left-border cycles to read sprite
    //     pattern planes ahead of the SMS active region:
    //       h_count 0..23   -> slots 2..7 (selectors 40..63)
    //       h_count 32..39  -> slots 0..1 (selectors 32..39)
    //       fetch_sel_req[4:2] = sprite slot index
    //       fetch_sel_req[1:0] = plane index (0..3)
    //     Address generation is delegated to f_spr_fetch_addr().
    //
    // Timing note:
    //   true_dual_port_memory is configured with REGISTERED=1 for VRAM, so the
    //   read data arrives one clock after this address is presented. NT_FETCH
    //   uses r_vram_fetch_sel (registered selector) to keep decoded phase and
    //   returned data aligned cycle-to-cycle.
    assign c_vram_render_addr = c_preload_sprite_line ?
                                f_spr_fetch_addr(c_vram_fetch_sel_req[4:2], c_vram_fetch_sel_req[1:0],
                                                 i_reg1[1], i_reg6[2]) :
                                (c_vram_fetch_sel_req[3:0] == 4'h0) ? c_name_addr :
                                (c_vram_fetch_sel_req[3:0] == 4'h1) ? (c_name_addr + 14'd1) :
                                (c_vram_fetch_sel_req[3:0] == 4'h3) ? c_pat0_addr :
                                (c_vram_fetch_sel_req[3:0] == 4'h4) ? c_pat1_addr :
                                (c_vram_fetch_sel_req[3:0] == 4'h5) ? c_pat2_addr :
                                (c_vram_fetch_sel_req[3:0] == 4'h6) ? c_pat3_addr :
                                c_pat3_addr;

    assign o_vram_cpu_rdata = w_vram_cpu_rdata_i;

    // Window detection and SMS pixel coordinates
    // VGA-to-SMS coordinate mapping.
    // VGA active area is 640x480. SMS image is 256x192, doubled to 512x384 and
    // centered at (SMS_XOFF, SMS_YOFF) = (64, 48).
    //
    //   VGA X: 64 ............................................... 575
    //           |<--------------- 512 pixels ------------------->|
    //   SMS X:       0                ...                     255
    //                 ^ divide-by-2 after subtracting XOFF
    //
    //   VGA Y: 48 ............................................... 431
    //           |<--------------- 384 pixels ------------------->|
    //   SMS Y:       0                ...                     191
    //                 ^ divide-by-2 after subtracting YOFF
    //
    // .--------------.---------------.---------------.
    // | Parameter    | NTSC          | PAL           |
    // :--------------+---------------+---------------:
    // | Master clock | 10.738635 MHz | 10.644606 MHz |
    // | Pixel clock  | 5.369 MHz     | 5.322 MHz     |
    // | Lines/frame  | 262           | 313           |
    // | Refresh      | 59.92 Hz      | 49.70 Hz      |
    // '--------------'---------------'---------------'

    assign c_in_sms_h = (i_h_count >= 11'(SMS_XOFF)) && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    assign c_in_sms_v = (i_v_count >= 11'(SMS_YOFF)) && (i_v_count < 11'(SMS_YOFF + SMS_YH));
    assign c_in_sms   = c_in_sms_h && c_in_sms_v && i_active_video;

    assign c_sms_x_full = (i_h_count - 11'(SMS_XOFF)) >> 1;
    assign c_sms_y_full = (i_v_count - 11'(SMS_YOFF)) >> 1;
    assign c_sms_x = c_sms_x_full[7:0];
    assign c_sms_y = c_sms_y_full[7:0];

    //-----------------------------------------------------------------------------------
    // BG scroll
    //-----------------------------------------------------------------------------------

    // SCROLL INHIBIT BITS

    // The background screen can be scrolled in one pixel increments 
    // both horizontally and vertically.  Two "scroll inhibit" bits 
    // allow you to inhibit scrolling in two screen areas:

    // If HSI (Horiz Scroll Inhibit) is set to 1, the 2 character high 
    // horizontal strip at the top of the screen does not scroll.

    // If VSI (Vert. Scroll Inhibit) is set to 1, the vertical band of 
    // 8 characters at the right edge of the screen does not scroll.

    // This feature simplifies the placement of score information at 
    // the top or right side of the screen.  When the background screen 
    // playfield scrolls, the scores remain in place if the scroll 
    // inhibit bits have been set.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 9

    // _Register 8_

    // R8 sets the horizontal scroll value for the background scene. A 
    // value of $00 produces no scrolling.  A value of $01 moves the 
    // background scene one pixel to the left, and moves the leftmost 
    // column of pixels to the rightmost column (the scrolling "wraps 
    // around").

    // Higher value of R8 "rotate" the screen horizontally to a 
    // maximum of 255 pixels for a value of $FF.  Note that horizontal 
    // scrolling resembles a rotating vertical cylinder, with graphic 
    // information disappearing from the left side of the screen and 
    // reappearing on the right side of the screen.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 21

    // _Register 9_

    // R9 sets the vertical scroll value for the background scene.  A 
    // value of $00 produces no scrolling.  A value of $01 moves the 
    // background scene one pixel upward.  The vertical scrolling 
    // resembles a rotating horizontal cylinder, but the "wrap around" 
    // point is not at the screen edge, as with horizontal acrolling. 
    // Rather, it is at the 28th character row. (Remember that the 
    // screen is organized as 28 character rows, with the top 24 
    // displayed on the screen).

    // Register 9 is latched in vertical blanking.

    // Real hardware samples reg8 once per scanline (a mid-line write only affects later
    // lines, not the one currently being drawn) rather than combinationally every pixel;
    // r_hscroll_latched (captured on c_new_sms_line, below) provides that. HSI (reg0[6])
    // additionally pins the top 2 character rows (16 raw SMS lines) to zero scroll.
    assign c_hsi_active = i_reg0[6] && (c_sms_y < 8'd16);

    // Horizontal: (sms_x + latched reg8) mod 256, or +0 within the HSI band.
    assign c_scr_x = c_sms_x + (c_hsi_active ? 8'h00 : r_hscroll_latched);

    // The manual note above ("Register 9 is latched in vertical blanking") is enforced by
    // r_vscroll_latched (captured on c_vblank, below) instead of sampling i_reg9 live every
    // pixel -- a mid-frame reg9 write must not affect the frame already being drawn. VSI
    // (reg0[7]) additionally pins the rightmost 8 character columns to zero V-scroll.
    assign c_vsi_active = i_reg0[7] && (c_sms_x >= 8'd192);

    // Vertical: (sms_y + latched reg9) mod 224 (192-line mode wraps at 224 pixels), or
    // +0 within the VSI band.
    assign c_raw_y = {1'b0, c_sms_y} + {1'b0, (c_vsi_active ? 8'h00 : r_vscroll_latched)};
    assign c_scr_y = (c_raw_y >= 9'd224) ? c_raw_y[7:0] - 8'd224 : c_raw_y[7:0];

    // BACKGROUND SYSTEM

    // The background system is composed of "characters" which are 
    // eight pixels high and eight pixels wide.  The screen is 
    // organized as 768 visible characters: 32 horizontal by 24
    // vertical.

    // An additional 4 character rows exist below the 24 visible 
    // vertical rows.  These additional rows are useful for scrolling 
    // new background information upwards onto the screen.

    // 2048 bytes of the video RAM function as the screen map. This map 
    // defines the screen positions of 896 characters (768 visible).

    // At every character position, there is a 16-bit (2 byte) word
    // which describes the following:

    // 1.  Which of 512 characters to display at the character position
    // (9 bits).

    // 2.  Whether or not to flip the character horizontally or 
    // vertically (2 bits).

    // 3.  Which of two sets of 16 colors to use for the character (1 
    // bit).

    // 4.  Whether sprites obscure the background, or vice versa (1 
    // bit).

    // 5.  Three uncommitted bits, useful for software flags (3 bits).

    // The visible screen map occupies 1536 bytes of video RAM (768 
    // characters, two bytes per character).

    // The nonvisible four rows of characters below the visible screen 
    // occupy 256 bytes (128 characters, two bytes per character).

    // This leaves 256 bytes of unused memory at the highest address 
    // of the 2048 byte screen map RAM.  These 256 bytes are normally 
    // used to store the Sprite Attribute Table.

    // This memory could also be used to store eight character 
    // patterns, if the Sprite Attribute Table is located elsewhere.
    // If the screen map is placed at $3800 (the usual case), the 
    // character numbers for the unused 256 bytes of screen map RAM are 
    // $1F0 through $1F7.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 8

    // _Register 2_

    // R2 sets the base address for the screen map.  It positions the 
    // 2048 screen map to one of eight starting addresses, on 2048 byte 
    // boundaries, according to the following table:

    // R2 Value    Screen Map Base Address

    //    $FF      $3800  <--- Normal Setting
    //    $FD      $3000
    //    $FB      $2800
    //    $F9      $2000
    //    $F7      $1800
    //    $F5      $1000
    //    $F3      $0800
    //    $F1      $0000

    // The normal setting for R2 is $FF, which positions the base 
    // address at $3800, the highest-addressed 2 KByte section of the 
    // 16 KByte Video RAM.

    // BG tile renderer (scrolled coordinates)
    // The background is fetched two 16-clock windows (two tiles) ahead of the pixel being
    // shown: window k (h_count[3:0] = 0..5) fetches the tile at screen X 8k+16, so with any
    // fine scroll both columns a window shows were fetched in full before it starts. The
    // windows run from h_count SMS_XOFF-32, where c_sms_x wraps to 240 and 248.
    assign c_bg_fetch_win = c_in_sms_v && i_active_video && (i_h_count >= 11'(SMS_XOFF - 32))
                            && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    assign c_fx        = {c_sms_x[7:3], 3'b0} + 8'd16 + (c_hsi_active ? 8'h00 : r_hscroll_latched);
    assign c_fvsi      = i_reg0[7] && (8'({c_sms_x[7:3], 3'b0} + 8'd16) >= 8'd192);
    assign c_fraw_y    = {1'b0, c_sms_y} + {1'b0, (c_fvsi ? 8'h00 : r_vscroll_latched)};
    assign c_fscr_y    = (c_fraw_y >= 9'd224) ? c_fraw_y[7:0] - 8'd224 : c_fraw_y[7:0];
    assign c_tile_col  = c_fx[7:3];
    assign c_tile_row  = c_fscr_y[7:3];
    assign c_bit_x     = c_scr_x[2:0];
    assign c_bit_y     = c_fscr_y[2:0];
    // Name-table address: base = reg2[3:1]*2048 (2 KB boundary; reg2=$FF -> $3800)
    // + tile_row*64 (row = 32 tiles * 2 bytes) + tile_col*2 (2 bytes per name entry).
    assign c_name_base = {i_reg2[3:1], 11'b0};
    assign c_name_addr = c_name_base
                            + {3'b0, c_tile_row, 6'b0}
                            + {8'b0, c_tile_col, 1'b0};

    // 32 bytes define a single 8 by 8 pixel character.  The character 
    // generator portion of the Video RAM thus is capable of defining 
    // up to 448 characters.
    //                                        ┌─┬─┬─┬─┬─┬─┬─┬─┐
    //                                        │0│ │ │ │ │ │ │ │ 3
    // ┌────┬────┬────┬────┐                  ├─┴─┴─┴─┴─┴─┴─┴─┤ 
    // │    │ 00 │ 01 │ 01 │ #8           ┌─┬─┼─┬─┬─┬─┬─┬─┐   │ 7
    // ├────┴────┴────┴────┤              │0│ │ │ │ │ │ │ │ 2 │
    // │       B    G    R │              ├─┴─┴─┴─┴─┴─┴─┴─┤   │ 11
    // │ R+G = light yellow│          ┌─┬─┼─┬─┬─┬─┬─┬─┐   │ 6 │
    //                                │0│ │ │ │ │ │ │ │ 1 │   │ 15
    //                                ├─┴─┴─┴─┴─┴─┴─┴─┤   │10 │
    //                            ┌─┬─┼─┬─┬─┬─┬─┬─┐   │ 5 │   │ 19
    //                            │1│ │ │ │ │ │ │ │ 0 │   │14 │
    //                            ├─┴─┴─┴─┴─┴─┴─┴─┤   │ 9 │   │ 23
    //                            │               │ 4 │   │18 │
    //                            │               │   │13 │   │ 27
    //                            │               │ 8 │   │22 │
    //                            │               │   │17 │   │ 31
    //                            │               │12 │   │26─┘
    //                            │               │   │21 │ 
    //                            │               │16 │   │30
    //                            │               │   │25─┘
    //                            │               │20 │
    //                            │               │   │29
    // ┌──────────────┐           │               │24─┘
    // │              │           │               │
    // │              │           │               │28
    // │              │           └───────────────┘
    // │              │
    // ├──────────────┤◄────────────────────────────────────────┐
    // │   32 bytes   │                                         │
    // ├──────────────┤                      0: First 16 colors │
    // │              │                      1: Second 16 colors│
    // │              │                  ┌─S/W─┐  ▲    ┌────────┴────────┐
    // │              │                  │ USE │  │    │                 │
    // │              │                  ┌─┬─┬─┬─┬┼┬─┬─┬─────────────────┐
    // │              │                  │ │ │ │●│●│●│●│  Pattern Number │
    // │              │                  └─┴─┴─┴┼┴─┴┼┴┼┴─┴─┴─┴─┴─┴─┴─┴─┴─┘
    // │              │                         │   │ └──► 1=Flip Horiz; 0=No Flip
    // │              │                         │   └────► 1=Flip Vert; 0=No Flip
    // │              │                         │
    // │   PATTERNS   │ 0: all sprites in     ◄─┘
    // │              │    front of background     
    // │              │ 1: background colors     ┌─────────────────────────────────┐
    // │              │    1-15 in front of     .│┌─────┬─────┬─────────────┬─────┐│─────
    // │              │    sprites          .    ││$0123│$0456│             │$0265││  ▲
    // │              │                 .        │├─────┴─────┴─────────────┴─────┤│  │
    // │              │             .            ││                               ││  │
    // │              │         .                ││                               ││ 24 
    // │              │     .                    ││                               ││ rows
    // ├──────────────┤ .                        ││                               ││  │
    // │   SCREEN     │                          ││                               ││  │
    // │     MAP      │                          ││                               ││  ▼
    // ├──────────────┤ .   .   .   .   .   .   .│└───────────────────────────────┘│─────
    // └──────────────┘                          └─────────────────────────────────┘
    //                                                         ???
    //                                                    ┌─┬─┬─┬─┬───────┐
    //                                                R7: │-│-│-│-│       │ 
    //                                                    └─┴─┴─┴─┴─┴─┴─┴─┘

    // CHARACTER PATTERNS

    // The actual dot patterns for screen images are called characters. 
    // Character patterns are used by both the background system and 
    // the sprites.

    // Every character is made up of 32 bytes.  These bytes are 
    // orgaized as eight 4 byte groups, where each 4 byte group forms 
    // one row of pixels.

    // Four bits are required to select 16 colors.  These bits come 
    // from corresponding bits in the four planes.  The table on the 
    // next page shows a 32 byte character patern.  "0's" are shown as 
    // periods for clarity.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 13

    // AN EXAMPLE CHARACTER PATTERN

    // Byte  b7 b6 b5 b4 b3 b2 b1 b0 

    //  0    1  1  1  1  1  1  1  1   c0    FIRST PIXEL ROW:
    //  1    .  .  .  .  .  .  .  .   c1    '0101' = color #5
    //  2    1  1  1  1  1  1  1  1   c2
    //  3    .  .  .  .  .  .  .  .   c3

    //  4    .  .  .  .  .  .  .  .   c0    SECOND PIXEL ROW:
    //  5    .  .  .  .  .  .  .  .   c1    '1100' = color #12,
    //  6    1  1  .  .  .  .  .  .   c2    '0000' = color #0.
    //  7    1  1  .  .  .  .  .  .   c3

    //  8    .  .  .  .  .  .  .  .   c0    THIRD PIXEL ROW
    //  9    .  .  .  .  .  .  .  .   c1
    //  10   1  1  .  .  .  .  .  .   c2
    //  11   1  1  .  .  .  .  .  .   c3

    //  12   .  .  .  .  .  .  .  .   c0    FOURTH PIXEL ROW
    //  13   .  .  .  .  .  .  .  .   c1
    //  14   1  1  .  .  .  .  .  .   c2
    //  15   1  1  .  .  .  .  .  .   c3

    //  16   .  .  .  .  .  .  .  .   c0    FIFTH PIXEL ROW
    //  17   .  .  .  .  .  .  .  .   c1
    //  18   1  1  .  .  .  .  .  .   c2
    //  19   1  1  .  .  .  .  .  .   c3

    //  20   .  .  .  .  .  .  .  .   c0    SIXTH PIXEL ROW
    //  21   .  .  .  .  .  .  .  .   c1
    //  22   1  1  .  .  .  .  .  .   c2
    //  23   1  1  .  .  .  .  .  .   c3

    //  24   .  .  .  .  .  .  .  .   c0    SEVENTH PIXEL ROW
    //  25   .  .  .  .  .  .  .  .   c1
    //  26   1  1  .  .  .  .  .  .   c2
    //  27   1  1  .  .  .  .  .  .   c3

    //  28   .  .  .  .  .  .  .  .   c0    EIGHTH PIXEL ROW
    //  29   1  1  1  1  1  1  1  1   c1    '0010' = color #2
    //  30   .  .  .  .  .  .  .  .   c2
    //  31   .  .  .  .  .  .  .  .   c3

    // This pattern represents a multicolor letter "C".

    // The top section is color #5 (reading corresponding bits from MSB 
    // to LSB, 0101).

    // The vertical section is color #12 (1100).

    // The bottom section is color #2 (0010).

    // Which colors these represent depends on the values stored in 
    // color RAM locations 2, 5 and 12.

    // NOTE: the 8 by 8 character background color is #0 (0000).

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 14

    // Four-stage BG pattern fetch: use planes 0/1/2/3 for full 4-bit BG index.
    // The shown pixel's buffer is the one tagged with its scrolled column; its bit is
    // 7 - x within the tile (bit 7 is the leftmost pixel), or x when the tile is H-flipped.
    assign c_bgb_sel    = (r_bgb_col[0] != c_scr_x[7:3]);
    assign c_bg_bit     = r_bgb_hf[c_bgb_sel] ? c_bit_x : (3'd7 - c_bit_x);
    assign c_bg_patbit  = r_bgb_pat[c_bgb_sel][{2'd0, c_bg_bit}];
    assign c_bg_patbit1 = r_bgb_pat[c_bgb_sel][{2'd1, c_bg_bit}];
    assign c_bg_patbit2 = r_bgb_pat[c_bgb_sel][{2'd2, c_bg_bit}];
    assign c_bg_patbit3 = r_bgb_pat[c_bgb_sel][{2'd3, c_bg_bit}];
    assign c_bg_cidx    = {c_bg_patbit3, c_bg_patbit2, c_bg_patbit1, c_bg_patbit};
    assign c_bg_cram    = {r_bgb_pal[c_bgb_sel], c_bg_cidx};

    // SPRITES

    // A sprite is an easily movable object.  The VDP provides 64 
    // independent sprites.  A control bit controls the size of all 
    // sprites: 0 for an 8H by 8V spite, 1 for an 8H by 16V sprite.

    // Each sprite uses a three byte entry in a Sprite Attribute Table 
    // (in Video RAM) to set it's vertical and Horizontal position, and 
    // to select one of 256 characters to be displayed for the sprite.

    // A VDP control bit (Sprite Shift, bit 3 of R0) shifts all sprites 
    // 8 pixels to the left. This allows sprites to smoothly scroll 
    // off the left edge of the screen.

    // Sprite and background characters are drawn from the same "pool" 
    // of character patterns in video RAM.  Thus sprites have the same 
    // color capabilities as background characters: 16 colors at a time 
    // from a choice of 64 colors.

    // Sprite colors are always taken from the second group of 16 
    // colors in the color RAM.

    // Sprites do not scroll when the background scene is scrolled.

    // Sprites can be placed over or under other sprites.  Sprites can 
    // also appear over or under characters in the background scene.

    // Up to eight sprites can occupy a single horizontal raster line. 
    // A VDP status register bit is provided to alert you when nine or 
    // more sprites are positioned on the same line.  A horizontal 
    // raster line containing nine or more sprites is not displayed 
    // properly.

    // Another VDP status register bit indicates that two sprite 
    // patterns touched (collided).

    // If smooth appearing and disappearing of sprites is desired on 
    // _both_ edges of the screen, another VDP control bit (R0, bit 5) 
    // can be set to 1 to blank the left column of characters.

    // Thus if R0 bit 3 is set to 0 (no shift left), and R0 bit 5 is 
    // set to 1 (blank left column), the screen is reduced to 31 
    // character columns, and sprites enter and leave the screen 
    // smoothly.  The left edge is handled by the fact that sprite 
    // hpos=0 puts the sprite in the left column, which is blanked in 
    // this mode.

    // _Register 0_
    // _Register 1_

    // R0 and R1 set the VDP display and interrupt mode.

    // R0: b7   VSI  Vertical Scroll Inhibit (right 8 char columns).
    //               0: Scroll along with background.
    //               1: Fixed (no scroll).

    //     b6   HSI  Horizontal Scroll Inhibit (top 2 char rows).
    //               0: Scroll along with background.
    //               1: Fixed (no scroll).

    //     b5   LCB  Left Column Blank.
    //               0: Normal Display.
    //               1: Blank left char column (border color).

    //     b4   IE1  Interrupt Enable.

    //     b3   SS   Sprite Shift.
    //               0: Normal sprite position.
    //               1: Shift all sprites 8 pixels to the left.

    //     b2   1    [Always set this to 1].

    //     b1   1    [Always set this to 1].

    //     b0   ES   External Sync.
    //               [Always set this to 0].

    // R1: b7   1    [Always set this to 1].

    //     b6   DIS  Display ON.
    //               0: Blank whole screen.
    //               1: Normal video.

    //     b5   IE   Interrupt Enable.

    //     b4   0    [Always set this to 0].

    //     b3   0    [Always set this to 0].

    //     b2   0    [Always set this to 0].

    //     b1   SZ   Sprite Size.
    //               0: All sprites are 8 by 8.
    //               1: All sprites are 8 by 16.

    //     b0   0    [Always set this to 0].

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 19
    //
    // reg0 and reg7 now reach this module (see i_reg0/i_reg7 above): H/V Scroll-Inhibit
    // and the reg7 border color are implemented where reg0/reg7 are consumed below;
    // Sprite-Shift and Left-Column-Blank are implemented in the sprite section further
    // down (search c_sms_x_spr9 / c_lcb_active).

    // The two bit interrupt control field is defined as follows:

    // IE IE1    Enabled Interrupt:
    // ----------------------------
    //  0  1     Raster Line.
    //  1  1     VBLANK and Raster Line.

    // _Register 6_

    // R6 sets the base address for the sprite patterns.  Only two 
    // values are valid for R6:

    // R6 Value      Sprite Patterns
    // -----------------------------
    //    $FB        First 8K of Video RAM  <--- Normal Value
    //    $FF        Second 8K of Video RAM

    // The preferred location for the sprite patterns is in the first 
    // 8K of video RAM, since the full 8192 bytes are available for 
    // patterns.  In the second 8K, 2048 bytes are lost to the screen 
    // map and Sprite Attribute Table.  Thus 256 sprite patterns can be 
    // stored in the first 8K, but only 192 sprite patterns can be 
    // stored in the second 8K.

    //-----------------------------------------------------------------------------------
    // Sprite attribute table (SAT)
    //-----------------------------------------------------------------------------------
    // SPRITE ATTRIBUTE TABLE

    // A 256 byte section of Video RAM functions as the Sprite 
    // Attribute Table.  VDP register R5 is usually set to $FF to 
    // position the Sprite Attribute Table at $3F00, the last 256 bytes 
    // of Video RAM.

    // The Sprite Attribute Table is organized as shown on the table on 
    // the next page.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 10

    // Sprite Attribute Table Organization
    // -----------------------------------

    // Address  Attribute
    // ------------------

    // 3F00     vpos #0
    // 3F01     vpos #1
    // 3F02     vpos #2
    // 3F03     vpos #3
    // 3F04     vpos #4
    // 3F05     vpos #5
    // 3F06     vpos #6
    // 3F07     $D0 (terminator)
    // .
    // .
    // .
    // 3F3E
    // 3F3F     vpos #63

    // 3F40     64 unused bytes.  [Can put two
    // .        32 byte character patterns here
    // .        and address as char's $1FA and $1FB].
    // .
    // 3F7F

    // 3F80     hpos #0
    // 3F81     char code #0
    // 3F82     hpos #1
    // 3F83     char code #1
    // 3F84     hpos #2
    // 3F85     char code #2
    // 3F86
    // 3F87
    // .
    // .
    // 3FFE     hpos #63
    // 3FFF     char code #63

    // The special code $D0 is placed as a vertical position code to 
    // tell the sprite hardware to stop searching the list for sprites. 
    // All sprites which occur after the $D0 entry are disabled.

    // When two sprites overlap, the higher numbered sprite will be
    // displayed on top.  The overlap priority is thus set by the
    // positions of the sprites in the table.
    //
    // NOTE: this is the Sega Mk3 manual's wording, but real SMS/GG VDP hardware -- and
    // every widely-used community reference (e.g. Charles MacDonald's VDP documentation)
    // -- documents the opposite: the LOWER-numbered/earlier sprite in the table wins an
    // opaque-pixel conflict. c_spr_sel below (lowest-index-wins priority encoder) and
    // SPRITE_CACHE's ascending-index SAT scan already implement that real-hardware
    // behavior; the manual excerpt above is kept only as historical context, not guidance.

    // The horizontal position bytes locate the upper left corner of 
    // the sprite at one of 255 horizontal coordinates on the screen. 
    // An hpos=0 puts the sprite on the left column of the screen (left 
    // 8 pixels).  An hpos=255 puts the sprite at the last pixel 
    // column; only the left column pixels of the sprite are seen and 
    // the other 7 columns in the sprite pattern are blanked.

    // This makes it easy to smoothly scroll a sprite off the _right_ 
    // edge of the screen.

    // Setting a VDP Sprite Shift bit (R0, bit 3) shifts all sprite 
    // patterns eight pixels to the left.  This allows sprites to be 
    // smoothly scrolled off the _left_ edge of the screen.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 11
    // _Register 5_

    // R5 controls the base address for the Sprite Attribute Table. 
    // This 256 byte table can be positioned at one of 64 starting 
    // addresses in Video RAM.

    // The base address is formatted in R5 as follows:

    //     +---+-----+-----+-----+-----+----+----+---+
    // R5: | 1 | A13 | A12 | A11 | A10 | A9 | A8 | 1 |
    //     +---+-----+-----+-----+-----+----+----+---+

    // The normal setting for R5 is $FF, which positions the Sprite 
    // Attribute Table at $3F00.  When R2 is $FF, placing the screen 
    // map at $3800, and R5 is $FF, the unused top 256 bytes of screen 
    // map memory is occupied by the 256 byte Sprite Attribute Table.

    assign c_spr_h = i_reg1[1] ? 5'd16 : 5'd8;

    //-----------------------------------------------------------------------------------
    // Sprite line cache - filled once per SMS scanline
    //-----------------------------------------------------------------------------------
    // Sprite cache overview.
    // This block snapshots sprite attributes into a small per-line cache so pixel
    // selection can be done without SAT address math in the hot combinational path.
    //
    // 1) SAT shadow mirrors CPU writes in real time
    //
    //     VRAM write port
    //         |
    //         +--> [c_sat_base .. c_sat_base+63]   --> r_sat_y_shadow[0..63]
    //         |
    //         +--> [c_sat_xn_base .. +127] even    --> r_sat_x_shadow[0..63]
    //         |
    //         +--> [c_sat_xn_base .. +127] odd     --> r_sat_n_shadow[0..63]
    //
    // 2) In the horizontal blanking of the VGA line before each new SMS line
    //    (h_count H_SPR_SCAN..H_SPR_SCAN+63), evaluate one SAT entry per clock for
    //    that line and stage the first 8 active sprites:
    //
    //     For each active SAT entry si, in order, while fewer than 8 are staged:
    //       r_stg_x[n]     <= r_sat_x_shadow[si]
    //       r_stg_tile[n]  <= r_sat_n_shadow[si]
    //       r_stg_row[n]   <= sms_y - sat_y - 1
    //       r_stg_valid[n] <= 1
    //
    //    On the new SMS line (c_new_sms_line) the staged slots become the cache
    //    (r_spr_*), on the same clock as when the whole scan was done in that one
    //    clock. A SAT write in the 80 clocks between the start of the evaluation and
    //    the new line takes effect one SMS line later, as on the real VDP, which also
    //    evaluates sprites during the line before. One entry per clock keeps the scan
    //    small enough for XST (the single-clock 64-entry scan exhausted its memory).
    //
    // 3) Later in pixel stage, c_in_x[] and priority select use this cache
    //    (lowest-index visible sprite wins).
    //
    // Data layout diagram
    // -------------------
    //   SAT shadow arrays                     Per-line cache arrays
    //   -----------------                     ---------------------
    //   r_sat_y_shadow[0..63]       -----+      r_spr_x[0..7]
    //   r_sat_x_shadow[0..63]       --+  |      r_spr_tile[0..7]
    //   r_sat_n_shadow[0..63]       -+|  |      r_spr_row[0..7]
    //                                 || |      r_spr_valid[0..7]
    //   on c_new_sms_line ------------++-+-->  (snapshot for current line)
    //
    // Timing sketch (per scanline)
    // ----------------------------
    //   sms_y changes:      |^^^^ new line ^^^^|
    //   c_new_sms_line:     ___/----\________________
    //   cache update:       ___[copy+classify]_______
    //   pixel use:          _________[consume]_______
    //
    // Notes:
    //   - sy == 8'hD0 marks sprite-end/inactive in f_act().
    //   - sprite height comes from reg1[1] (8 or 16).
    //   - SAT scan stops at the first 0xD0 terminator, matching SMS list semantics.
    //   - The first 8 active sprites on the line are cached for rendering.
    //   - A 9th active sprite raises the overflow flag for the status path.

    assign c_new_sms_line = (c_sms_y != r_prev_sms_y) && c_in_sms_v;

    //-----------------------------------------------------------------------------------
    // Sprite pixel computation (combinational, first non-transparent slot wins)
    //-----------------------------------------------------------------------------------
    // Sprite pixel selection flow.
    //
    //  r_spr_* cache (8 slots) --> in-range test (c_in_x[si])
    //                               |
    //                               +--> per-slot color index (c_spr_cidxN)
    //                                       |
    //                                       +--> transparency test (cidx != 0)
    //                                               |
    //                                               +--> c_spr_pix[si]
    //                                                       |
    //                                                       +--> priority encoder
    //                                                             (lowest si wins)
    //                                                                  |
    //                                                                  +--> c_spr_sel
    //                                                                  +--> c_spr_cidx
    //                                                                  +--> c_spr_hit
    //
    // Collision flag behavior (SMS status approximation):
    //   If more than one sprite is opaque at the current pixel,
    //   r_sprite_col is set and remains set until i_status_clr.

    // Per-slot in-range mask. All 8 cached slots' pattern planes were preloaded in the
    // left border, so each slot's color index is decoded in parallel (below); VRAM read
    // pressure is reduced by spreading those reads across idle border cycles.
    // c_in_x is declared in Local nets; assignments below drive per-slot in-range bits.
    //
    // Sprite Shift (reg0[3]): shifts all sprites 8px left so they can scroll smoothly off
    // the left edge. Comparing c_sms_x_spr9 (= c_sms_x, +8 when SS is set) against each
    // slot's stored hpos is equivalent to comparing raw c_sms_x against (hpos-8) -- i.e.
    // the sprite's effective on-screen footprint shifts left by 8 without needing to
    // subtract 8 from every slot's cached X. Both bounds are computed in 9-bit space (not
    // 8-bit) so a slot near the right edge (hpos+8 > 255) clips at the screen edge instead
    // of wrapping around to falsely light up columns near x=0 -- true with or without SS.
    assign c_sms_x_spr9 = {1'b0, c_sms_x} + (i_reg0[3] ? 9'd8 : 9'd0);

    // Left Column Blank (reg0[5]): blanks the leftmost 8-pixel column to the backdrop
    // color, normally paired with Sprite Shift so sprites enter/exit both edges smoothly
    // (hpos=0 would otherwise put a sprite in that same now-blanked column).
    assign c_lcb_active = i_reg0[5] && (c_sms_x < 8'd8);

    assign c_in_x = {r_spr_valid[7] && (c_sms_x_spr9 >= {1'b0, r_spr_x[7]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[7]} + 9'd8),
                     r_spr_valid[6] && (c_sms_x_spr9 >= {1'b0, r_spr_x[6]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[6]} + 9'd8),
                     r_spr_valid[5] && (c_sms_x_spr9 >= {1'b0, r_spr_x[5]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[5]} + 9'd8),
                     r_spr_valid[4] && (c_sms_x_spr9 >= {1'b0, r_spr_x[4]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[4]} + 9'd8),
                     r_spr_valid[3] && (c_sms_x_spr9 >= {1'b0, r_spr_x[3]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[3]} + 9'd8),
                     r_spr_valid[2] && (c_sms_x_spr9 >= {1'b0, r_spr_x[2]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[2]} + 9'd8),
                     r_spr_valid[1] && (c_sms_x_spr9 >= {1'b0, r_spr_x[1]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[1]} + 9'd8),
                     r_spr_valid[0] && (c_sms_x_spr9 >= {1'b0, r_spr_x[0]}) && (c_sms_x_spr9 < {1'b0, r_spr_x[0]} + 9'd8)};

    // Priority mux: the lowest-index visible slot wins. Per-slot color indices
    // (c_spr_cidx0..7) are already computed from the pre-cached pattern bytes.
    // NOTE: c_spr_sel_x is currently unused downstream (the per-slot c_spr_dxN feed
    // the pixel path); kept for readback/debug.
    assign c_spr_sel_x = (c_spr_sel == 3'd0) ? r_spr_x[0] : // X coordinate of selected sprite slot
                         (c_spr_sel == 3'd1) ? r_spr_x[1] :
                         (c_spr_sel == 3'd2) ? r_spr_x[2] :
                         (c_spr_sel == 3'd3) ? r_spr_x[3] :
                         (c_spr_sel == 3'd4) ? r_spr_x[4] :
                         (c_spr_sel == 3'd5) ? r_spr_x[5] :
                         (c_spr_sel == 3'd6) ? r_spr_x[6] : r_spr_x[7];
    // Truncating the 9-bit c_sms_x_spr9 to 8 bits before subtracting is safe: modular
    // (wraparound) subtraction gives the same 0..7 result whether or not you truncate
    // first, as long as c_in_x above has already confirmed the true 9-bit difference is
    // in that range.
    assign c_spr_dx0 = c_sms_x_spr9[7:0] - r_spr_x[0];
    assign c_spr_dx1 = c_sms_x_spr9[7:0] - r_spr_x[1];
    assign c_spr_dx2 = c_sms_x_spr9[7:0] - r_spr_x[2];
    assign c_spr_dx3 = c_sms_x_spr9[7:0] - r_spr_x[3];
    assign c_spr_dx4 = c_sms_x_spr9[7:0] - r_spr_x[4];
    assign c_spr_dx5 = c_sms_x_spr9[7:0] - r_spr_x[5];
    assign c_spr_dx6 = c_sms_x_spr9[7:0] - r_spr_x[6];
    assign c_spr_dx7 = c_sms_x_spr9[7:0] - r_spr_x[7];
    assign c_spr_hit = c_spr_cand && (c_spr_cidx != 4'h0);

    // Slot-0 sprite color index
    assign c_spr_cidx0 = {r_spr_pat3[0][3'd7 - c_spr_dx0[2:0]], r_spr_pat2[0][3'd7 - c_spr_dx0[2:0]],
                          r_spr_pat1[0][3'd7 - c_spr_dx0[2:0]], r_spr_pat0[0][3'd7 - c_spr_dx0[2:0]]};
    // Slot-1 sprite color index
    assign c_spr_cidx1 = {r_spr_pat3[1][3'd7 - c_spr_dx1[2:0]], r_spr_pat2[1][3'd7 - c_spr_dx1[2:0]],
                          r_spr_pat1[1][3'd7 - c_spr_dx1[2:0]], r_spr_pat0[1][3'd7 - c_spr_dx1[2:0]]};
    // Slot-2 sprite color index
    assign c_spr_cidx2 = {r_spr_pat3[2][3'd7 - c_spr_dx2[2:0]], r_spr_pat2[2][3'd7 - c_spr_dx2[2:0]],
                          r_spr_pat1[2][3'd7 - c_spr_dx2[2:0]], r_spr_pat0[2][3'd7 - c_spr_dx2[2:0]]};
    // Slot-3 sprite color index
    assign c_spr_cidx3 = {r_spr_pat3[3][3'd7 - c_spr_dx3[2:0]], r_spr_pat2[3][3'd7 - c_spr_dx3[2:0]],
                          r_spr_pat1[3][3'd7 - c_spr_dx3[2:0]], r_spr_pat0[3][3'd7 - c_spr_dx3[2:0]]};
    // Slot-4 sprite color index
    assign c_spr_cidx4 = {r_spr_pat3[4][3'd7 - c_spr_dx4[2:0]], r_spr_pat2[4][3'd7 - c_spr_dx4[2:0]],
                          r_spr_pat1[4][3'd7 - c_spr_dx4[2:0]], r_spr_pat0[4][3'd7 - c_spr_dx4[2:0]]};
    // Slot-5 sprite color index
    assign c_spr_cidx5 = {r_spr_pat3[5][3'd7 - c_spr_dx5[2:0]], r_spr_pat2[5][3'd7 - c_spr_dx5[2:0]],
                          r_spr_pat1[5][3'd7 - c_spr_dx5[2:0]], r_spr_pat0[5][3'd7 - c_spr_dx5[2:0]]};
    // Slot-6 sprite color index
    assign c_spr_cidx6 = {r_spr_pat3[6][3'd7 - c_spr_dx6[2:0]], r_spr_pat2[6][3'd7 - c_spr_dx6[2:0]],
                          r_spr_pat1[6][3'd7 - c_spr_dx6[2:0]], r_spr_pat0[6][3'd7 - c_spr_dx6[2:0]]};
    // Slot-7 sprite color index
    assign c_spr_cidx7 = {r_spr_pat3[7][3'd7 - c_spr_dx7[2:0]], r_spr_pat2[7][3'd7 - c_spr_dx7[2:0]],
                          r_spr_pat1[7][3'd7 - c_spr_dx7[2:0]], r_spr_pat0[7][3'd7 - c_spr_dx7[2:0]]};
    assign c_spr_pix = {c_in_x[7] && (c_spr_cidx7 != 4'h0),
                        c_in_x[6] && (c_spr_cidx6 != 4'h0),
                        c_in_x[5] && (c_spr_cidx5 != 4'h0),
                        c_in_x[4] && (c_spr_cidx4 != 4'h0),
                        c_in_x[3] && (c_spr_cidx3 != 4'h0),
                        c_in_x[2] && (c_spr_cidx2 != 4'h0),
                        c_in_x[1] && (c_spr_cidx1 != 4'h0),
                        c_in_x[0] && (c_spr_cidx0 != 4'h0)};

    assign c_spr_cand = |c_spr_pix;
    assign c_spr_sel  = c_spr_pix[0] ? 3'd0 :
                        c_spr_pix[1] ? 3'd1 :
                        c_spr_pix[2] ? 3'd2 :
                        c_spr_pix[3] ? 3'd3 :
                        c_spr_pix[4] ? 3'd4 :
                        c_spr_pix[5] ? 3'd5 :
                        c_spr_pix[6] ? 3'd6 : 3'd7;

    // Opaque sprite count at pixel
    assign c_spr_cover_count = {3'b000, c_spr_pix[0]} + {3'b000, c_spr_pix[1]} +
                               {3'b000, c_spr_pix[2]} + {3'b000, c_spr_pix[3]} +
                               {3'b000, c_spr_pix[4]} + {3'b000, c_spr_pix[5]} +
                               {3'b000, c_spr_pix[6]} + {3'b000, c_spr_pix[7]};

    assign c_spr_cidx = (c_spr_sel == 3'd0) ? c_spr_cidx0 :
                        (c_spr_sel == 3'd1) ? c_spr_cidx1 :
                        (c_spr_sel == 3'd2) ? c_spr_cidx2 :
                        (c_spr_sel == 3'd3) ? c_spr_cidx3 :
                        (c_spr_sel == 3'd4) ? c_spr_cidx4 :
                        (c_spr_sel == 3'd5) ? c_spr_cidx5 :
                        (c_spr_sel == 3'd6) ? c_spr_cidx6 :
                        c_spr_cidx7;

    // Sprites use upper 16 CRAM entries (cram[16..31])
    assign c_spr_cram = {1'b1, c_spr_cidx};

    // Border/backdrop color: reg7[3:0] indexes the same upper 16 CRAM entries
    // sprites use (cram[16..31]); painted outside the SMS active window.
    assign c_border_cram = {1'b1, i_reg7[3:0]};

    // SPRITE/BACKGROUND DISPLAY PRIORITY

    // Sprites can appear in front of or behind the background scene. 
    // This is controlled by bit 12 of the 16-bit background character 
    // code.  If this bit is set to 0, all sprites appear over the 
    // background.  If this bit is set to 1, background colors #1-15 
    // appear over the sprites. Background color #0 always appears 
    // under the sprites.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 12

    // Final pixel: sprite over BG when sprite is non-transparent
    // Final palette path.
    //
    //   BG path:      pattern planes -> bg_cidx -> bg_cram_index
    //   Sprite path:  pattern planes -> spr_cidx -> spr_cram_index (upper 16)
    //                                      |
    //                        choose sprite when non-zero + in-range
    //                                      v
    //                              c_final_cram (5 bits)
    //                                      |
    //                          registered into r_cram_rd_addr
    //                                      |
    //                                CRAM read returns byte
    //                                      |
    //                        decode xxBBGGRR to 8-bit RGB
    //                                      |
    //                          gate to black outside SMS window
    // NOTE: BG-over-sprite priority (name-table word bit 12) is not implemented; an
    // opaque sprite pixel always wins over background here.
    assign c_final_cram = (c_spr_hit) ? c_spr_cram : c_bg_cram;

    // COLOR

    // The attribute of color is carried in the character patterns in 
    // the character generator portion of the Video RAM.  Each pixel in 
    // the character pattern contains 4 bits of information.  A choice 
    // of sixteen colors is thus available for every pixel.

    // The sixteen available colors are not fixed.  they are stored in 
    // a Color RAM inside the VDP chip. The Color RAM is organizeed as 
    // 32 6-bit values.  The six bits provide four levels (2 bits) of 
    // red, green, and blue.

    // Note that 32 color values represent twice the addressing 
    // capability of the 4-bit pixels.  Other VDP control bits allow 
    // selection of the 16 value color table from either the first half 
    // or the second half of the Color RAM.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 7

    // COLOR RAM

    // The VDP chip contains a color RAM of 32 6-bit values.  These 
    // values are formatted as "write only" 8-bit bytes:

    // +---+---+----+----+----+----+----+----+
    // | X | X | B1 | B0 | G1 | G0 | R1 | R0 |
    // +---+---+----+----+----+----+----+----+

    // where R1:R0, G1:G0 and B1:B0 define four intensities for red,
    // green, and blue as follows:

    // R,G,B-1  R,G,B-0        Intensity
    // -------  -------        ---------
    //    0        0           Off
    //    0        1           1/3
    //    1        0           2/3
    //    1        1           3/3 (brightest)

    // The color RAM is organized as two banks of 16 colors each. 
    // Colors are selected from either bank with a four bit color code.

    assign c_r_px = f_sms_ch2_to_u8(w_cram_pix_rdata[1:0]);
    assign c_g_px = f_sms_ch2_to_u8(w_cram_pix_rdata[3:2]);
    assign c_b_px = f_sms_ch2_to_u8(w_cram_pix_rdata[5:4]);

    // Gate on i_active_video (not just c_in_sms) so the reg7 border color painted by
    // CRAM_RD_ADDR below reaches the whole active area outside the centered SMS window,
    // not just black.
    assign o_r = i_active_video ? c_r_px : 8'h00;
    assign o_g = i_active_video ? c_g_px : 8'h00;
    assign o_b = i_active_video ? c_b_px : 8'h00;

    //-----------------------------------------------------------------------------------
    // Line counter interrupt
    //-----------------------------------------------------------------------------------
    // VDP REGISTER UPDATES

    // In general, all VDP updates should be done while the TV's video 
    // signal is blanked.  If operations that affect the screen 
    // appearance are not done during screen blanking, the screen will 
    // appear to have "noise" in the picture.

    // Your program can detect horizontal and vertical blanking 
    // intervals using the interrupt system and VDP flag bits. This 
    // capability is discussed in the CPU section.

    // It is not necessary to synchronize VDP initialization with 
    // blanking intervals, since the screen can be blanked prior to the 
    // setup operations, and then turned on when the initialization is complete.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 18

    // _Register 10_

    // R10 controls the Raster Line Interrupt.

    // The TV beam sweeps out horizontal lines (called raster lines) 
    // from left to right, moving from the top to the bottom of the 
    // screen.  The visible picture contains 192 of these raster 
    // lines.

    // At the end of each raster line there is a brief blanking 
    // interval (HBLANK) in which the TV beam is turned off as the beam 
    // retraces from the right side to the left side of the screen. 
    // This HBLANK interval last approximately 10 microseconds.

    // It is desireable to receive an interrupt just after a selected 
    // raster line has been displayed.  For example, you might want to 
    // change a color value after the beam has swept out the top half of 
    // the screen.  In this case you would want to know when the 95th 
    // raster line has completed.

    // R10 allows you to do this.  If you load R10 with 94, a Raster 
    // Line Interrupt Request will be generated every time the 95th 
    // horizontal line finishes it's scan.

    // The value loaded into R10 should be one less than the raster 
    // line you wish to "trigger" the interrupt.

    // The Raster Line Interrupt continues to generate interrupt 
    // requests as the beam sweeps the screen.  The table on the next 
    // page shows the settings of R10 and the raster lines that 
    // generate interrupt requests at HBLANK time:

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 22

    // R10 Value     Interrupt Requests at
    //               these HBLANK times

    //     $C0-$FF   None
    //     $00       1,2,3,4,5,...191
    //     $01       2,4,6,8,10,..190
    //     $02       3,6,9,12,....189
    //     $03       4,8,12,16,...188
    //     (etc)     (etc)

    // There are two special cases:  $FF turns off the interrupt 
    // requests, and $00 gives a Raster Line interrupt request for 
    // every horizontal line.

    // There is a one interrupt delay between loading R10 and having 
    // the value take effect.  For example, if you set R10 for line 
    // 20, and respond to the interrupt by resetting R10 to 150, the 
    // very next Raster Line Interrupt will occur at 20, and all 
    // subsequent ones will occur at 150.

    // Counts each active SMS scanline (one per two VGA lines).
    // Fires o_line_int_n for one pixel clock when counter underflows from 0.
    //
    // Per the documented VDP behavior, the counter is DECREMENTED on every line within
    // active display PLUS the one line immediately after active display ends, and
    // RELOADED (from reg10) on every other border/vblank line -- i.e. reload does not
    // fire just once at the top of vblank, it repeats every line until active display
    // resumes. Getting the one-line-after-active boundary backwards (decrement there
    // instead of reload, or vice versa) shifts exactly when a small reg10 value first
    // underflows, which is the "one interrupt delay" quirk described above.
    //
    // State sketch:
    //
    //   Each c_reload_tick (every border/vblank line except the one right after active):
    //       r_line_cnt <= reg10
    //
    //   Each c_line_tick (active display + the one line right after it):
    //       if r_line_cnt == 0:
    //           r_line_cnt <= reg10
    //           r_line_int <= 1 for this cycle
    //       else:
    //           r_line_cnt <= r_line_cnt - 1
    //
    // Timeline (simplified):
    //   tick:      |    |    |    |    |
    //   counter:   03 -> 02 -> 01 -> 00 -> reload(reg10)
    //   line_int:  0     0     0     1      0

    // The one SMS line immediately after active display ends (still within c_line_tick's
    // decrement window, per spec, even though it's outside c_in_sms_v).
    assign c_line_after_active = (i_v_count >= 11'(SMS_YOFF + SMS_YH)) &&
                                  (i_v_count <  11'(SMS_YOFF + SMS_YH + 2));
    assign c_decrement_window  = c_in_sms_v || c_line_after_active;
    assign c_reload_window     = !c_in_sms_v && !c_line_after_active;

    // Trigger once per SMS scanline at h_count==1 (second VGA pixel) on even VGA lines
    assign c_line_tick   = (i_h_count == 11'd1) && c_decrement_window && (i_v_count[0] == 1'b0);
    assign c_reload_tick = (i_h_count == 11'd1) && c_reload_window && (i_v_count[0] == 1'b0);
    // c_vblank: unchanged -- still just the single line right after active display ends;
    // VSCROLL_LATCH keys off this exact instant (frame-boundary V-scroll sample), it is
    // no longer used by LINE_COUNTER's reload path (see c_reload_tick above).
    assign c_vblank = (i_v_count >= 11'(SMS_YOFF + SMS_YH)) && (i_h_count == 11'd0);

    // IE1 (reg0 bit 4) gates the line interrupt reaching the CPU; the counter itself
    // keeps running/reloading regardless (matches real hardware -- only the CPU-visible
    // pulse is gated, not the underlying countdown).
    assign o_line_int_n = ~(r_line_int && i_reg0[4]);
    assign o_sprite_ovr = r_sprite_ovr;
    assign o_sprite_col = r_sprite_col;

    assign c_sat_base    = {i_reg5[6:1], 8'b0};    // R5 bits 6-1 are A13-A8 (R5 = $FF: $3F00)
    assign c_sat_xn_base = c_sat_base + 14'd128;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    // NT_FETCH capture state machine.
    // r_vram_fetch_sel tags which payload is expected from the current VRAM
    // read-return cycle (REGISTERED=1 memory).
    //
    //   selector  payload captured
    //   --------  ---------------------------------------------
    //   0x0       name-table low byte   -> r_nt_lo
    //   0x1       name attrs/high       -> tile[8], flip bits, palette
    //   0x3       BG plane 0            -> r_bg_pat0
    //   0x4       BG plane 1            -> r_bg_pat1
    //   0x5       BG plane 2            -> r_bg_pat2
    //   0x6       BG plane 3            -> r_bg_pat3
    //   0x20..    sprite preload plane bytes for cached sprite slots
    //
    // Timing relationship:
    //   cycle N:   c_vram_fetch_sel_req selects next address
    //   cycle N+1: w_vram_render_rdata returns; decoded by r_vram_fetch_sel
    //
    //   req:   [N] [N+1] [N+2] ...
    //   data:      [N] [N+1] ...    (one-cycle delayed)
    //   sel :      [N] [N+1] ...    (registered to align with data)
    always_ff @(posedge i_clk) begin : NT_FETCH
        if (!i_rst_n) begin
            r_vram_fetch_sel <= 6'h00;
            r_nt_lo <= 8'h00;
            r_bg_tile_num <= 9'h000;
            r_bg_hf <= 1'b0;
            r_bg_col <= 5'd0;
            for (int b = 0; b < 2; b++) begin
                r_bgb_pat[b] <= 32'h0; r_bgb_hf[b] <= 1'b0; r_bgb_pal[b] <= 1'b0; r_bgb_col[b] <= 5'd0;
            end
            r_bg_py <= 3'b000;
            r_bg_pal <= 1'b0;
            r_bg_pat0 <= 8'h00;
            r_bg_pat1 <= 8'h00;
            r_bg_pat2 <= 8'h00;
            r_bg_pat3 <= 8'h00;
            r_spr_pat0[0] <= 8'h00;
            r_spr_pat0[1] <= 8'h00;
            r_spr_pat0[2] <= 8'h00;
            r_spr_pat0[3] <= 8'h00;
            r_spr_pat0[4] <= 8'h00;
            r_spr_pat0[5] <= 8'h00;
            r_spr_pat0[6] <= 8'h00;
            r_spr_pat0[7] <= 8'h00;
            r_spr_pat1[0] <= 8'h00;
            r_spr_pat1[1] <= 8'h00;
            r_spr_pat1[2] <= 8'h00;
            r_spr_pat1[3] <= 8'h00;
            r_spr_pat1[4] <= 8'h00;
            r_spr_pat1[5] <= 8'h00;
            r_spr_pat1[6] <= 8'h00;
            r_spr_pat1[7] <= 8'h00;
            r_spr_pat2[0] <= 8'h00;
            r_spr_pat2[1] <= 8'h00;
            r_spr_pat2[2] <= 8'h00;
            r_spr_pat2[3] <= 8'h00;
            r_spr_pat2[4] <= 8'h00;
            r_spr_pat2[5] <= 8'h00;
            r_spr_pat2[6] <= 8'h00;
            r_spr_pat2[7] <= 8'h00;
            r_spr_pat3[0] <= 8'h00;
            r_spr_pat3[1] <= 8'h00;
            r_spr_pat3[2] <= 8'h00;
            r_spr_pat3[3] <= 8'h00;
            r_spr_pat3[4] <= 8'h00;
            r_spr_pat3[5] <= 8'h00;
            r_spr_pat3[6] <= 8'h00;
            r_spr_pat3[7] <= 8'h00;
        end else if (c_bg_fetch_win || c_preload_sprite_line) begin
            if ((r_vram_fetch_sel >= 6'd32) && (r_vram_fetch_sel <= 6'd63)) begin
                case (r_vram_fetch_sel[1:0])
                    2'd0: r_spr_pat0[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    2'd1: r_spr_pat1[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    2'd2: r_spr_pat2[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    default: r_spr_pat3[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                endcase
            end else begin
                case (r_vram_fetch_sel)
                    6'd0: r_nt_lo <= w_vram_render_rdata;
                    6'd1: begin
                        r_bg_tile_num <= {w_vram_render_rdata[0], r_nt_lo};
                        r_bg_hf <= w_vram_render_rdata[1];
                        r_bg_col <= c_tile_col;
                        r_bg_py <= w_vram_render_rdata[2] ? (3'd7 - c_bit_y) : c_bit_y;
                        r_bg_pal <= w_vram_render_rdata[3];
                    end
                    6'd3: r_bg_pat0 <= w_vram_render_rdata;
                    6'd4: r_bg_pat1 <= w_vram_render_rdata;
                    6'd5: r_bg_pat2 <= w_vram_render_rdata;
                    6'd6: r_bg_pat3 <= w_vram_render_rdata;
                    default: begin
                    end
                endcase
            end

            // Each window start retires the oldest tile and takes the one fetched in the
            // window before (plane 3 lands at h_count[3:0] = 7, well before)
            if (c_bg_fetch_win && (i_h_count[3:0] == 4'h0) && (i_h_count >= 11'(SMS_XOFF - 16))) begin
                r_bgb_pat[0] <= r_bgb_pat[1]; r_bgb_hf[0] <= r_bgb_hf[1];
                r_bgb_pal[0] <= r_bgb_pal[1]; r_bgb_col[0] <= r_bgb_col[1];
                r_bgb_pat[1] <= {r_bg_pat3, r_bg_pat2, r_bg_pat1, r_bg_pat0};
                r_bgb_hf[1]  <= r_bg_hf; r_bgb_pal[1] <= r_bg_pal; r_bgb_col[1] <= r_bg_col;
            end

            r_vram_fetch_sel <= c_vram_fetch_sel_req;
        end
    end : NT_FETCH

    // Sprite evaluation runs in the horizontal blanking (h_count 640..799 with the
    // default 800-clock line) of the VGA line before each new SMS line: 64 clocks
    // from H_SPR_SCAN, done by h_count 784.
    localparam logic [10:0] H_SPR_SCAN = 11'd720;

    assign c_next_v     = i_v_count + 11'd1;
    assign c_next_v_rel = c_next_v - 11'(SMS_YOFF);
    assign c_scan_start = (i_h_count == H_SPR_SCAN) && (c_next_v >= 11'(SMS_YOFF)) &&
                          (c_next_v < 11'(SMS_YOFF + SMS_YH)) && !c_next_v_rel[0];
    assign c_scan_sy    = r_sat_y_shadow[r_scan_idx];

    always_ff @(posedge i_clk) begin : SPRITE_EVAL
        int si;                                  // Loop index for staged-slot clears
        if (!i_rst_n) begin
            for (si = 0; si < 8; si++) begin
                r_stg_x[si]     <= 8'h00;
                r_stg_tile[si]  <= 8'h00;
                r_stg_row[si]   <= 8'h00;
                r_stg_valid[si] <= 1'b0;
            end
            r_stg_count <= 4'd0;
            r_scan_busy <= 1'b0;
            r_scan_idx  <= 6'd0;
            r_scan_y    <= 8'h00;
        end
        else if (c_scan_start) begin
            for (si = 0; si < 8; si++) begin
                r_stg_x[si]     <= 8'h00;
                r_stg_tile[si]  <= 8'h00;
                r_stg_row[si]   <= 8'h00;
                r_stg_valid[si] <= 1'b0;
            end
            r_stg_count <= 4'd0;
            r_scan_busy <= 1'b1;
            r_scan_idx  <= 6'd0;
            r_scan_y    <= c_next_v_rel[8:1];
        end
        else if (r_scan_busy) begin
            if (c_scan_sy == 8'hD0) begin       // end of the sprite list
                r_scan_busy <= 1'b0;
            end
            else begin
                if (f_act(c_scan_sy, r_scan_y, c_spr_h)) begin
                    if (r_stg_count < 4'd8) begin
                        r_stg_x[r_stg_count[2:0]]     <= r_sat_x_shadow[r_scan_idx];
                        r_stg_tile[r_stg_count[2:0]]  <= r_sat_n_shadow[r_scan_idx];
                        r_stg_row[r_stg_count[2:0]]   <= r_scan_y - c_scan_sy - 8'd1;
                        r_stg_valid[r_stg_count[2:0]] <= 1'b1;
                    end
                    if (r_stg_count < 4'd9)
                        r_stg_count <= r_stg_count + 4'd1;
                end
                if (r_scan_idx == 6'd63)
                    r_scan_busy <= 1'b0;
                r_scan_idx <= r_scan_idx + 6'd1;
            end
        end
    end : SPRITE_EVAL

    always_ff @(posedge i_clk) begin : SPRITE_CACHE
        int     si;                              // Loop index for sprite cache/shadow updates
        if (!i_rst_n) begin
            for (si = 0; si < 64; si++) begin
                r_sat_y_shadow[si] <= 8'hD0;
                r_sat_x_shadow[si] <= 8'h00;
                r_sat_n_shadow[si] <= 8'h00;
            end
            for (si = 0; si < 8; si++) begin
                r_spr_x[si] <= 8'h00;
                r_spr_tile[si] <= 8'h00;
                r_spr_row[si] <= 8'h00;
                r_spr_valid[si] <= 1'b0;
            end
            r_prev_sms_y <= 8'hFF;
            r_sprite_ovr <= 1'b0;
        end
        else begin
            if (i_status_clr)
                r_sprite_ovr <= 1'b0;

            if (i_vram_wr) begin
                // The table is 256-byte aligned: Y at base+$00-$3F, X/N pairs at base+$80-$FF.
                // Matched on the high address bits (base + 128 is $4000 at R5 = $FF, which
                // a 14-bit sum wraps to 0)
                if (i_vram_addr[13:6] == {c_sat_base[13:8], 2'b00}) begin
                    r_sat_y_shadow[i_vram_addr[5:0]] <= i_vram_wdata;
                end
                if (i_vram_addr[13:7] == {c_sat_base[13:8], 1'b1}) begin
                    if (!i_vram_addr[0])
                        r_sat_x_shadow[i_vram_addr[6:1]] <= i_vram_wdata;
                    else
                        r_sat_n_shadow[i_vram_addr[6:1]] <= i_vram_wdata;
                end
            end

            r_prev_sms_y <= c_sms_y;
            if (c_new_sms_line) begin
                for (si = 0; si < 8; si = si + 1) begin
                    r_spr_x[si]     <= r_stg_x[si];
                    r_spr_tile[si]  <= r_stg_tile[si];
                    r_spr_row[si]   <= r_stg_row[si];
                    r_spr_valid[si] <= r_stg_valid[si];
                end
                if (r_stg_count > 4'd8)
                    r_sprite_ovr <= 1'b1;
            end
        end
    end : SPRITE_CACHE

    always_ff @(posedge i_clk) begin : SPRITE_STATUS
        if (!i_rst_n) begin
            r_sprite_col <= 1'b0;
        end else begin
            if (i_status_clr)
                r_sprite_col <= 1'b0;
            else if (c_in_sms && (c_spr_cover_count > 4'd1))
                r_sprite_col <= 1'b1;
        end
    end : SPRITE_STATUS

    // Samples reg8 once per SMS scanline on c_new_sms_line (the same pulse SPRITE_CACHE
    // uses), which lands during the sprite-preload window well before that line's first
    // visible pixel -- so a CPU write mid-line only ever affects the *next* line's scroll,
    // matching real hardware instead of tearing the line currently being drawn.
    always_ff @(posedge i_clk) begin : HSCROLL_LATCH
        if (!i_rst_n)
            r_hscroll_latched <= 8'h00;
        else if (c_new_sms_line)
            r_hscroll_latched <= i_reg8;
    end : HSCROLL_LATCH

    // Samples reg9 once per frame on c_vblank (the same signal LINE_COUNTER's reload path
    // keys off), so a mid-frame reg9 write only ever takes effect starting next frame.
    always_ff @(posedge i_clk) begin : VSCROLL_LATCH
        if (!i_rst_n)
            r_vscroll_latched <= 8'h00;
        else if (c_vblank)
            r_vscroll_latched <= i_reg9;
    end : VSCROLL_LATCH

    always_ff @(posedge i_clk) begin : CRAM_RD_ADDR
        if (!i_rst_n)
            r_cram_rd_addr <= 5'd0;
        else
            r_cram_rd_addr <= (c_in_sms && !c_lcb_active) ? c_final_cram : c_border_cram;
    end : CRAM_RD_ADDR

    //      Line counter interrupt (P4):
    //        - Counter reloaded from reg10 every border/vblank line except the one right
    //          after active display (c_reload_tick)
    //        - Decrements each active SMS scanline plus that one line right after
    //          (c_line_tick); fires o_line_int_n on underflow
    always_ff @(posedge i_clk) begin : LINE_COUNTER
        if (!i_rst_n) begin
            r_line_cnt <= 8'hFF;
            r_line_int <= 1'b0;
        end
        else begin
            r_line_int <= 1'b0;
            if (c_reload_tick) begin
                r_line_cnt <= i_reg10;
            end
            else if (c_line_tick) begin
                if (r_line_cnt == 8'd0) begin
                    r_line_cnt <= i_reg10;
                    r_line_int <= 1'b1;
                end
                else begin
                    r_line_cnt <= r_line_cnt - 8'd1;
                end
            end
        end
    end : LINE_COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // VIDEO RAM ORGANIZATION
    // The 16 Kilobyte Video RAM is divided into three sections:

    // 1.  A 1792 byte screen map.  This map determines the placement 
    // of character cells (sometimes known as "tiles") on the 
    // background screen's 32 by 24 grid.

    // 2.  A 256 byte sprite attribute table.  This table sets the X-Y 
    // coordinates and character number of up to 64 moveable objects, or 
    // sprites.

    // 3.  A 14,336 byte character generator.  These are 8 by 8 pixel 
    // character patterns for the background, and/or 8(h) by 8(v) or 
    // 8(h) by 16(v) pixel character patterns for the sprites.

    // The placement of the three Video RAM sections is controlled by
    // registers in the VDP.  As we'll see, you have some choice over
    // where they appear in the 16K Video RAM memory map.
    //
    // Sega Mk3 Hardware Reference Manual (Rev1) Page 6

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 17

    // Color RAM Address      Color Number
    // -----------------------------------
    //      00000  ($00)      Bank1, Color 0   [Note: Background
    //      00001  ($01)      Bank1, Color 1    colors can be 
    //      00010  ($02)      Bank1, Color 2    taken from either
    //      00011  ($03)      Bank1, Color 3    the first group
    //      00100  ($04)      Bank1, Color 4    of sixteen or the 
    //      00101  ($05)      Bank1, Color 5    second group of
    //      00110  ($06)      Bank1, Color 6    sixteen colors]
    //      00111  ($07)      Bank1, Color 7
    //      01000  ($08)      Bank1, Color 8
    //      01001  ($09)      Bank1, Color 9
    //      01010  ($0A)      Bank1, Color 10
    //      01011  ($0B)      Bank1, Color 11
    //      01100  ($0C)      Bank1, Color 12
    //      01101  ($0D)      Bank1, Color 13
    //      01110  ($0E)      Bank1, Color 14
    //      01111  ($0F)      Bank1, Color 15

    //      10000  ($10)      Bank2, Color 0   [Note: Border colors
    //      10001  ($11)      Bank2, Color 1    and sprite colors
    //      10010  ($12)      Bank2, Color 2    are taken from
    //      10011  ($13)      Bank2, Color 3    this second group
    //      10100  ($14)      Bank2, Color 4    of sixteen colors]
    //      10101  ($15)      Bank2, Color 5
    //      10110  ($16)      Bank2, Color 6
    //      10111  ($17)      Bank2, Color 7
    //      11000  ($18)      Bank2, Color 8
    //      11001  ($19)      Bank2, Color 9
    //      11010  ($1A)      Bank2, Color 10
    //      11011  ($1B)      Bank2, Color 11
    //      11100  ($1C)      Bank2, Color 12
    //      11101  ($1D)      Bank2, Color 13
    //      11110  ($1E)      Bank2, Color 14
    //      11111  ($1F)      Bank2, Color 15

    // VDP REGISTER DESCRIPTION

    // _Register 3_

    // R3 should always be set to $FF.

    // _Register 4_

    // R4 should always be set to $FF.

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 20

    // _Register 7_

    // R7 sets the border color.  The border color is taken from the 
    // _second_ bank of colors in VDP Color RAM.

    //     +---+---+---+---+----+----+----+----+
    // R7: | 1 | 1 | 1 | 1 | C3 | C2 | C1 | C0 |
    //     +---+---+---+---+----+----+----+----+

    // Sega Mk3 Hardware Reference Manual (Rev1) Page 23
    // 16 Kilobytes of RAM are dedicated to the video system. This RAM (called the video 
    // RAM) is attached directly to the VDP chip, and does not appear in the Z80 memory 
    // space.  The Z80 reads and writes the Video RAM through VDP registers.
    //
    // Memory interface summary:
    //
    //                ┌────────────────────────────────┐
    // CPU interface  │ VRAM Port A                    │
    // i_vram_* ─────►┤ write/read for host accesses   │
    //                └────────────╥───────────────────┘
    //                             ║
    //                             ║ shared memory array
    //                             ║
    //                ┌────────────╨───────────────────┐
    // Render path    │ VRAM Port B                    │
    // scheduler ────►┤ read-only fetch for BG/SPR     │
    //                └────────────────────────────────┘
    //
    // CRAM follows the same concept:
    //   - Port A: CPU writes palette entries
    //   - Port B: renderer reads selected palette entry per pixel
    sms_vram u_vram                               //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A (CPU write)                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] Clock input
        .i_cpu_addr         ( c_vram_cpu_addr   ), // [14] Address input
        .i_cpu_write        ( i_vram_wr         ), // [ 1] Write enable input
        .i_cpu_wdata        ( i_vram_wdata      ), // [ 8] Write data input
        .o_cpu_rdata        ( w_vram_cpu_rdata_i), // [ 8] Read data output
        //-----------------------------------------//------------------------------------
        // Port B (VDP read)                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_render_addr      ( c_vram_render_addr), // [14] Address input
        .o_render_rdata     ( w_vram_render_rdata));// [ 8] Read data output

    sms_ram_dp
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              //  Descriptions
        //-----------------------------------------//------------------------------------
        .DATA_W             ( 8                 ), // Data width in bits
        .ADDR_W             ( 5                 ), // Address width in bits
        .DEPTH              ( 32                ), // Number of elements in memory
        .MEM_INIT_FILE      ( CRAM_INIT_FILE    )) // Optional simulation-only init file
    u_cram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A (CPU write)                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] Clock input
        .i_we_a             ( i_cram_wr         ), // [ 1] Write enable
        .i_addr_a           ( i_cram_addr       ), // [ 5] Write address
        .i_wdata_a          ( i_cram_wdata      ), // [ 8] Write data
        .o_rdata_a          ( w_cram_cpu_rdata_unused ), // [ 8] Read data (unused)
        //-----------------------------------------//------------------------------------
        // Port B (VDP read)                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_we_b             ( 1'b0              ), // [ 1] Write enable
        .i_addr_b           ( r_cram_rd_addr    ), // [ 5] Read address
        .i_wdata_b          ( 8'h00             ), // [ 8] Write data (unused)
        .o_rdata_b          ( w_cram_pix_rdata) ); // [ 8] Read data

endmodule : sms_vdp_render
`default_nettype wire
