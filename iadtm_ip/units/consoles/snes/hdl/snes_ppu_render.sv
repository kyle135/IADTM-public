//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_ppu_render.sv
//  Module:      snes_ppu_render
//  Description:
//      PPU line renderer. On line V, once H-blank HDMA has finished (H = 8), it draws display
//      line V: the backgrounds into tile-wide line buffers, the sprites into a pixel
//      line buffer, then one pass over the 256 columns for mosaic, windows, priority, CGRAM and
//      color math into a final buffer, which it outputs during line V + 1 (H = 22..277).
//      Registers are latched at H = 8 for the whole line, and CGRAM writes that arrive during
//      the column pass wait in a FIFO. So an H-blank write takes effect on the next line, whole,
//      and a write in the middle of a line waits for the next one.
//      Backgrounds read one VRAM word per clock. If the sprites are still drawing at H = 274
//      the rest are dropped so the column pass can finish, and o_overrun sticks: this takes
//      sprites arranged to waste time; the crowded test scenes need about 1,290 of 1,332 clocks.
//      Interlace: with SETINI bit 0, modes 5 and 6 draw every second background row, by field;
//      with bit 1, sprites are half as tall on the same basis. Not modelled: the 8 pixel fetch
//      order of the real chip, and the external sync of SETINI.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_ppu_render
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Timing                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [8:0]    i_h,                  // Dot counter
    input  wire  [8:0]    i_v,                  // Line counter
    input  wire           i_dot_tick,           // One dot elapsed
    input  wire           i_field,              // Interlace field
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [415:0]  i_regs,               // Bytes written to $2100-$2133
    input  wire  [39:0]   i_bg_hofs,            // BG1-4 horizontal scroll
    input  wire  [39:0]   i_bg_vofs,            // BG1-4 vertical scroll
    input  wire  [15:0]   i_m7a,                // Mode 7 matrix A
    input  wire  [15:0]   i_m7b,                // Mode 7 matrix B
    input  wire  [15:0]   i_m7c,                // Mode 7 matrix C
    input  wire  [15:0]   i_m7d,                // Mode 7 matrix D
    input  wire  [12:0]   i_m7x,                // Mode 7 center X
    input  wire  [12:0]   i_m7y,                // Mode 7 center Y
    input  wire  [12:0]   i_m7hofs,             // Mode 7 horizontal scroll
    input  wire  [12:0]   i_m7vofs,             // Mode 7 vertical scroll
    input  wire  [14:0]   i_fixed,              // COLDATA fixed color
    input  wire  [6:0]    i_first_sprite,       // Highest-priority sprite
    //------------------------------------------//---------------------------------------
    // CGRAM writes, mirrored here                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cg_wr,              // CGRAM write
    input  wire  [7:0]    i_cg_adr,             // CGRAM word address
    input  wire  [14:0]   i_cg_wdat,            // CGRAM write data
    //------------------------------------------//---------------------------------------
    // VRAM and OAM, valid while o_mem_busy     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_busy,           // This block owns the memory read ports
    output logic [14:0]   o_vram_lo_adr,        // VRAM low-byte read address
    output logic [14:0]   o_vram_hi_adr,        // VRAM high-byte read address
    input  wire  [7:0]    i_vram_lo,            // VRAM low byte, one clock later
    input  wire  [7:0]    i_vram_hi,            // VRAM high byte, one clock later
    output logic [7:0]    o_oam_lo_adr,         // OAM word read address
    output logic [4:0]    o_oam_hi_adr,         // OAM high-table read address
    input  wire  [15:0]   i_oam_lo,             // OAM word, one clock later
    input  wire  [7:0]    i_oam_hi,             // OAM high-table byte, one clock later
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_time_over,          // More than 34 sprite tiles on a line
    output logic          o_range_over,         // More than 32 sprites on a line
    output logic          o_overrun,            // A line did not finish in time (sticky)
    //------------------------------------------//---------------------------------------
    // Video                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_valid,          // One pulse per visible dot
    output logic [7:0]    o_x,                  // Column
    output logic [7:0]    o_y,                  // Display line (1 is the first)
    output logic [14:0]   o_main,               // Pixel {B,G,R}, after brightness
    output logic [14:0]   o_sub                 // Earlier half-pixel in 512-wide modes, else o_main
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Byte numbers of the registers in r_l_regs
    localparam int R_INIDISP = 'h00;
    localparam int R_OBJSEL  = 'h01;
    localparam int R_BGMODE  = 'h05;
    localparam int R_MOSAIC  = 'h06;
    localparam int R_BG1SC   = 'h07;
    localparam int R_BG12NBA = 'h0B;
    localparam int R_M7SEL   = 'h1A;
    localparam int R_W12SEL  = 'h23;
    localparam int R_W34SEL  = 'h24;
    localparam int R_WOBJSEL = 'h25;
    localparam int R_WH0     = 'h26;
    localparam int R_WH1     = 'h27;
    localparam int R_WH2     = 'h28;
    localparam int R_WH3     = 'h29;
    localparam int R_WBGLOG  = 'h2A;
    localparam int R_WOBJLOG = 'h2B;
    localparam int R_TM      = 'h2C;
    localparam int R_TS      = 'h2D;
    localparam int R_TMW     = 'h2E;
    localparam int R_TSW     = 'h2F;
    localparam int R_CGWSEL  = 'h30;
    localparam int R_CGADSUB = 'h31;
    localparam int R_SETINI  = 'h33;
    localparam int SETINI_BG_INTERLACE  = 0;
    localparam int SETINI_OBJ_INTERLACE = 1;
    // Screen
    localparam logic [8:0] H_FIRST = 9'd22;     // First visible dot
    localparam logic [8:0] H_LAST  = 9'd277;    // Last visible dot
    localparam logic [8:0] H_DRAW  = 9'd8;      // Drawing starts; H-blank HDMA is over
    localparam logic [8:0] H_DEADLINE = 9'd274; // Latest start of the column pass
    localparam logic [7:0] X_LAST  = 8'd255;
    localparam int         BG_TILES       = 33; // Tile columns to cover 256 pixels and a scroll
    localparam int         BG_TILES_HIRES = 66;
    localparam int         OBJ_ITEMS      = 32;
    localparam int         CG_FIFO_DEPTH  = 32;
    localparam int         OBJ_TILES      = 34;
    localparam logic [7:0] OBJ_LAST       = 8'd127;
    // Color bit depth of a layer
    localparam logic [1:0] BPP_NONE = 2'd0;
    localparam logic [1:0] BPP_2    = 2'd1;
    localparam logic [1:0] BPP_4    = 2'd2;
    localparam logic [1:0] BPP_8    = 2'd3;
    // Winner of a pixel
    localparam logic [2:0] LAYER_OBJ  = 3'd4;
    localparam logic [2:0] LAYER_BACK = 3'd5;

    // Renderer states
    typedef enum logic [3:0] {
        S_IDLE      = 4'd0,
        S_BG_LAYER  = 4'd1,
        S_BG_TILE   = 4'd2,
        S_BG_FLUSH  = 4'd3,
        S_M7_SETUP  = 4'd4,
        S_M7_RUN    = 4'd5,
        S_OBJ_EVAL  = 4'd6,
        S_OBJ_ITEM  = 4'd7,
        S_OBJ_TILE  = 4'd8,
        S_OBJ_DRAW  = 4'd9,
        S_COMPOSE   = 4'd10
    } state_t;

    // Reads of one background tile, in order
    typedef enum logic [2:0] {
        U_OPTH = 3'd0,
        U_OPTV = 3'd1,
        U_MAP  = 3'd2,
        U_C0   = 3'd3,
        U_C1   = 3'd4,
        U_C2   = 3'd5,
        U_C3   = 3'd6,
        U_NONE = 3'd7
    } bg_read_t;

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check" *) logic [14:0] r_cg_main [0:255];
    (* ramstyle = "M9K, no_rw_check" *) logic [14:0] r_cg_sub [0:255];
    logic [14:0] r_cg_main_q;
    logic [14:0] r_cg_sub_q;
    state_t      r_state;
    logic [8:0]  r_v_q;                         // i_v delayed, for the line start
    logic [8:0]  r_h_q;                         // i_h delayed, for the drawing start
    logic        r_line_ok;                     // This line is drawn at all
    // Registers for the line being drawn, latched as it starts
    logic [415:0] r_l_regs;
    logic [39:0] r_l_hofs;
    logic [39:0] r_l_vofs;
    logic [15:0] r_l_m7a;
    logic [15:0] r_l_m7b;
    logic [15:0] r_l_m7c;
    logic [15:0] r_l_m7d;
    logic [12:0] r_l_m7x;
    logic [12:0] r_l_m7y;
    logic [12:0] r_l_m7hofs;
    logic [12:0] r_l_m7vofs;
    logic [14:0] r_l_fixed;
    logic [6:0]  r_l_first;
    // CGRAM writes waiting for the column pass to end
    logic [22:0] r_cg_fifo [0:CG_FIFO_DEPTH-1];
    logic [5:0]  r_cg_wp;
    logic [5:0]  r_cg_rp;
    logic        r_bank;                        // Final buffer being written
    logic        r_out_line;                    // The line just drawn is displayed next
    logic [7:0]  r_y;                           // Display line of r_out_line
    logic [8:0]  r_line;                        // Line being drawn
    logic        r_draw;                        // This line is visible and not blanked
    logic [4:0]  r_mos_vcnt;                    // Mosaic line counter
    // Background fetch
    logic [1:0]  r_bg;                          // Layer
    logic [6:0]  r_tile;                        // Next tile column
    logic [6:0]  r_tile_wr;                     // Tile the capture stage belongs to
    bg_read_t    r_read;                        // Read being presented
    bg_read_t    r_cap;                         // Read arriving now
    logic [15:0] r_opt_h;
    logic [15:0] r_opt_v;
    logic [15:0] r_map;
    logic [15:0] r_c0;
    logic [15:0] r_c1;
    logic [15:0] r_c2;
    logic [2:0]  r_vfine;                       // Tile row
    logic        r_hbit3;                       // Scroll bit 3, for 16-wide tiles
    logic        r_vbit3;
    // Mode 7
    logic [3:0]  r_m7_u;
    logic [31:0] r_m7_x;
    logic [31:0] r_m7_y;
    logic [8:0]  r_m7_col;                      // Column presented; 256 ends the reads
    logic [5:0]  r_m7_pal_q1;
    logic        r_m7_oob_q1;
    logic        r_m7_oob_q2;
    logic        r_m7_v1;                       // Valid through the read pipeline
    logic        r_m7_v2;
    logic [7:0]  r_m7_px_col;                   // Column arriving
    logic [95:12] r_m7_word1;                   // Pixels of the tile so far
    logic [95:12] r_m7_word2;
    // Sprites
    logic [7:0]  r_obj_i;                       // Evaluation count
    logic        r_obj_eval_v;                  // A sprite's data arrives now
    logic [6:0]  r_obj_cur;                     // Sprite arriving
    logic [5:0]  r_obj_count;                   // Sprites on the line, up to 33
    logic [6:0]  r_obj_item [0:OBJ_ITEMS-1];
    logic [5:0]  r_obj_next;                    // Items left
    logic [2:0]  r_obj_u;
    logic [8:0]  r_obj_x;
    logic [7:0]  r_obj_ry;                      // Row within the sprite, after flip
    logic [7:0]  r_obj_chr;
    logic        r_obj_name;
    logic        r_obj_hflip;
    logic [1:0]  r_obj_pri;
    logic [2:0]  r_obj_pal;
    logic        r_obj_large;
    logic [3:0]  r_obj_tx;
    logic [5:0]  r_obj_tiles;                   // Tiles fetched on the line
    logic [15:0] r_obj_p01;
    logic [15:0] r_obj_p23;
    logic [3:0]  r_obj_px;                      // Pixel of the tile being drawn
    logic [8:0]  r_obj_sx;                      // Screen X of the tile
    logic [7:0]  r_compose_x;                   // Column read now
    logic [8:0]  r_compose_n;                   // Columns still to present
    // Compose stage B (buffers read)
    logic        r_b_valid;
    logic [7:0]  r_b_x;
    logic [2:0]  r_b_sel_b [0:3];
    logic [2:0]  r_b_sel_a [0:1];
    logic [4:0]  r_mos_cnt;
    logic [11:0] r_mos_px [0:3];
    // Compose stage C (CGRAM read)
    logic        r_c_valid;
    logic [7:0]  r_c_x;
    logic [2:0]  r_c_m_layer;
    logic [2:0]  r_c_s_layer;
    logic [7:0]  r_c_m_pal;
    logic [7:0]  r_c_s_pal;
    logic [2:0]  r_c_m_grp;
    logic [2:0]  r_c_s_grp;
    logic        r_c_m_en;                      // Above color window
    logic        r_c_s_en;                      // Below color window
    // Color math state carried from column to column
    logic [14:0] r_above_color;
    logic        r_above_en;
    logic        r_below_en;
    logic        r_blend;
    logic        r_halve;

    // Combinational signals
    logic [14:0] c_vram_lo;
    logic [14:0] c_vram_hi;
    logic [7:0]  c_oam_lo;
    logic [4:0]  c_oam_hi;
    logic [1:0]  c_bpp [0:3];
    logic [3:0]  c_rank [0:3][0:1];             // Priority of a layer's pixel, by its bit
    logic [3:0]  c_rank_obj [0:3];
    logic [5:0]  c_sc [0:3];
    logic [1:0]  c_sc_size [0:3];
    logic [3:0]  c_nba [0:3];
    bg_read_t    c_next_read;
    // verilator lint_off UNUSEDSIGNAL
    logic [15:0] c_hoffset;                     // Scrolled position: only some bits select
    logic [15:0] c_voffset;
    // verilator lint_on UNUSEDSIGNAL
    logic [14:0] c_map_adr;
    logic [14:0] c_opt_adr;
    logic [14:0] c_chr_adr;
    logic [15:14] c_map_flip;                   // Flip bits of the tile being fetched
    logic [9:0]  c_map_chr;                     // Character number of that tile
    logic [10:0] c_chr_num;
    logic [95:0] c_tile_word;
    logic [7:0]  c_tile_color;
    logic [7:0]  c_tile_pal;
    logic [31:0] c_m7_mul;
    logic signed [15:0] c_m7_mul_a;
    logic signed [15:0] c_m7_mul_b;
    logic [6:0]  c_obj_w;                       // Size of the item being looked at
    logic [6:0]  c_obj_h;
    logic [6:0]  c_eval_w;
    logic [6:0]  c_eval_h;
    logic [14:0] c_obj_adr;
    logic [11:0] c_b_px_b [0:3];
    logic [11:0] c_b_px_a [0:3];
    logic [11:0] c_px_b [0:3];
    logic [11:0] c_px_a [0:3];
    logic [3:0]  c_win_bg;                      // Layer window hit
    logic        c_win_obj;
    logic        c_win_col;
    logic [2:0]  c_m_layer;
    logic [2:0]  c_s_layer;
    logic [7:0]  c_m_pal;
    logic [7:0]  c_s_pal;
    logic [2:0]  c_m_grp;
    logic [2:0]  c_s_grp;
    logic [3:0]  c_m_rank;
    logic [3:0]  c_s_rank;
    logic [14:0] c_m_color;
    logic [14:0] c_s_color;
    logic        c_m_math;
    logic        c_transparent;
    logic        c_blend;
    logic        c_halve;
    logic [14:0] c_above_out;
    logic [14:0] c_below_out;
    logic [3:0]  c_fine [0:3];                  // Scroll within a tile, in buffer pixels

    // Wire / connectivity signals
    wire  [3:0]  w_brightness;
    wire  [2:0]  w_mode;
    wire         w_hires_bg;                    // Modes 5 and 6
    wire         w_hires;                       // Any 512-wide output
    wire         w_opt;                         // Offset-per-tile modes
    wire  [9:0]  w_hofs [0:3];
    wire  [9:0]  w_vofs [0:3];
    wire  [4:0]  w_mos_size;
    wire  [8:0]  w_mos_voffset;
    wire  [8:0]  w_vpixel;
    wire         w_bg_interlace;                // Modes 5 and 6 draw every second row
    wire         w_obj_interlace;               // Sprites are half as tall
    wire  [6:0]  w_eval_lines;                  // Lines the sprite covers on screen
    logic [7:0]  c_obj_flip_ry;                 // Sprite row after a vertical flip
    wire         w_line_start;
    wire         w_draw_start;                  // Drawing starts now
    wire  [4:0]  w_mos_size_now;                // MOSAIC as it stands at the line start
    wire         w_mos_any_now;
    wire  [8:0]  w_vdisp_now;
    wire         w_force_blank_now;             // Blanking takes effect at once
    wire         w_cg_pop;
    wire  [22:0] w_cg_head;
    wire         w_tile8;                       // Current layer's tile is 8 pixels tall
    wire  [6:0]  w_col;                         // Tile column, on 8-dot steps
    wire         w_opt_two;                     // Two offset rows
    wire  [95:0] w_bg_wdat;
    wire  [95:0] w_bg2_wdat;
    wire  [3:0]  w_bg_wr;
    wire  [6:0]  w_bg_wadr;
    wire  [95:0] w_buf_b [0:3];
    wire  [95:0] w_buf_a [0:1];
    wire  [8:0]  w_obj_q;
    wire         w_obj_wr;
    wire  [7:0]  w_obj_wadr;
    wire  [8:0]  w_obj_wdat;
    wire         w_win1;
    wire         w_win2;
    wire         w_direct;                      // Direct color applies to BG1
    wire  [29:0] w_out_q [0:1];
    wire  [29:0] w_out_wdat;
    wire         w_out_wr;
    wire         w_compose_read;
    wire  [8:0]  w_comp_pb;
    wire  [8:0]  w_comp_pa;
    wire  [7:0]  w_obj_ty;                      // Line sprites are tested against
    wire  [7:0]  w_eval_y;
    wire  [8:0]  w_eval_x;
    wire         w_eval_large;
    wire         w_eval_hit;
    wire  [7:0]  w_obj_dy;
    wire  [8:0]  w_tile_sx;
    wire         w_tile_off;
    wire  [3:0]  w_tile_cols;
    wire  [3:0]  w_obj_color;
    wire  [3:0]  w_obj_bit;
    wire  [8:0]  w_obj_draw_x;
    wire  [3:0]  w_mosaic_bg;
    wire  [7:0]  w_m7_pal;
    wire  [11:0] c_m7_pix1;
    wire  [11:0] c_m7_pix2;
    wire         w_m7_word_wr;

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_brightness  = r_l_regs[8*R_INIDISP +: 4];
    assign w_mode        = r_l_regs[8*R_BGMODE +: 3];
    assign w_hires_bg    = (w_mode == 3'd5) || (w_mode == 3'd6);
    assign w_hires       = w_hires_bg || r_l_regs[8*R_SETINI + 3];
    assign w_opt         = (w_mode == 3'd2) || (w_mode == 3'd4) || (w_mode == 3'd6);
    assign w_mos_size    = {1'b0, r_l_regs[8*R_MOSAIC + 4 +: 4]} + 5'd1;
    assign w_mosaic_bg   = r_l_regs[8*R_MOSAIC +: 4];
    assign w_mos_voffset = {4'd0, w_mos_size - r_mos_vcnt};
    assign w_line_start  = (i_v != r_v_q);
    assign w_draw_start  = (i_h == H_DRAW) && (r_h_q != H_DRAW);
    assign w_mos_size_now = {1'b0, i_regs[8*R_MOSAIC + 4 +: 4]} + 5'd1;
    assign w_mos_any_now = |i_regs[8*R_MOSAIC +: 4];
    assign w_vdisp_now   = i_regs[8*R_SETINI + 2] ? 9'd240 : 9'd225;
    assign w_force_blank_now = i_regs[8*R_INIDISP + 7];
    assign w_cg_head     = r_cg_fifo[r_cg_rp[4:0]];
    assign w_cg_pop      = (r_cg_wp != r_cg_rp) && (r_state != S_COMPOSE) && !r_b_valid && !r_c_valid;
    assign w_win1        = ({1'b0, r_b_x} >= {1'b0, r_l_regs[8*R_WH0 +: 8]})
                           && (r_b_x <= r_l_regs[8*R_WH1 +: 8]);
    assign w_win2        = ({1'b0, r_b_x} >= {1'b0, r_l_regs[8*R_WH2 +: 8]})
                           && (r_b_x <= r_l_regs[8*R_WH3 +: 8]);
    assign w_direct      = r_l_regs[8*R_CGWSEL] && ((w_mode == 3'd3) || (w_mode == 3'd4)
                                                  || (w_mode == 3'd7));
    assign o_mem_busy    = (r_state != S_IDLE) && (r_state != S_COMPOSE) && r_draw;
    assign o_vram_lo_adr = c_vram_lo;
    assign o_vram_hi_adr = c_vram_hi;
    assign o_oam_lo_adr  = c_oam_lo;
    assign o_oam_hi_adr  = c_oam_hi;

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi++) begin : GEN_LAYER_FIELDS
            assign w_hofs[gi]    = r_l_hofs[10*gi +: 10];
            assign w_vofs[gi]    = r_l_vofs[10*gi +: 10];
            assign c_sc[gi]      = r_l_regs[8*(R_BG1SC + gi) + 2 +: 6];
            assign c_sc_size[gi] = r_l_regs[8*(R_BG1SC + gi) +: 2];
            assign c_nba[gi]     = r_l_regs[8*(R_BG12NBA + gi/2) + 4*(gi%2) +: 4];
        end : GEN_LAYER_FIELDS
    endgenerate

    // Layer depths and priorities by mode: higher wins, 0 is never used by a pixel.
    always_comb begin : MODE_TABLE
        c_bpp[0] = BPP_NONE; c_bpp[1] = BPP_NONE; c_bpp[2] = BPP_NONE; c_bpp[3] = BPP_NONE;
        for (int i = 0; i < 4; i++) begin
            c_rank[i][0] = 4'd0;
            c_rank[i][1] = 4'd0;
            c_rank_obj[i] = 4'd0;
        end
        case (w_mode)
            3'd0: begin
                c_bpp[0] = BPP_2; c_bpp[1] = BPP_2; c_bpp[2] = BPP_2; c_bpp[3] = BPP_2;
                c_rank[0][0] = 4'd8; c_rank[0][1] = 4'd11;
                c_rank[1][0] = 4'd7; c_rank[1][1] = 4'd10;
                c_rank[2][0] = 4'd2; c_rank[2][1] = 4'd5;
                c_rank[3][0] = 4'd1; c_rank[3][1] = 4'd4;
                c_rank_obj[0] = 4'd3; c_rank_obj[1] = 4'd6;
                c_rank_obj[2] = 4'd9; c_rank_obj[3] = 4'd12;
            end
            3'd1: begin
                c_bpp[0] = BPP_4; c_bpp[1] = BPP_4; c_bpp[2] = BPP_2;
                if (r_l_regs[8*R_BGMODE + 3]) begin
                    c_rank[0][0] = 4'd5; c_rank[0][1] = 4'd8;
                    c_rank[1][0] = 4'd4; c_rank[1][1] = 4'd7;
                    c_rank[2][0] = 4'd1; c_rank[2][1] = 4'd10;
                    c_rank_obj[0] = 4'd2; c_rank_obj[1] = 4'd3;
                    c_rank_obj[2] = 4'd6; c_rank_obj[3] = 4'd9;
                end
                else begin
                    c_rank[0][0] = 4'd6; c_rank[0][1] = 4'd9;
                    c_rank[1][0] = 4'd5; c_rank[1][1] = 4'd8;
                    c_rank[2][0] = 4'd1; c_rank[2][1] = 4'd3;
                    c_rank_obj[0] = 4'd2; c_rank_obj[1] = 4'd4;
                    c_rank_obj[2] = 4'd7; c_rank_obj[3] = 4'd10;
                end
            end
            3'd2, 3'd3, 3'd4, 3'd5: begin
                case (w_mode)
                    3'd2:    begin c_bpp[0] = BPP_4; c_bpp[1] = BPP_4; end
                    3'd3:    begin c_bpp[0] = BPP_8; c_bpp[1] = BPP_4; end
                    3'd4:    begin c_bpp[0] = BPP_8; c_bpp[1] = BPP_2; end
                    default: begin c_bpp[0] = BPP_4; c_bpp[1] = BPP_2; end
                endcase
                c_rank[0][0] = 4'd3; c_rank[0][1] = 4'd7;
                c_rank[1][0] = 4'd1; c_rank[1][1] = 4'd5;
                c_rank_obj[0] = 4'd2; c_rank_obj[1] = 4'd4;
                c_rank_obj[2] = 4'd6; c_rank_obj[3] = 4'd8;
            end
            3'd6: begin
                c_bpp[0] = BPP_4;
                c_rank[0][0] = 4'd2; c_rank[0][1] = 4'd5;
                c_rank_obj[0] = 4'd1; c_rank_obj[1] = 4'd3;
                c_rank_obj[2] = 4'd4; c_rank_obj[3] = 4'd6;
            end
            default: begin                              // Mode 7: fetched apart from these
                if (r_l_regs[8*R_SETINI + 6]) begin
                    c_rank[0][0] = 4'd3; c_rank[0][1] = 4'd3;
                    c_rank[1][0] = 4'd1; c_rank[1][1] = 4'd5;
                    c_rank_obj[0] = 4'd2; c_rank_obj[1] = 4'd4;
                    c_rank_obj[2] = 4'd6; c_rank_obj[3] = 4'd7;
                end
                else begin
                    c_rank[0][0] = 4'd2; c_rank[0][1] = 4'd2;
                    c_rank_obj[0] = 4'd1; c_rank_obj[1] = 4'd3;
                    c_rank_obj[2] = 4'd4; c_rank_obj[3] = 4'd5;
                end
            end
        endcase
    end : MODE_TABLE

    //-----------------------------------------------------------------------------------
    //  Background addresses
    //-----------------------------------------------------------------------------------
    assign w_tile8    = !r_l_regs[8*R_BGMODE + 4 + int'(r_bg)];
    // In 512-wide modes two half-tile entries share one column of offsets.
    assign w_col      = w_hires_bg ? {1'b0, r_tile[6:1]} : r_tile;
    assign w_opt_two  = (w_mode != 3'd4);
    assign w_bg_interlace  = w_hires_bg && r_l_regs[8*R_SETINI + SETINI_BG_INTERLACE];
    assign w_obj_interlace = r_l_regs[8*R_SETINI + SETINI_OBJ_INTERLACE];
    // Interlace doubles the row, the second field taking the odd ones; mosaic stays on one.
    assign w_vpixel   = (w_bg_interlace ? {r_line[7:0], i_field && !w_mosaic_bg[r_bg]} : r_line)
                        - (w_mosaic_bg[r_bg] ? (w_bg_interlace ? {w_mos_voffset[7:0], 1'b0} : w_mos_voffset)
                                             : 9'd0);

    always_comb begin : BG_ADDRESSES
        logic [15:0] opt_h;
        logic [15:0] opt_v;
        logic        valid_h;
        logic        valid_v;
        logic [15:0] hscroll;
        logic [15:0] hpixel;
        logic [5:0]  htile;
        logic [5:0]  vtile;
        logic [15:0] offset;
        // verilator lint_off UNUSEDSIGNAL
        logic [15:0] ofs_h;
        logic [15:0] ofs_v;
        // verilator lint_on UNUSEDSIGNAL
        logic [5:0]  ot_h;
        logic [5:0]  ot_v;
        logic [15:0] opt_offset;

        // The tile being presented sees offsets through the capture in progress.
        opt_h = (r_cap == U_OPTH) ? {i_vram_hi, i_vram_lo} : r_opt_h;
        opt_v = (r_cap == U_OPTV) ? {i_vram_hi, i_vram_lo} : r_opt_v;

        hpixel  = {6'd0, r_tile, 3'd0};
        hscroll = w_hires_bg ? {5'd0, w_hofs[r_bg], 1'b0} : {6'd0, w_hofs[r_bg]};
        c_hoffset = hpixel + hscroll;
        c_voffset = {7'd0, w_vpixel} + {6'd0, w_vofs[r_bg]};
        valid_h = opt_h[13 + 4'(r_bg)];
        valid_v = opt_v[13 + 4'(r_bg)];
        if (w_opt && (r_bg <= 2'd1)) begin
            if (w_mode == 3'd4) begin
                if (valid_h) begin
                    if (!opt_h[15]) c_hoffset = hpixel + {opt_h[15:3], 3'd0} + {13'd0, hscroll[2:0]};
                    else            c_voffset = {7'd0, w_vpixel} + opt_h;
                end
            end
            else begin
                if (valid_h) c_hoffset = hpixel + {opt_h[15:3], 3'd0} + {13'd0, hscroll[2:0]};
                if (valid_v) c_voffset = {7'd0, w_vpixel} + opt_v;
            end
        end

        // Tilemap entry
        htile = (w_hires_bg || !w_tile8) ? c_hoffset[9:4] : c_hoffset[8:3];
        vtile = w_tile8 ? c_voffset[8:3] : c_voffset[9:4];
        offset = {6'd0, vtile[4:0], htile[4:0]};
        if (htile[5] && c_sc_size[r_bg][0]) offset = offset + 16'h0400;
        if (vtile[5] && c_sc_size[r_bg][1]) offset = offset + (c_sc_size[r_bg][0] ? 16'h0800 : 16'h0400);
        c_map_adr = {c_sc[r_bg][4:0], 10'd0} + offset[14:0];

        // Offset map entry, in BG3's tilemap: columns start one to the left.
        ofs_h = {6'd0, 7'(w_col - 7'd1), 3'd0} + {6'd0, w_hofs[2][9:3], 3'd0};
        ofs_v = ((r_read == U_OPTV) ? 16'd8 : 16'd0) + {6'd0, w_vofs[2]};
        ot_h  = (r_l_regs[8*R_BGMODE + 6] && !w_hires_bg) ? ofs_h[9:4] : ofs_h[8:3];
        ot_v  = r_l_regs[8*R_BGMODE + 6] ? ofs_v[9:4] : ofs_v[8:3];
        opt_offset = {6'd0, ot_v[4:0], ot_h[4:0]};
        if (ot_h[5] && c_sc_size[2][0]) opt_offset = opt_offset + 16'h0400;
        if (ot_v[5] && c_sc_size[2][1]) opt_offset = opt_offset + (c_sc_size[2][0] ? 16'h0800 : 16'h0400);
        c_opt_adr = {c_sc[2][4:0], 10'd0} + opt_offset[14:0];
    end : BG_ADDRESSES

    // Character data: the tilemap word has just arrived, or is held.
    always_comb begin : BG_CHR_ADDRESS
        logic [14:0] base;
        logic [2:0]  row;
        logic [1:0]  idx;
        c_map_flip = (r_cap == U_MAP) ? i_vram_hi[7:6] : r_map[15:14];
        c_map_chr  = (r_cap == U_MAP) ? {i_vram_hi[1:0], i_vram_lo} : r_map[9:0];
        c_chr_num = {1'b0, c_map_chr};
        if ((w_hires_bg || !w_tile8) && (r_hbit3 != c_map_flip[14])) c_chr_num = c_chr_num + 11'd1;
        if (!w_tile8 && (r_vbit3 != c_map_flip[15])) c_chr_num = c_chr_num + 11'd16;
        row = c_map_flip[15] ? ~r_vfine : r_vfine;
        case (r_read)
            U_C1:    idx = 2'd1;
            U_C2:    idx = 2'd2;
            U_C3:    idx = 2'd3;
            default: idx = 2'd0;
        endcase
        case (c_bpp[r_bg])
            BPP_2:   base = {c_nba[r_bg][2:0], 12'd0} + 15'({c_chr_num, 3'd0});
            BPP_4:   base = {c_nba[r_bg][2:0], 12'd0} + 15'({c_chr_num, 4'd0});
            default: base = {c_nba[r_bg][2:0], 12'd0} + 15'({c_chr_num, 5'd0});
        endcase
        c_chr_adr = base + {10'd0, idx, row};
    end : BG_CHR_ADDRESS

    always_comb begin : BG_NEXT_READ
        c_next_read = U_NONE;
        case (r_read)
            U_OPTH:  c_next_read = w_opt_two ? U_OPTV : U_MAP;
            U_OPTV:  c_next_read = U_MAP;
            U_MAP:   c_next_read = U_C0;
            U_C0:    c_next_read = (c_bpp[r_bg] == BPP_2) ? U_NONE : U_C1;
            U_C1:    c_next_read = (c_bpp[r_bg] == BPP_8) ? U_C2 : U_NONE;
            U_C2:    c_next_read = U_C3;
            default: c_next_read = U_NONE;
        endcase
    end : BG_NEXT_READ

    // Eight pixels of the tile whose last word arrives now
    always_comb begin : BG_TILE_WORD
        logic [15:0] p01;
        logic [15:0] p23;
        logic [15:0] p45;
        logic [15:0] p67;
        logic [15:0] last;
        logic [3:0]  shift;
        last = {i_vram_hi, i_vram_lo};
        p01  = (r_cap == U_C0) ? last : r_c0;
        p23  = (r_cap == U_C1) ? last : r_c1;
        p45  = (r_cap == U_C2) ? last : r_c2;
        p67  = last;
        c_tile_word  = 96'd0;
        c_tile_color = 8'd0;
        c_tile_pal   = 8'd0;
        for (int j = 0; j < 8; j++) begin
            shift = r_map[14] ? 4'(j) : 4'(7 - j);
            c_tile_color = 8'd0;
            c_tile_color[0] = p01[shift];
            c_tile_color[1] = p01[4'd8 + shift];
            if (c_bpp[r_bg] != BPP_2) begin
                c_tile_color[2] = p23[shift];
                c_tile_color[3] = p23[4'd8 + shift];
            end
            if (c_bpp[r_bg] == BPP_8) begin
                c_tile_color[4] = p45[shift];
                c_tile_color[5] = p45[4'd8 + shift];
                c_tile_color[6] = p67[shift];
                c_tile_color[7] = p67[4'd8 + shift];
            end
            case (c_bpp[r_bg])
                BPP_2:   c_tile_pal = ((w_mode == 3'd0) ? {1'b0, r_bg, 5'd0} : 8'd0)
                                      + {3'd0, r_map[12:10], 2'd0} + c_tile_color;
                BPP_4:   c_tile_pal = {1'b0, r_map[12:10], 4'd0} + c_tile_color;
                default: c_tile_pal = c_tile_color;
            endcase
            if (c_tile_color == 8'd0) c_tile_pal = 8'd0;
            c_tile_word[12*j +: 12] = {r_map[13], r_map[12:10], c_tile_pal};
        end
    end : BG_TILE_WORD

    //-----------------------------------------------------------------------------------
    //  Mode 7 multiplier, and the addresses of the renderer's reads
    //-----------------------------------------------------------------------------------
    assign c_m7_mul = 32'($signed(c_m7_mul_a) * $signed(c_m7_mul_b));

    always_comb begin : M7_MULTIPLY
        // verilator lint_off UNUSEDSIGNAL
        logic [13:0]        dh;
        logic [13:0]        dv;
        // verilator lint_on UNUSEDSIGNAL
        logic               sign_h;
        logic               sign_v;
        logic signed [15:0] clip_h;
        logic signed [15:0] clip_v;
        logic [8:0]         y;
        dh = {r_l_m7hofs[12], r_l_m7hofs} - {r_l_m7x[12], r_l_m7x};
        dv = {r_l_m7vofs[12], r_l_m7vofs} - {r_l_m7y[12], r_l_m7y};
        // A 14-bit difference keeps 10 bits and its bit 13 as the sign.
        sign_h = dh[13];
        sign_v = dv[13];
        clip_h = {{6{sign_h}}, dh[9:0]};
        clip_v = {{6{sign_v}}, dv[9:0]};
        y = w_mosaic_bg[0] ? (r_line - w_mos_voffset) : r_line;
        if (r_l_regs[8*R_M7SEL + 1]) y = 9'd255 - y;
        c_m7_mul_a = r_l_m7a;
        c_m7_mul_b = clip_h;
        case (r_m7_u)
            4'd1:    begin c_m7_mul_a = r_l_m7b; c_m7_mul_b = clip_v; end
            4'd2:    begin c_m7_mul_a = r_l_m7b; c_m7_mul_b = {7'd0, y}; end
            4'd3:    begin c_m7_mul_a = r_l_m7c; c_m7_mul_b = clip_h; end
            4'd4:    begin c_m7_mul_a = r_l_m7d; c_m7_mul_b = clip_v; end
            4'd5:    begin c_m7_mul_a = r_l_m7d; c_m7_mul_b = {7'd0, y}; end
            4'd6:    begin c_m7_mul_a = r_l_m7a; c_m7_mul_b = r_l_regs[8*R_M7SEL] ? 16'd255 : 16'd0; end
            4'd7:    begin c_m7_mul_a = r_l_m7c; c_m7_mul_b = r_l_regs[8*R_M7SEL] ? 16'd255 : 16'd0; end
            default: ;
        endcase
    end : M7_MULTIPLY

    always_comb begin : READ_PORTS
        logic [7:0] tile;
        tile      = 8'd0;
        c_vram_lo = 15'd0;
        c_vram_hi = 15'd0;
        c_oam_lo  = 8'd0;
        c_oam_hi  = 5'd0;
        case (r_read)
            U_OPTH, U_OPTV: c_vram_lo = c_opt_adr;
            U_MAP:          c_vram_lo = c_map_adr;
            U_C0, U_C1, U_C2, U_C3: c_vram_lo = c_chr_adr;
            default: ;
        endcase
        c_vram_hi = c_vram_lo;
        if (r_state == S_M7_RUN) begin
            // Tilemap low bytes and character high bytes come from their own banks.
            tile = (r_l_regs[8*R_M7SEL + 6 +: 2] == 2'd3 && r_m7_oob_q1) ? 8'd0 : i_vram_lo;
            c_vram_lo = {1'b0, r_m7_y[17:11], r_m7_x[17:11]};
            c_vram_hi = {1'b0, tile, r_m7_pal_q1};
        end
        if (r_state == S_OBJ_ITEM || r_state == S_OBJ_TILE) begin
            c_vram_lo = c_obj_adr;
            c_vram_hi = c_vram_lo;
        end
        if (r_state == S_OBJ_EVAL) begin
            c_oam_lo = {7'(r_l_first + 7'(r_obj_i)), 1'b0};
            c_oam_hi = 5'((r_l_first + 7'(r_obj_i)) >> 2);
        end
        else begin
            c_oam_lo = {r_obj_item[5'(r_obj_next - 6'd1)], r_obj_u[0]};
            c_oam_hi = 5'(r_obj_item[5'(r_obj_next - 6'd1)] >> 2);
        end
    end : READ_PORTS

    //-----------------------------------------------------------------------------------
    //  Sprites
    //-----------------------------------------------------------------------------------
    function automatic logic [13:0] obj_size(input logic [2:0] sel, input logic big);
        case (sel)
            3'd0:    return big ? {7'd16, 7'd16} : {7'd8,  7'd8};
            3'd1:    return big ? {7'd32, 7'd32} : {7'd8,  7'd8};
            3'd2:    return big ? {7'd64, 7'd64} : {7'd8,  7'd8};
            3'd3:    return big ? {7'd32, 7'd32} : {7'd16, 7'd16};
            3'd4:    return big ? {7'd64, 7'd64} : {7'd16, 7'd16};
            3'd5:    return big ? {7'd64, 7'd64} : {7'd32, 7'd32};
            3'd6:    return big ? {7'd32, 7'd64} : {7'd16, 7'd32};
            default: return big ? {7'd32, 7'd32} : {7'd16, 7'd32};
        endcase
    endfunction

    assign w_obj_ty     = 8'(r_line - 9'd1);
    assign w_eval_x     = {i_oam_hi[{r_obj_cur[1:0], 1'b0}], i_oam_lo[7:0]};
    assign w_eval_y     = i_oam_lo[15:8];
    assign w_eval_large = i_oam_hi[{r_obj_cur[1:0], 1'b1}];
    assign {c_eval_w, c_eval_h} = obj_size(r_l_regs[8*R_OBJSEL + 5 +: 3], w_eval_large);
    assign {c_obj_w, c_obj_h}   = obj_size(r_l_regs[8*R_OBJSEL + 5 +: 3], r_obj_large);
    assign w_obj_dy     = w_obj_ty - w_eval_y;
    assign w_eval_lines = w_obj_interlace ? {1'b0, c_eval_h[6:1]} : c_eval_h;
    assign w_eval_hit   = ({1'b0, w_obj_dy} < {2'b00, w_eval_lines})
                          && !((w_eval_x > 9'd256) && (({1'b0, w_eval_x} + {3'd0, c_eval_w} - 10'd1) < 10'd512));
    assign w_tile_cols  = 4'(c_obj_w >> 3);
    assign w_tile_sx    = r_obj_x + {2'd0, r_obj_tx, 3'd0};
    assign w_tile_off   = (r_obj_x != 9'd256) && (w_tile_sx >= 9'd256)
                          && (({1'b0, w_tile_sx} + 10'd7) < 10'd512);

    // Vertical flip keeps rectangular sprites' two squares in order. Word 1 is arriving.
    always_comb begin : OBJ_FLIP
        c_obj_flip_ry = r_obj_ry;
        if (i_oam_lo[15]) begin
            if (c_obj_w == c_obj_h)
                c_obj_flip_ry = 8'(c_obj_h) - 8'd1 - r_obj_ry;
            else if ({1'b0, r_obj_ry} < {2'd0, c_obj_w})
                c_obj_flip_ry = 8'(c_obj_w) - 8'd1 - r_obj_ry;
            else
                c_obj_flip_ry = 8'(c_obj_w) + 8'(c_obj_w) - 8'd1 - (r_obj_ry - 8'(c_obj_w));
        end
    end : OBJ_FLIP

    always_comb begin : OBJ_ADDRESS
        logic [15:0] base;
        logic [3:0]  chr_x;
        logic [3:0]  chr_y;
        logic [3:0]  mx;
        base  = {r_l_regs[8*R_OBJSEL +: 3], 13'd0};
        if (r_obj_name) base = base + (16'({2'd0, r_l_regs[8*R_OBJSEL + 3 +: 2]} + 4'd1) << 12);
        mx    = r_obj_hflip ? 4'(w_tile_cols - 4'd1 - r_obj_tx) : r_obj_tx;
        chr_x = r_obj_chr[3:0] + mx;
        chr_y = r_obj_chr[7:4] + r_obj_ry[6:3];
        c_obj_adr = 15'(base + {4'd0, chr_y, chr_x, 4'd0} + {13'd0, r_obj_ry[2:0]}
                        + ((r_obj_u[0]) ? 16'd8 : 16'd0));
    end : OBJ_ADDRESS

    assign w_obj_draw_x = r_obj_sx + {5'd0, r_obj_px};
    // Plane bits of this pixel: a flipped tile reads them from the other end.
    assign w_obj_bit    = r_obj_hflip ? {1'b0, r_obj_px[2:0]} : {1'b0, 3'd7 - r_obj_px[2:0]};
    assign w_obj_color  = {r_obj_p23[4'd8 + w_obj_bit], r_obj_p23[w_obj_bit],
                           r_obj_p01[4'd8 + w_obj_bit], r_obj_p01[w_obj_bit]};
    assign w_obj_wr     = (r_state == S_OBJ_DRAW) ? (r_draw && (w_obj_color != 4'd0) && !w_obj_draw_x[8])
                                                  : r_b_valid;
    assign w_obj_wadr   = (r_state == S_OBJ_DRAW) ? w_obj_draw_x[7:0] : r_b_x;
    assign w_obj_wdat   = (r_state == S_OBJ_DRAW) ? {r_obj_pri, r_obj_pal, w_obj_color} : 9'd0;

    //-----------------------------------------------------------------------------------
    //  Compose: buffers read, then windows and priority, then color
    //-----------------------------------------------------------------------------------
    assign w_compose_read = (r_state == S_COMPOSE) && (r_compose_n != 9'd0);
    assign w_comp_pb      = w_hires_bg ? {r_compose_x, 1'b0} : {1'b0, r_compose_x};
    assign w_comp_pa      = w_hires_bg ? {r_compose_x, 1'b1} : {1'b0, r_compose_x};

    function automatic logic win_test(input logic [3:0] sel, input logic [1:0] logic_op,
                                      input logic w1, input logic w2);
        logic one;
        logic two;
        one = w1 ^ sel[0];
        two = w2 ^ sel[2];
        if (!sel[1]) return two && sel[3];
        if (!sel[3]) return one;
        case (logic_op)
            2'd0:    return one || two;
            2'd1:    return one && two;
            2'd2:    return one ^ two;
            default: return !(one ^ two);
        endcase
    endfunction

    always_comb begin : COMPOSE_LAYERS
        for (int i = 0; i < 4; i++) begin
            c_b_px_b[i] = w_buf_b[i][12*int'(r_b_sel_b[i]) +: 12];
            c_b_px_a[i] = c_b_px_b[i];
            if (i < 2 && w_hires_bg) c_b_px_a[i] = w_buf_a[i][12*int'(r_b_sel_a[i]) +: 12];
            // Mosaic: resample every size pixels from column 0 and hold in between.
            c_px_b[i] = c_b_px_b[i];
            c_px_a[i] = c_b_px_a[i];
            if ((r_b_x != 8'd0) && (r_mos_cnt != 5'd1) && w_mosaic_bg[i]) begin
                c_px_b[i] = r_mos_px[i];
                c_px_a[i] = r_mos_px[i];
            end
            else if (w_mosaic_bg[i] && w_hires_bg) begin
                c_px_a[i] = c_b_px_b[i];                // Above follows the sample just taken
            end
        end
        c_win_bg[0] = win_test(r_l_regs[8*R_W12SEL +: 4],     r_l_regs[8*R_WBGLOG +: 2],     w_win1, w_win2);
        c_win_bg[1] = win_test(r_l_regs[8*R_W12SEL + 4 +: 4], r_l_regs[8*R_WBGLOG + 2 +: 2], w_win1, w_win2);
        c_win_bg[2] = win_test(r_l_regs[8*R_W34SEL +: 4],     r_l_regs[8*R_WBGLOG + 4 +: 2], w_win1, w_win2);
        c_win_bg[3] = win_test(r_l_regs[8*R_W34SEL + 4 +: 4], r_l_regs[8*R_WBGLOG + 6 +: 2], w_win1, w_win2);
        c_win_obj   = win_test(r_l_regs[8*R_WOBJSEL +: 4],     r_l_regs[8*R_WOBJLOG +: 2],     w_win1, w_win2);
        c_win_col   = win_test(r_l_regs[8*R_WOBJSEL + 4 +: 4], r_l_regs[8*R_WOBJLOG + 2 +: 2], w_win1, w_win2);

        // Main screen
        c_m_rank = 4'd0; c_m_layer = LAYER_BACK; c_m_pal = 8'd0; c_m_grp = 3'd0;
        c_s_rank = 4'd0; c_s_layer = LAYER_BACK; c_s_pal = 8'd0; c_s_grp = 3'd0;
        for (int i = 0; i < 4; i++) begin
            if (r_l_regs[8*R_TM + i] && !(r_l_regs[8*R_TMW + i] && c_win_bg[i]) && (c_px_a[i][7:0] != 8'd0)
                && (c_bpp[i] != BPP_NONE || (w_mode == 3'd7 && i < 2 && c_rank[i][0] != 4'd0))
                && (c_rank[i][c_px_a[i][11]] > c_m_rank)) begin
                c_m_rank = c_rank[i][c_px_a[i][11]];
                c_m_layer = 3'(i);
                c_m_pal = c_px_a[i][7:0];
                c_m_grp = c_px_a[i][10:8];
            end
            if (r_l_regs[8*R_TS + i] && !(r_l_regs[8*R_TSW + i] && c_win_bg[i]) && (c_px_b[i][7:0] != 8'd0)
                && (c_bpp[i] != BPP_NONE || (w_mode == 3'd7 && i < 2 && c_rank[i][0] != 4'd0))
                && (c_rank[i][c_px_b[i][11]] > c_s_rank)) begin
                c_s_rank = c_rank[i][c_px_b[i][11]];
                c_s_layer = 3'(i);
                c_s_pal = c_px_b[i][7:0];
                c_s_grp = c_px_b[i][10:8];
            end
        end
        if (r_l_regs[8*R_TM + 4] && !(r_l_regs[8*R_TMW + 4] && c_win_obj) && (w_obj_q[3:0] != 4'd0)
            && (c_rank_obj[w_obj_q[8:7]] > c_m_rank)) begin
            c_m_rank = c_rank_obj[w_obj_q[8:7]];
            c_m_layer = LAYER_OBJ;
            c_m_pal = {1'b1, w_obj_q[6:4], w_obj_q[3:0]};
            c_m_grp = 3'd0;
        end
        if (r_l_regs[8*R_TS + 4] && !(r_l_regs[8*R_TSW + 4] && c_win_obj) && (w_obj_q[3:0] != 4'd0)
            && (c_rank_obj[w_obj_q[8:7]] > c_s_rank)) begin
            c_s_rank = c_rank_obj[w_obj_q[8:7]];
            c_s_layer = LAYER_OBJ;
            c_s_pal = {1'b1, w_obj_q[6:4], w_obj_q[3:0]};
            c_s_grp = 3'd0;
        end
    end : COMPOSE_LAYERS

    function automatic logic [14:0] direct_color(input logic [7:0] pal, input logic [2:0] grp);
        return {pal[7:6], grp[2], 2'b00, pal[5:3], grp[1], 1'b0, pal[2:0], grp[0], 1'b0};
    endfunction

    // One channel-wise color math operation, as in the chip
    function automatic logic [14:0] blend(input logic [14:0] x, input logic [14:0] y,
                                          input logic sub, input logic half);
        logic [14:0] out;
        logic [5:0]  sum;
        for (int ch = 0; ch < 3; ch++) begin
            if (sub) begin
                sum = (x[5*ch +: 5] >= y[5*ch +: 5]) ? ({1'b0, x[5*ch +: 5]} - {1'b0, y[5*ch +: 5]}) : 6'd0;
                out[5*ch +: 5] = half ? sum[5:1] : sum[4:0];
            end
            else begin
                sum = {1'b0, x[5*ch +: 5]} + {1'b0, y[5*ch +: 5]};
                out[5*ch +: 5] = half ? sum[5:1] : (sum[5] ? 5'd31 : sum[4:0]);
            end
        end
        return out;
    endfunction

    // Scale a color by the master brightness; 0 is off.
    function automatic logic [14:0] bright(input logic [14:0] c, input logic [3:0] b);
        logic [14:0] out;
        for (int ch = 0; ch < 3; ch++) out[5*ch +: 5] = 5'(({5'd0, c[5*ch +: 5]} * ({5'd0, b} + 10'd1)) >> 4);
        return (b == 4'd0) ? 15'd0 : out;
    endfunction

    always_comb begin : COMPOSE_COLOR
        logic [14:0] below_input;
        // Below first: it uses the math state the previous column left, as above() sets it.
        c_s_color     = r_cg_sub_q;
        c_transparent = (r_c_s_layer == LAYER_BACK);
        if (w_direct && (r_c_s_layer == 3'd0)) c_s_color = direct_color(r_c_s_pal, r_c_s_grp);
        below_input = r_above_en ? c_s_color : 15'd0;
        if (!r_below_en) c_below_out = below_input;
        else c_below_out = blend(below_input, r_blend ? r_above_color : r_l_fixed,
                                 r_l_regs[8*R_CGADSUB + 7], r_halve);

        c_m_color = r_cg_main_q;
        if (w_direct && (r_c_m_layer == 3'd0)) c_m_color = direct_color(r_c_m_pal, r_c_m_grp);
        c_m_math = r_l_regs[8*R_CGADSUB + 5];
        if (r_c_m_layer < LAYER_OBJ) c_m_math = r_l_regs[8*R_CGADSUB + int'(r_c_m_layer)];
        else if (r_c_m_layer == LAYER_OBJ) c_m_math = r_l_regs[8*R_CGADSUB + 4] && r_c_m_pal[6];
        if (!r_c_s_en) c_m_math = 1'b0;

        c_blend = r_blend;
        c_halve = r_halve;
        if (c_m_math) begin
            c_blend = r_l_regs[8*R_CGWSEL + 1] && !c_transparent;
            c_halve = r_l_regs[8*R_CGADSUB + 6] && r_c_m_en
                      && !(r_l_regs[8*R_CGWSEL + 1] && c_transparent);
            c_above_out = blend(r_c_m_en ? c_m_color : 15'd0, c_blend ? c_s_color : r_l_fixed,
                                r_l_regs[8*R_CGADSUB + 7], c_halve);
        end
        else begin
            c_above_out = r_c_m_en ? c_m_color : 15'd0;
        end
    end : COMPOSE_COLOR

    assign w_out_wr   = r_c_valid;
    assign w_out_wdat = w_force_blank_now ? 30'd0
                        : {bright(w_hires ? c_below_out : c_above_out, w_brightness),
                           bright(c_above_out, w_brightness)};

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CGRAM_COPIES
        r_cg_main_q <= r_cg_main[c_m_pal];
        r_cg_sub_q  <= r_cg_sub[c_s_pal];
        if (i_cg_wr) r_cg_fifo[r_cg_wp[4:0]] <= {i_cg_adr, i_cg_wdat};
        if (w_cg_pop) begin
            r_cg_main[w_cg_head[22:15]] <= w_cg_head[14:0];
            r_cg_sub[w_cg_head[22:15]]  <= w_cg_head[14:0];
        end
    end : CGRAM_COPIES

    always_ff @(posedge i_clk) begin : RENDER
        if (!i_rst_n) begin
            r_state       <= S_IDLE;
            r_v_q         <= 9'd0;
            r_h_q         <= 9'd0;
            r_line_ok     <= 1'b0;
            r_cg_wp       <= '0;
            r_cg_rp       <= '0;
            r_l_regs      <= '0;
            r_l_hofs      <= '0;
            r_l_vofs      <= '0;
            r_l_m7a       <= '0;
            r_l_m7b       <= '0;
            r_l_m7c       <= '0;
            r_l_m7d       <= '0;
            r_l_m7x       <= '0;
            r_l_m7y       <= '0;
            r_l_m7hofs    <= '0;
            r_l_m7vofs    <= '0;
            r_l_fixed     <= '0;
            r_l_first     <= '0;
            r_bank        <= 1'b0;
            r_out_line    <= 1'b0;
            r_y           <= '0;
            r_line        <= '0;
            r_draw        <= 1'b0;
            r_mos_vcnt    <= '0;
            r_bg          <= '0;
            r_tile        <= '0;
            r_tile_wr     <= '0;
            r_read        <= U_NONE;
            r_cap         <= U_NONE;
            r_opt_h       <= '0;
            r_opt_v       <= '0;
            r_map         <= '0;
            r_c0          <= '0;
            r_c1          <= '0;
            r_c2          <= '0;
            r_vfine       <= '0;
            r_hbit3       <= 1'b0;
            r_vbit3       <= 1'b0;
            r_m7_u        <= '0;
            r_m7_x        <= '0;
            r_m7_y        <= '0;
            r_m7_col      <= '0;
            r_m7_pal_q1   <= '0;
            r_m7_oob_q1   <= 1'b0;
            r_m7_oob_q2   <= 1'b0;
            r_m7_v1       <= 1'b0;
            r_m7_v2       <= 1'b0;
            r_m7_px_col   <= '0;
            r_m7_word1    <= '0;
            r_m7_word2    <= '0;
            r_obj_i       <= '0;
            r_obj_eval_v  <= 1'b0;
            r_obj_cur     <= '0;
            r_obj_count   <= '0;
            r_obj_next    <= '0;
            r_obj_u       <= '0;
            r_obj_x       <= '0;
            r_obj_ry      <= '0;
            r_obj_chr     <= '0;
            r_obj_name    <= 1'b0;
            r_obj_hflip   <= 1'b0;
            r_obj_pri     <= '0;
            r_obj_pal     <= '0;
            r_obj_large   <= 1'b0;
            r_obj_tx      <= '0;
            r_obj_tiles   <= '0;
            r_obj_p01     <= '0;
            r_obj_p23     <= '0;
            r_obj_px      <= '0;
            r_obj_sx      <= '0;
            r_compose_x   <= '0;
            r_compose_n   <= '0;
            r_b_valid     <= 1'b0;
            r_b_x         <= '0;
            r_mos_cnt     <= '0;
            r_c_valid     <= 1'b0;
            r_c_x         <= '0;
            r_c_m_layer   <= LAYER_BACK;
            r_c_s_layer   <= LAYER_BACK;
            r_c_m_pal     <= '0;
            r_c_s_pal     <= '0;
            r_c_m_grp     <= '0;
            r_c_s_grp     <= '0;
            r_c_m_en      <= 1'b0;
            r_c_s_en      <= 1'b0;
            r_above_color <= '0;
            r_above_en    <= 1'b0;
            r_below_en    <= 1'b0;
            r_blend       <= 1'b0;
            r_halve       <= 1'b0;
            o_time_over   <= 1'b0;
            o_range_over  <= 1'b0;
            o_overrun     <= 1'b0;
            o_pix_valid   <= 1'b0;
            o_x           <= '0;
            o_y           <= '0;
            for (int i = 0; i < 4; i++) begin
                r_b_sel_b[i] <= '0;
                r_mos_px[i]  <= '0;
            end
            for (int i = 0; i < 2; i++) r_b_sel_a[i] <= '0;
            for (int i = 0; i < OBJ_ITEMS; i++) r_obj_item[i] <= '0;
        end
        else begin
            r_v_q <= i_v;
            r_h_q <= i_h;
            if (i_cg_wr)  r_cg_wp <= r_cg_wp + 6'd1;
            if (w_cg_pop) r_cg_rp <= r_cg_rp + 6'd1;

            //---------------------------------------------------------------------------
            // A line starts: show the one just drawn, begin the next
            //---------------------------------------------------------------------------
            if (w_line_start) begin
                r_bank     <= !r_bank;
                r_out_line <= (i_v >= 9'd1) && (r_line != 9'd0) && (i_v <= w_vdisp_now);
                r_y        <= r_line[7:0];
                r_line     <= i_v;
                if (r_state != S_IDLE) o_overrun <= 1'b1;
                r_read     <= U_NONE;
                r_cap      <= U_NONE;
                r_b_valid  <= 1'b0;
                r_c_valid  <= 1'b0;
                r_m7_v1    <= 1'b0;
                r_m7_v2    <= 1'b0;
                r_m7_px_col <= 8'd0;
                r_above_color <= '0;
                r_above_en <= 1'b0;
                r_below_en <= 1'b0;
                r_blend    <= 1'b0;
                r_halve    <= 1'b0;
                if (i_v == 9'd0) begin
                    o_time_over  <= 1'b0;
                    o_range_over <= 1'b0;
                end
                // Mosaic line counter: reloads when it runs out, from the first line.
                if (i_v == 9'd1) begin
                    r_mos_vcnt <= w_mos_any_now ? w_mos_size_now : 5'd0;
                end
                else if (r_mos_vcnt != 5'd0) begin
                    r_mos_vcnt <= (r_mos_vcnt == 5'd1) ? (w_mos_any_now ? w_mos_size_now : 5'd0)
                                                       : (r_mos_vcnt - 5'd1);
                end
                // Drawing waits for the dot the picture starts.
                r_line_ok <= (i_v < w_vdisp_now);
                r_state   <= S_IDLE;
                r_draw    <= 1'b0;
            end
            else if (w_draw_start && r_line_ok) begin
                r_l_regs   <= i_regs;
                r_l_hofs   <= i_bg_hofs;
                r_l_vofs   <= i_bg_vofs;
                r_l_m7a    <= i_m7a;
                r_l_m7b    <= i_m7b;
                r_l_m7c    <= i_m7c;
                r_l_m7d    <= i_m7d;
                r_l_m7x    <= i_m7x;
                r_l_m7y    <= i_m7y;
                r_l_m7hofs <= i_m7hofs;
                r_l_m7vofs <= i_m7vofs;
                r_l_fixed  <= i_fixed;
                r_l_first  <= i_first_sprite;
                // Line 0 runs the compose pass only, which clears the sprite buffer.
                r_draw       <= (r_line != 9'd0) && !w_force_blank_now;
                r_state      <= ((r_line != 9'd0) && !w_force_blank_now) ? S_BG_LAYER : S_COMPOSE;
                r_bg         <= 2'd0;
                r_compose_x  <= 8'd0;
                r_compose_n  <= 9'd256;
                r_obj_count  <= 6'd0;
                r_obj_tiles  <= 6'd0;
                r_obj_i      <= 8'd0;
                r_obj_eval_v <= 1'b0;
                r_m7_u       <= 4'd0;
            end
            else begin
                r_cap <= r_read;
                case (r_state)
                    S_BG_LAYER: begin
                        // Skip layers that are off, both for depth and for the screens.
                        if (w_mode == 3'd7) begin
                            r_state <= S_M7_SETUP;
                            r_m7_u  <= 4'd0;
                            r_m7_x  <= {{11{r_l_m7x[12]}}, r_l_m7x, 8'd0};
                            r_m7_y  <= {{11{r_l_m7y[12]}}, r_l_m7y, 8'd0};
                        end
                        else if (c_bpp[r_bg] == BPP_NONE
                                 || !(r_l_regs[8*R_TM + int'(r_bg)] || r_l_regs[8*R_TS + int'(r_bg)])) begin
                            if (r_bg == 2'd3) begin
                                r_state <= S_OBJ_EVAL;
                            end
                            r_bg <= r_bg + 2'd1;
                        end
                        else begin
                            r_tile  <= 7'd0;
                            r_opt_h <= 16'd0;
                            r_opt_v <= 16'd0;
                            r_read  <= U_MAP;           // Column 0 has no offsets
                            r_cap   <= U_NONE;
                            r_state <= S_BG_TILE;
                        end
                    end
                    S_BG_TILE, S_BG_FLUSH: begin
                        // Words arriving
                        case (r_cap)
                            U_OPTH: r_opt_h <= {i_vram_hi, i_vram_lo};
                            U_OPTV: r_opt_v <= {i_vram_hi, i_vram_lo};
                            U_MAP:  r_map   <= {i_vram_hi, i_vram_lo};
                            U_C0:   r_c0    <= {i_vram_hi, i_vram_lo};
                            U_C1:   r_c1    <= {i_vram_hi, i_vram_lo};
                            U_C2:   r_c2    <= {i_vram_hi, i_vram_lo};
                            default: ;
                        endcase
                        // Reads presented
                        if (r_read == U_MAP) begin
                            r_vfine   <= c_voffset[2:0];
                            r_hbit3   <= c_hoffset[3];
                            r_vbit3   <= c_voffset[3];
                            r_tile_wr <= r_tile;
                        end
                        if (r_state == S_BG_FLUSH) begin
                            r_read <= U_NONE;
                            if (r_bg == 2'd3) r_state <= S_OBJ_EVAL;
                            else              r_state <= S_BG_LAYER;
                            r_bg <= r_bg + 2'd1;
                        end
                        else if (c_next_read != U_NONE) begin
                            r_read <= c_next_read;
                        end
                        else begin
                            // The tile's last read: the next tile starts here.
                            r_tile <= r_tile + 7'd1;
                            if ((r_tile + 7'd1) == (w_hires_bg ? 7'(BG_TILES_HIRES) : 7'(BG_TILES))) begin
                                r_read  <= U_NONE;
                                r_state <= S_BG_FLUSH;
                            end
                            else begin
                                r_read <= (w_opt && (r_bg <= 2'd1) && (!w_hires_bg || r_tile[0]))
                                          ? U_OPTH : U_MAP;
                            end
                        end
                    end
                    S_M7_SETUP: begin
                        r_m7_u <= r_m7_u + 4'd1;
                        case (r_m7_u)
                            4'd0, 4'd1, 4'd2: r_m7_x <= r_m7_x + {c_m7_mul[31:6], 6'd0};
                            4'd3, 4'd4, 4'd5: r_m7_y <= r_m7_y + {c_m7_mul[31:6], 6'd0};
                            4'd6: r_m7_x <= r_m7_x + c_m7_mul;
                            default: begin
                                r_m7_y     <= r_m7_y + c_m7_mul;
                                r_m7_col   <= 9'd0;
                                r_m7_v1    <= 1'b0;
                                r_m7_v2    <= 1'b0;
                                r_state    <= S_M7_RUN;
                            end
                        endcase
                    end
                    S_M7_RUN: begin
                        // Read 1: tilemap, read 2: character, then the pixel.
                        r_m7_v1 <= !r_m7_col[8];
                        r_m7_v2 <= r_m7_v1;
                        r_m7_pal_q1 <= {r_m7_y[10:8], r_m7_x[10:8]};
                        r_m7_oob_q1 <= (|r_m7_x[31:18]) || (|r_m7_y[31:18]);
                        r_m7_oob_q2 <= r_m7_oob_q1;
                        if (!r_m7_col[8]) begin
                            r_m7_col <= r_m7_col + 9'd1;
                            if (r_l_regs[8*R_M7SEL]) begin
                                r_m7_x <= r_m7_x - {{16{r_l_m7a[15]}}, r_l_m7a};
                                r_m7_y <= r_m7_y - {{16{r_l_m7c[15]}}, r_l_m7c};
                            end
                            else begin
                                r_m7_x <= r_m7_x + {{16{r_l_m7a[15]}}, r_l_m7a};
                                r_m7_y <= r_m7_y + {{16{r_l_m7c[15]}}, r_l_m7c};
                            end
                        end
                        if (r_m7_v2) begin
                            r_m7_px_col <= r_m7_px_col + 8'd1;
                            r_m7_word1  <= {c_m7_pix1, r_m7_word1[95:24]};
                            r_m7_word2  <= {c_m7_pix2, r_m7_word2[95:24]};
                            if (r_m7_px_col == X_LAST) begin
                                r_m7_px_col <= 8'd0;
                                r_state     <= S_OBJ_EVAL;
                            end
                        end
                    end
                    S_OBJ_EVAL: begin
                        // One sprite per clock; its data arrives on the next.
                        r_obj_i      <= (r_obj_i <= OBJ_LAST) ? (r_obj_i + 8'd1) : r_obj_i;
                        r_obj_eval_v <= (r_obj_i <= OBJ_LAST);
                        r_obj_cur    <= 7'(r_l_first + 7'(r_obj_i));
                        if (r_obj_eval_v && w_eval_hit) begin
                            if (r_obj_count < 6'd32) r_obj_item[5'(r_obj_count)] <= r_obj_cur;
                            if (r_obj_count <= 6'd32) r_obj_count <= r_obj_count + 6'd1;
                        end
                        if (!r_obj_eval_v && (r_obj_i > OBJ_LAST)) begin
                            r_obj_next <= (r_obj_count > 6'd32) ? 6'd32 : r_obj_count;
                            if (r_obj_count > 6'd32) o_range_over <= 1'b1;
                            r_obj_u <= 3'd0;
                            r_state <= (r_obj_count == 6'd0) ? S_COMPOSE : S_OBJ_ITEM;
                        end
                    end
                    S_OBJ_ITEM: begin
                        // Word 0 and the high table, then word 1, of the sprite before the last.
                        r_obj_u <= r_obj_u + 3'd1;
                        case (r_obj_u)
                            3'd1: begin
                                r_obj_x     <= {i_oam_hi[{r_obj_item[5'(r_obj_next - 6'd1)][1:0], 1'b0}], i_oam_lo[7:0]};
                                r_obj_large <= i_oam_hi[{r_obj_item[5'(r_obj_next - 6'd1)][1:0], 1'b1}];
                                r_obj_ry    <= w_obj_interlace ? 8'((w_obj_ty - i_oam_lo[15:8]) << 1)
                                                               : (w_obj_ty - i_oam_lo[15:8]);
                            end
                            3'd2: begin
                                r_obj_chr   <= i_oam_lo[7:0];
                                r_obj_name  <= i_oam_lo[8];
                                r_obj_pal   <= i_oam_lo[11:9];
                                r_obj_pri   <= i_oam_lo[13:12];
                                r_obj_hflip <= i_oam_lo[14];
                                // In interlace the second field takes the next row, either way.
                                r_obj_ry <= !(w_obj_interlace && i_field) ? c_obj_flip_ry
                                            : i_oam_lo[15] ? (c_obj_flip_ry - 8'd1) : (c_obj_flip_ry + 8'd1);
                                r_obj_tx <= 4'd0;
                                r_obj_u  <= 3'd0;
                                r_state  <= S_OBJ_TILE;
                            end
                            default: ;
                        endcase
                    end
                    S_OBJ_TILE: begin
                        r_obj_sx <= w_tile_sx;
                        case (r_obj_u)
                            3'd0: begin
                                if (r_obj_tx == w_tile_cols) begin
                                    r_obj_u <= 3'd0;
                                    r_obj_next <= r_obj_next - 6'd1;
                                    if (r_obj_next == 6'd1) r_state <= S_COMPOSE;
                                    else                     r_state <= S_OBJ_ITEM;
                                end
                                else if (w_tile_off) begin
                                    r_obj_tx <= r_obj_tx + 4'd1;
                                end
                                else if (r_obj_tiles >= 6'(OBJ_TILES)) begin
                                    // Over the limit: this sprite's remaining tiles are lost.
                                    o_time_over <= 1'b1;
                                    r_obj_tx    <= w_tile_cols;
                                end
                                else begin
                                    r_obj_tiles <= r_obj_tiles + 6'd1;
                                    r_obj_u     <= 3'd1;
                                end
                            end
                            3'd1: begin
                                r_obj_p01 <= {i_vram_hi, i_vram_lo};
                                r_obj_u   <= 3'd2;
                            end
                            default: begin
                                r_obj_p23 <= {i_vram_hi, i_vram_lo};
                                r_obj_px  <= 4'd0;
                                r_obj_u   <= 3'd0;
                                r_state   <= S_OBJ_DRAW;
                            end
                        endcase
                    end
                    S_OBJ_DRAW: begin
                        r_obj_px <= r_obj_px + 4'd1;
                        if (r_obj_px == 4'd7) begin
                            r_obj_tx <= r_obj_tx + 4'd1;
                            r_state  <= S_OBJ_TILE;
                        end
                    end
                    S_COMPOSE: begin
                        if (r_compose_n != 9'd0) begin
                            r_compose_n <= r_compose_n - 9'd1;
                            r_compose_x <= r_compose_x + 8'd1;
                        end
                        else if (!r_b_valid && !r_c_valid) begin
                            r_state <= S_IDLE;
                            r_draw  <= 1'b0;
                        end
                    end
                    default: ;
                endcase

                //-----------------------------------------------------------------------
                // Compose pipeline
                //-----------------------------------------------------------------------
                r_b_valid <= w_compose_read;
                r_b_x     <= r_compose_x;
                for (int i = 0; i < 4; i++)
                    r_b_sel_b[i] <= 3'(w_comp_pb[2:0] + c_fine[i]);
                for (int i = 0; i < 2; i++)
                    r_b_sel_a[i] <= 3'(w_comp_pa[2:0] + c_fine[i]);
                if (r_b_valid) begin
                    // Resampling is tied to the column, whatever the layer's enable.
                    if ((r_b_x == 8'd0) || (r_mos_cnt == 5'd1)) begin
                        r_mos_cnt <= w_mos_size;
                        for (int i = 0; i < 4; i++) r_mos_px[i] <= c_b_px_b[i];
                    end
                    else begin
                        r_mos_cnt <= r_mos_cnt - 5'd1;
                    end
                end
                r_c_valid   <= r_b_valid;
                r_c_x       <= r_b_x;
                r_c_m_layer <= c_m_layer;
                r_c_s_layer <= c_s_layer;
                r_c_m_pal   <= c_m_pal;
                r_c_s_pal   <= c_s_pal;
                r_c_m_grp   <= c_m_grp;
                r_c_s_grp   <= c_s_grp;
                case (r_l_regs[8*R_CGWSEL + 6 +: 2])
                    2'd0:    r_c_m_en <= 1'b1;
                    2'd1:    r_c_m_en <= c_win_col;
                    2'd2:    r_c_m_en <= !c_win_col;
                    default: r_c_m_en <= 1'b0;
                endcase
                case (r_l_regs[8*R_CGWSEL + 4 +: 2])
                    2'd0:    r_c_s_en <= 1'b1;
                    2'd1:    r_c_s_en <= c_win_col;
                    2'd2:    r_c_s_en <= !c_win_col;
                    default: r_c_s_en <= 1'b0;
                endcase
                if (r_c_valid && !w_force_blank_now) begin
                    r_above_color <= c_m_color;
                    r_above_en    <= r_c_m_en;
                    r_below_en    <= c_m_math;
                    r_blend       <= c_m_math ? c_blend : r_blend;
                    r_halve       <= c_m_math ? c_halve : r_halve;
                end

                // Out of time: the sprites not drawn yet are lost, the line still completes.
                if ((i_h >= H_DEADLINE) && r_draw && (r_state != S_COMPOSE)) begin
                    r_state   <= S_COMPOSE;
                    r_read    <= U_NONE;
                    o_overrun <= 1'b1;
                end

                // Blanking in the middle of a line: release the memories, finish the pass.
                if (w_force_blank_now && r_draw && (r_state != S_COMPOSE)) begin
                    r_state <= S_COMPOSE;
                    r_read  <= U_NONE;
                    r_draw  <= 1'b0;
                end
            end

            //---------------------------------------------------------------------------
            // Video out
            //---------------------------------------------------------------------------
            o_pix_valid <= 1'b0;
            if (i_dot_tick && r_out_line && (i_h >= H_FIRST) && (i_h <= H_LAST)) begin
                o_pix_valid <= 1'b1;
                o_x         <= 8'(i_h - H_FIRST);
                o_y         <= r_y;
            end
        end
    end : RENDER

    assign o_main = w_out_q[!r_bank][14:0];
    assign o_sub  = w_out_q[!r_bank][29:15];

    // Scroll of each layer within its tile, in the buffer's pixels
    always_comb begin : FINE_SCROLL
        for (int i = 0; i < 4; i++) begin
            if (w_mode == 3'd7) c_fine[i] = 4'd0;
            else if (w_hires_bg) c_fine[i] = {w_hofs[i][2:0], 1'b0};
            else c_fine[i] = {1'b0, w_hofs[i][2:0]};
        end
    end : FINE_SCROLL

    // Mode 7 pixels into the buffers: BG2 turns bit 7 into its priority.
    assign w_m7_pal  = (r_l_regs[8*R_M7SEL + 6 +: 2] == 2'd2 && r_m7_oob_q2) ? 8'd0 : i_vram_hi;
    assign c_m7_pix1 = {4'd0, w_m7_pal};
    assign c_m7_pix2 = {w_m7_pal[7], 3'd0, 1'b0, w_m7_pal[6:0]};

    // Background write port
    assign w_m7_word_wr = (r_state == S_M7_RUN) && r_m7_v2 && (r_m7_px_col[2:0] == 3'd7);
    assign w_bg_wadr  = (w_mode == 3'd7) ? {2'd0, r_m7_px_col[7:3]} : r_tile_wr;
    assign w_bg_wdat  = (w_mode == 3'd7) ? {c_m7_pix1, r_m7_word1} : c_tile_word;
    assign w_bg2_wdat = (w_mode == 3'd7) ? {c_m7_pix2, r_m7_word2} : c_tile_word;
    generate
        for (gi = 0; gi < 4; gi++) begin : GEN_BG_WR
            assign w_bg_wr[gi] = (w_mode == 3'd7)
                ? ((gi < 2) && w_m7_word_wr)
                : ((r_bg == 2'(gi)) && (r_state == S_BG_TILE || r_state == S_BG_FLUSH)
                   && (r_cap != U_NONE) && (r_cap != U_OPTH) && (r_cap != U_OPTV) && (r_cap != U_MAP)
                   && (((c_bpp[gi] == BPP_2) && (r_cap == U_C0))
                       || ((c_bpp[gi] == BPP_4) && (r_cap == U_C1))
                       || ((c_bpp[gi] == BPP_8) && (r_cap == U_C3))));
        end : GEN_BG_WR
    endgenerate

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    generate
        for (gi = 0; gi < 4; gi++) begin : GEN_BG_BUF
            snes_ppu_linebuf
            #(  //-----------------------------------------//------------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------------
                .WIDTH              ( 96                ), // Eight 12-bit pixels
                .ADR                ( 7                 )) // Up to 66 tiles
            u_buf_b                                        //------------------------------------
            (   //-----------------------------------------//------------------------------------
                // Ports                                   // Direction, width, description
                //-----------------------------------------//------------------------------------
                .i_clk              ( i_clk             ), // [I][1]   Clock
                .i_wr               ( w_bg_wr[gi]       ), // [I][1]   Write enable
                .i_wadr             ( w_bg_wadr         ), // [I][7]   Write address
                .i_wdat             ( (gi == 1) ? w_bg2_wdat : w_bg_wdat ), // [I][96]  Write data
                .i_radr             ( 7'(({1'b0, w_comp_pb} + {6'd0, c_fine[gi]}) >> 3) ), // [I][7] Read address
                .o_rdat             ( w_buf_b[gi]       )); // [O][96]  Read data
        end : GEN_BG_BUF
        for (gi = 0; gi < 2; gi++) begin : GEN_BG_BUF_ABOVE
            snes_ppu_linebuf
            #(  //-----------------------------------------//------------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------------
                .WIDTH              ( 96                ), // Eight 12-bit pixels
                .ADR                ( 7                 )) // Up to 66 tiles
            u_buf_a                                        //------------------------------------
            (   //-----------------------------------------//------------------------------------
                // Ports                                   // Direction, width, description
                //-----------------------------------------//------------------------------------
                .i_clk              ( i_clk             ), // [I][1]   Clock
                .i_wr               ( w_bg_wr[gi]       ), // [I][1]   Write enable
                .i_wadr             ( w_bg_wadr         ), // [I][7]   Write address
                .i_wdat             ( (gi == 1) ? w_bg2_wdat : w_bg_wdat ), // [I][96]  Write data
                .i_radr             ( 7'(({1'b0, w_comp_pa} + {6'd0, c_fine[gi]}) >> 3) ), // [I][7] Read address
                .o_rdat             ( w_buf_a[gi]       )); // [O][96]  Read data
        end : GEN_BG_BUF_ABOVE
        for (gi = 0; gi < 2; gi++) begin : GEN_OUT_BUF
            snes_ppu_linebuf
            #(  //-----------------------------------------//------------------------------------
                // Parameters                              // Descriptions
                //-----------------------------------------//------------------------------------
                .WIDTH              ( 30                ), // {sub, main}
                .ADR                ( 8                 )) // 256 columns
            u_out                                          //------------------------------------
            (   //-----------------------------------------//------------------------------------
                // Ports                                   // Direction, width, description
                //-----------------------------------------//------------------------------------
                .i_clk              ( i_clk             ), // [I][1]   Clock
                .i_wr               ( w_out_wr && (r_bank == 1'(gi)) ), // [I][1] Write enable
                .i_wadr             ( r_c_x             ), // [I][8]   Write address
                .i_wdat             ( w_out_wdat        ), // [I][30]  Write data
                .i_radr             ( 8'(i_h - H_FIRST) ), // [I][8]   Read address
                .o_rdat             ( w_out_q[gi]       )); // [O][30]  Read data
        end : GEN_OUT_BUF
    endgenerate

    snes_ppu_linebuf
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .WIDTH              ( 9                 ), // {priority, palette, color}
        .ADR                ( 8                 )) // 256 columns
    u_obj_buf                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_wr               ( w_obj_wr          ), // [I][1]   Write enable
        .i_wadr             ( w_obj_wadr        ), // [I][8]   Write address
        .i_wdat             ( w_obj_wdat        ), // [I][9]   Write data
        .i_radr             ( r_compose_x       ), // [I][8]   Read address
        .o_rdat             ( w_obj_q           )); // [O][9]   Read data

endmodule : snes_ppu_render
`default_nettype wire
