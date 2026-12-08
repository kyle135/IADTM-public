//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_sprite.sv
//  Module:      ng_sprite
//  Description:
//      Neo Geo sprites (Gate 6): the line sprite lists, vertical and horizontal shrink,
//      chaining, wrap, auto-animation, and two line buffers, drawn the way MAME's
//      neosprite_base_device draws them, except that every one of the 96 slots of a
//      line is drawn (MAME notes that the hardware keeps drawing sprite 0 in the empty
//      ones, and stops early only for speed).
//
//      Sprite control blocks (VRAM words; n is the sprite, 0-380):
//        SCB1 $0000 + 64 n + 2 t      tile t (0-31): tile number 15-0
//        SCB1 $0000 + 64 n + 2 t + 1  D15-D8 palette, D7-D4 tile number 19-16,
//                                     D3 8-frame and D2 4-frame auto-animation,
//                                     D1 vertical flip, D0 horizontal flip
//        SCB2 $8000 + n               D11-D8 horizontal shrink, D7-D0 vertical shrink
//        SCB3 $8200 + n               D15-D7 Y (the sprite starts at line $200 - Y),
//                                     D6 sticky (chained to sprite n - 1), D5-D0 size
//        SCB4 $8400 + n               D15-D7 X
//
//      Scanlines: line counter $100 + s is scanline s, so the active lines $110-$1EF are
//      scanlines 16-239, as in MAME and ng_fix.
//
//      Lists. During line L the parser builds the list of line L + 2: sprites 0-380 in
//      order, each sticky sprite taking Y and size from the last sprite that was not,
//      a size of 0 never listed, and a sprite listed when its size is 32 or more or
//      (s - Y') mod 512 < 16 x size, where Y' = $200 - Y; it stops at 96. The empty
//      slots hold sprite 0. The lists of even and odd lines are kept here, not written
//      back to VRAM $8600-$86FF as the LSPC does.
//
//      Drawing. During line L the renderer draws line L + 1 into one line buffer while
//      line L shows from the other, slot by slot (0-95, later slots on top). A sticky
//      sprite moves X right by the last shrink + 1 and takes its own horizontal shrink;
//      any other starts a block: X, Y, size and vertical shrink from its own words. A
//      slot is skipped when X is $140-$1F0 or the sprite is not on the line (as in the
//      lists). Otherwise the sprite line is (s - Y') mod 512; its low 8 bits, inverted
//      when bit 8 is set, index the vertical shrink: above size 32 they wrap every
//      2 (shrink + 1) lines and the second half runs back inverted. The LO lookup gives
//      {tile 3-0, row}: level n holds the source lines s whose bit-reversed s XOR $88 is
//      at most n, in order, and 255 past the n + 1 of them (ngdevkit's zoom-rom.py
//      formula, computed here by a rank select). Inverted, the row and tile number are
//      complemented (tiles 16-31). The tile number takes the counter's low bits with
//      auto-animation unless REG_LSPCMODE D3 stops it; D1 flips the row. Horizontal
//      shrink h keeps h + 1 of the 16 pixels (MAME's table, verified on hardware by
//      MAME); D0 flips them. Pixel 0 of a color is transparent; pixels land at
//      (X + k) mod 512 and only 0-319 are kept.
//
//      Timing, from the first clock of line L: the parser takes about 400 clocks of the
//      fast VRAM port between the renderer's reads. A drawn slot takes 12 clocks of
//      attribute fetch (a skipped one 6), overlapped with its C ROM request and its
//      drawing (2 pixels a clock, 8 clocks); a line of 96 drawn slots needs about
//      1,200 of the line's 1,536 clocks. If the line has not finished when the next
//      starts, the rest is dropped and o_late pulses.
//
//      VRAM ports: the fast VRAM read port is this module's alone (address, word one
//      clock later). The slow VRAM read port is shared with ng_fix: o_vs_adr counts
//      only in a clock with i_vs_gnt, and its word comes one clock later.
//
//      C ROM port: o_crom_req pulses for one clock with {tile number, row} on
//      o_crom_adr; the cartridge answers with a one-clock i_crom_ack and the row on
//      i_crom_dat, 1 or more clocks later, one request outstanding. In the C ROM image
//      with C1 on the even bytes and C2 on the odd (128 bytes a tile), i_crom_dat[31:0]
//      is bytes $40 + 4 row to $43 + 4 row of the tile (pixels 0-7) and [63:32] bytes
//      4 row to 4 row + 3 (pixels 8-15), the lowest byte lowest; pixel p of a half has
//      color {byte 3 bit p, byte 1 bit p, byte 2 bit p, byte 0 bit p}.
//
//      Output, registered at each pixel enable for the pixel at that position, as
//      ng_fix: o_de (active), o_opaque (a sprite pixel) and o_idx ({palette, color}).
//      Each pixel is cleared from its line buffer as it is shown.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_sprite
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_pix,             // Pixel clock enable
    //------------------------------------------//---------------------------------------
    // Raster and auto-animation (ng_lspc)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 8:0]   i_hcnt,               // Pixel in the line, 0-383
    input  wire  [ 8:0]   i_line,               // Line counter
    input  wire  [ 2:0]   i_auto_anim,          // Auto-animation counter
    input  wire           i_auto_anim_off,      // REG_LSPCMODE D3
    //------------------------------------------//---------------------------------------
    // Memories                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [10:0]   o_vf_adr,             // Fast VRAM read address ($8000 + this)
    input  wire  [15:0]   i_vf_dat,             // Fast VRAM word, one clock after
    output logic [14:0]   o_vs_adr,             // Slow VRAM read address
    input  wire           i_vs_gnt,             // o_vs_adr is read this clock
    input  wire  [15:0]   i_vs_dat,             // Slow VRAM word, one clock after a grant
    output logic          o_crom_req,           // Pulse: read the row at o_crom_adr
    output logic [23:0]   o_crom_adr,           // C ROM row: {tile number, row}
    input  wire           i_crom_ack,           // Pulse: i_crom_dat is the row
    input  wire  [63:0]   i_crom_dat,           // Pixels 0-7 in [31:0], 8-15 in [63:32]
    //------------------------------------------//---------------------------------------
    // Pixels                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_de,                 // The pixel is in the active picture
    output logic          o_opaque,             // A sprite pixel
    output logic [11:0]   o_idx,                // {palette, color} of the sprite pixel
    output logic          o_late                // Pulse: a line ended before it was drawn
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0]  H_FIRST    = 9'd30;      // First active pixel (x = 0)
    localparam logic [8:0]  H_LAST     = 9'd349;     // Last active pixel
    localparam logic [8:0]  L_FIRST    = 9'h110;     // First active line
    localparam logic [8:0]  L_LAST     = 9'h1EF;     // Last active line
    localparam logic [8:0]  H_END      = 9'd383;     // Last pixel of a line
    localparam logic [8:0]  SPRITES    = 9'd381;     // Sprites scanned a line
    localparam logic [6:0]  SLOTS      = 7'd96;      // Slots a line
    localparam logic [8:0]  X_VIS      = 9'd320;     // Pixels kept
    localparam logic [1:0]  SCB2       = 2'd0;       // Fast VRAM blocks, A10-A9
    localparam logic [1:0]  SCB3       = 2'd1;
    localparam logic [1:0]  SCB4       = 2'd2;

    // Horizontal shrink: the pixels kept at each level, bit 15 = pixel 0 (MAME).
    localparam logic [15:0] ZOOM_X [0:15] = '{
        16'h0080, 16'h0880, 16'h0888, 16'h2888, 16'h288A, 16'h2A8A, 16'h2AAA, 16'hAAAA,
        16'hAAEA, 16'hBAEA, 16'hBAEB, 16'hBBEB, 16'hBBEF, 16'hFBEF, 16'hFBFF, 16'hFFFF };

    typedef enum logic [3:0] {
        A_IDLE   = 4'd0,                        // Nothing to draw
        A_LIST   = 4'd1,                        // List entry address out
        A_SCB3   = 4'd2,                        // Entry in; SCB3 address out
        A_SCB2   = 4'd3,                        // SCB3 in; SCB2 address out
        A_SCB4   = 4'd4,                        // SCB2 in; SCB4 address out
        A_CHAIN  = 4'd5,                        // SCB4 in: chain or new block
        A_TEST   = 4'd6,                        // On screen and on the line; zoom line
        A_LO     = 4'd7,                        // LO lookup: tile and row
        A_SCB1E  = 4'd8,                        // Tile number word address out
        A_SCB1E2 = 4'd9,                        // Tile number word in
        A_SCB1O  = 4'd10,                       // Attribute word address out
        A_ATTR   = 4'd11,                       // Attribute word in
        A_HAND   = 4'd12,                       // Waiting for the C ROM stage
        A_DONE   = 4'd13                        // All slots done
    } astate_t;

    typedef enum logic [1:0] {
        B_IDLE   = 2'd0,                        // No row
        B_REQ    = 2'd1,                        // Request out
        B_WAIT   = 2'd2,                        // Waiting for the acknowledge
        B_HOLD   = 2'd3                         // Row in, waiting for the draw stage
    } bstate_t;

    //-----------------------------------------------------------------------------------
    //  Functions
    //-----------------------------------------------------------------------------------
    function automatic logic [7:0] f_rev8(input logic [7:0] v);
        for (int i = 0; i < 8; i++) f_rev8[i] = v[7 - i];
    endfunction

    // LO lookup, level n, line z: the z-th (from 0) source line s with
    // f_rev8(s ^ $88) <= n, or $FF when z > n. Each step fixes one bit of s from the
    // top; the bits fixed so far are the low bits of t = f_rev8(s ^ $88), and the
    // number of t <= n with those low bits m bits wide and value lo is
    // ((n - lo) >> m) + 1 when n >= lo.
    function automatic logic [7:0] f_lo(input logic [7:0] n, input logic [7:0] z);
        logic [7:0] s;
        logic [8:0] zz;
        logic [7:0] t;
        logic [8:0] lo;
        logic [8:0] c0;
        s  = 8'd0;
        zz = {1'b0, z};
        for (int k = 7; k >= 0; k--) begin
            t  = f_rev8(s ^ 8'h88);
            lo = {1'b0, t} & (9'h1FF >> (k + 1));   // Low 8 - k bits of t
            c0 = ({1'b0, n} >= lo) ? ((({1'b0, n} - lo) >> (8 - k)) + 9'd1) : 9'd0;
            if (zz >= c0) begin
                s[k] = 1'b1;
                zz   = zz - c0;
            end
        end
        f_lo = (z > n) ? 8'hFF : s;
    endfunction

    // Sprite on scanline s: size 0, size 32 or more, or (s - y) mod 512 < 16 size.
    function automatic logic f_on(input logic [8:0] s, input logic [9:0] y, input logic [5:0] rows);
        logic [9:0] d;
        d    = {1'b0, s} - y;
        f_on = (rows == 6'd0) || (rows >= 6'd32) || ({1'b0, d[8:0]} < {rows, 4'd0});
    endfunction

    // Zoom line wrap above size 32: zl mod 2 (zy + 1), as 2 ((zl >> 1) mod (zy + 1)) +
    // zl[0], by a restoring division.
    function automatic logic [7:0] f_wrap(input logic [7:0] zl, input logic [7:0] zy);
        logic [8:0] d;
        logic [8:0] r;
        d = {1'b0, zy} + 9'd1;
        r = 9'd0;
        for (int i = 7; i >= 1; i--) begin
            r = {r[7:0], zl[i]};
            if (r >= d) r = r - d;
        end
        f_wrap = {r[6:0], zl[0]};
    endfunction

    // Color of pixel p (0-15) of a C ROM row.
    function automatic logic [3:0] f_pix(input logic [63:0] row, input logic [3:0] p);
        logic [31:0] h;
        h     = p[3] ? row[63:32] : row[31:0];
        f_pix = {h[24 + p[2:0]], h[8 + p[2:0]], h[16 + p[2:0]], h[p[2:0]]};
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals: lines
    logic         r_start;                      // First clock of a line
    logic         r_ract;                       // Drawing a line now
    logic         r_rpar;                       // Line drawn: parity
    logic [ 8:0]  r_rs;                         // Line drawn: scanline
    logic         r_late;                       // o_late
    // Parser
    logic         r_pact;                       // Parsing a line now
    logic         r_ppar;                       // Line parsed: parity
    logic [ 8:0]  r_ps;                         // Line parsed: scanline
    logic [ 8:0]  r_pn;                         // Next sprite to read
    logic         r_pv;                         // A SCB3 word comes this clock
    logic [ 8:0]  r_pq;                         // ... for this sprite
    logic [ 9:0]  r_py;                         // Last block's Y'
    logic [ 5:0]  r_prows;                      // Last block's size
    logic [ 6:0]  r_cnt [0:1];                  // Sprites listed, even and odd lines
    logic [ 8:0]  r_list [0:255];               // Lists: {parity, slot}
    logic [ 8:0]  r_list_q;                     // Entry read
    // Attribute stage
    astate_t      r_ast;                        // State
    logic [ 6:0]  r_slot;                       // Slot
    logic [ 8:0]  r_e;                          // Its sprite
    logic [15:0]  r_yc;                         // SCB3
    logic [15:0]  r_zc;                         // SCB2
    logic [ 8:0]  r_x;                          // Block state: X
    logic [ 3:0]  r_zx;                         // Horizontal shrink
    logic [ 9:0]  r_y;                          // Y'
    logic [ 7:0]  r_zy;                         // Vertical shrink
    logic [ 5:0]  r_rows;                       // Size
    logic [ 7:0]  r_zl;                         // Zoom line
    logic         r_inv;                        // Inverted
    logic [ 4:0]  r_tile;                       // Tile in the sprite
    logic [ 3:0]  r_row;                        // Row in the tile
    logic [15:0]  r_code_lo;                    // Tile number 15-0
    logic [23:0]  r_ha;                         // Hand-off: C ROM row
    logic [ 7:0]  r_hpal;                       // Palette
    logic         r_hflip;                      // Horizontal flip
    logic [ 8:0]  r_hx;                         // X
    logic [ 3:0]  r_hzx;                        // Horizontal shrink
    // C ROM stage
    bstate_t      r_bst;                        // State
    logic         r_bstale;                     // The row belongs to a line ended
    logic [23:0]  r_ba;                         // Row address
    logic [ 7:0]  r_bpal;
    logic         r_bflip;
    logic [ 8:0]  r_bx;
    logic [ 3:0]  r_bzx;
    logic [63:0]  r_bdat;                       // Row
    // Draw stage
    logic         r_cbusy;                      // Drawing
    logic [ 2:0]  r_ci;                         // Pixel pair 0-7
    logic [ 8:0]  r_cp;                         // Next position
    logic [ 7:0]  r_cpal;
    logic         r_cflip;
    logic [ 3:0]  r_czx;
    logic [63:0]  r_cdat;
    // Output
    logic         r_de;
    logic         r_opaque;
    logic [11:0]  r_idx;

    // Combinational signals
    logic         c_eol;                        // Last clock of a line
    logic [ 8:0]  c_rline;                      // Line to draw, from the new line
    logic [ 8:0]  c_pline;                      // Line to parse
    logic         c_ruse;                       // The renderer reads the fast VRAM
    logic [10:0]  c_radr;                       // ... at this address
    logic         c_pissue;                     // The parser reads the fast VRAM
    logic [ 9:0]  c_pny;                        // Parser: block Y' with this word
    logic [ 5:0]  c_pnrows;                     // Parser: block size with this word
    logic         c_plist;                      // List this sprite
    logic [ 8:0]  c_e;                          // Slot's sprite
    logic [ 8:0]  c_nx;                         // Chain: new X
    logic         c_skip;                       // Slot skipped
    logic [ 8:0]  c_sl;                         // Sprite line
    logic [ 7:0]  c_zl0;                        // Zoom line before the wrap
    logic [ 7:0]  c_zlw;                        // Wrapped
    logic [ 7:0]  c_zl;                         // Zoom line
    logic         c_inv;                        // Inverted
    logic [ 7:0]  c_lo;                         // LO byte
    logic [19:0]  c_code;                       // Tile number with auto-animation
    logic         c_bload;                      // The C ROM stage takes the hand-off
    logic         c_cload;                      // The draw stage takes the row
    logic         c_busy;                       // The line drawn is not finished
    logic [ 3:0]  c_j0;                         // Pixels of this pair, in screen order
    logic [ 3:0]  c_j1;
    logic         c_s0;                         // Kept by the shrink
    logic         c_s1;
    logic [ 3:0]  c_k0;                         // Source pixels
    logic [ 3:0]  c_k1;
    logic [ 3:0]  c_col0;                       // Colors
    logic [ 3:0]  c_col1;
    logic [ 8:0]  c_p0;                         // Positions
    logic [ 8:0]  c_p1;
    logic         c_w0;                         // Written
    logic         c_w1;
    logic         c_we [0:1];                   // Line buffer writes, even and odd x
    logic [ 8:0]  c_wa [0:1];
    logic [15:0]  c_wd [0:1];
    logic         c_line_act;                   // Showing an active line
    logic         c_de;                         // This pixel is active
    logic [ 8:0]  c_dx;                         // Its x
    logic [ 8:0]  c_da;                         // Its line buffer address
    logic [15:0]  c_lb_q [0:1];                 // Line buffer words, even and odd x
    logic [15:0]  c_lb;                         // This pixel's

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_eol    = i_ce_pix && (i_hcnt == H_END);
    assign c_rline  = i_line + 9'd1;
    assign c_pline  = i_line + 9'd2;

    // Fast VRAM: the renderer first, the parser in the other clocks.
    always_comb begin : FAST_PORT
        c_ruse = 1'b1;
        case (r_ast)
            A_SCB3:  c_radr = {SCB3, c_e};
            A_SCB2:  c_radr = {SCB2, r_e};
            A_SCB4:  c_radr = {SCB4, r_e};
            default: begin c_radr = {SCB3, c_e}; c_ruse = 1'b0; end
        endcase
    end : FAST_PORT

    assign c_pissue = r_pact && !r_start && !c_ruse && (r_pn < SPRITES) && (r_cnt[r_ppar] < SLOTS);
    assign o_vf_adr = c_ruse ? c_radr : {SCB3, r_pn};
    assign c_pny    = i_vf_dat[6] ? r_py : 10'h200 - {1'b0, i_vf_dat[15:7]};
    assign c_pnrows = i_vf_dat[6] ? r_prows : i_vf_dat[5:0];
    assign c_plist  = r_pv && (c_pnrows != 6'd0) && f_on(r_ps, c_pny, c_pnrows) && (r_cnt[r_ppar] < SLOTS);

    // Attribute stage.
    assign c_e      = (r_slot < r_cnt[r_rpar]) ? r_list_q : 9'd0;
    assign c_nx     = r_x + {5'd0, r_zx} + 9'd1;
    assign c_skip   = ((r_x >= 9'h140) && (r_x <= 9'h1F0)) || !f_on(r_rs, r_y, r_rows);
    assign c_sl     = 9'({1'b0, r_rs} - r_y);
    assign c_zl0    = c_sl[7:0] ^ {8{c_sl[8]}};
    assign c_zlw    = f_wrap(c_zl0, r_zy);
    always_comb begin : ZOOM_LINE
        c_zl  = c_zl0;
        c_inv = c_sl[8];
        if (r_rows > 6'd32) begin
            if (c_zlw > r_zy) begin
                c_zl  = 8'({r_zy, 1'b1} - {1'b0, c_zlw});
                c_inv = !c_sl[8];
            end
            else
                c_zl  = c_zlw;
        end
    end : ZOOM_LINE
    assign c_lo     = f_lo(r_zy, r_zl);
    always_comb begin : CODE
        c_code = {i_vs_dat[7:4], r_code_lo};
        if (!i_auto_anim_off) begin
            if (i_vs_dat[3])      c_code[2:0] = i_auto_anim;
            else if (i_vs_dat[2]) c_code[1:0] = i_auto_anim[1:0];
        end
    end : CODE
    assign o_vs_adr = {r_e, r_tile, (r_ast == A_SCB1O)};

    // C ROM and draw stages.
    assign c_bload    = (r_ast == A_HAND) && (r_bst == B_IDLE);
    assign c_cload    = !r_cbusy && (((r_bst == B_WAIT) && i_crom_ack && !r_bstale) || (r_bst == B_HOLD));
    assign c_busy     = r_ract && ((r_ast != A_DONE) || (r_bst != B_IDLE) || r_cbusy);
    assign o_crom_req = (r_bst == B_REQ);
    assign o_crom_adr = r_ba;

    assign c_j0   = {r_ci, 1'b0};
    assign c_j1   = {r_ci, 1'b1};
    assign c_s0   = ZOOM_X[r_czx][4'd15 - c_j0];
    assign c_s1   = ZOOM_X[r_czx][4'd15 - c_j1];
    assign c_k0   = r_cflip ? 4'd15 - c_j0 : c_j0;
    assign c_k1   = r_cflip ? 4'd15 - c_j1 : c_j1;
    assign c_col0 = f_pix(r_cdat, c_k0);
    assign c_col1 = f_pix(r_cdat, c_k1);
    assign c_p0   = r_cp;
    assign c_p1   = r_cp + {8'd0, c_s0};
    assign c_w0   = r_cbusy && c_s0 && (c_col0 != 4'd0) && (c_p0 < X_VIS);
    assign c_w1   = r_cbusy && c_s1 && (c_col1 != 4'd0) && (c_p1 < X_VIS);

    // Kept pixels in a row land on consecutive positions, so the two of a pair fall on
    // different line buffers.
    always_comb begin : LB_WRITE
        for (int b = 0; b < 2; b++) begin
            c_we[b] = 1'b0;
            c_wa[b] = 9'd0;
            c_wd[b] = 16'd0;
        end
        if (c_w0) begin
            c_we[c_p0[0]] = 1'b1;
            c_wa[c_p0[0]] = {r_rpar, c_p0[8:1]};
            c_wd[c_p0[0]] = {4'd0, r_cpal, c_col0};
        end
        if (c_w1) begin
            c_we[c_p1[0]] = 1'b1;
            c_wa[c_p1[0]] = {r_rpar, c_p1[8:1]};
            c_wd[c_p1[0]] = {4'd0, r_cpal, c_col1};
        end
    end : LB_WRITE

    // Display: the word at this pixel was read in the clock before the enable.
    assign c_line_act = (i_line >= L_FIRST) && (i_line <= L_LAST);
    assign c_de       = c_line_act && (i_hcnt >= H_FIRST) && (i_hcnt <= H_LAST);
    assign c_dx       = i_hcnt - H_FIRST;
    assign c_da       = {i_line[0], c_dx[8:1]};
    assign c_lb       = c_lb_q[c_dx[0]];

    assign o_de     = r_de;
    assign o_opaque = r_opaque;
    assign o_idx    = r_idx;
    assign o_late   = r_late;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : LINES
        if (!i_rst_n) begin
            r_start <= 1'b0;
            r_ract  <= 1'b0;
            r_rpar  <= 1'b0;
            r_rs    <= 9'd0;
            r_late  <= 1'b0;
        end
        else begin
            r_start <= c_eol;
            r_late  <= r_start && c_busy;
            if (r_start) begin
                r_ract <= (c_rline >= L_FIRST) && (c_rline <= L_LAST);
                r_rpar <= c_rline[0];
                r_rs   <= c_rline - 9'h100;
            end
        end
    end : LINES

    always_ff @(posedge i_clk) begin : PARSER
        if (!i_rst_n) begin
            r_pact  <= 1'b0;
            r_ppar  <= 1'b0;
            r_ps    <= 9'd0;
            r_pn    <= 9'd0;
            r_pv    <= 1'b0;
            r_pq    <= 9'd0;
            r_py    <= 10'd0;
            r_prows <= 6'd0;
            r_cnt[0] <= 7'd0;
            r_cnt[1] <= 7'd0;
        end
        else if (r_start) begin
            r_pact  <= (c_pline >= L_FIRST) && (c_pline <= L_LAST);
            r_ppar  <= c_pline[0];
            r_ps    <= c_pline - 9'h100;
            r_pn    <= 9'd0;
            r_pv    <= 1'b0;
            r_py    <= 10'd0;
            r_prows <= 6'd0;
            if ((c_pline >= L_FIRST) && (c_pline <= L_LAST))
                r_cnt[c_pline[0]] <= 7'd0;
        end
        else begin
            r_pv <= c_pissue;
            r_pq <= r_pn;
            if (c_pissue)
                r_pn <= r_pn + 9'd1;
            if (r_pv) begin
                r_py    <= c_pny;
                r_prows <= c_pnrows;
            end
            if (c_plist)
                r_cnt[r_ppar] <= r_cnt[r_ppar] + 7'd1;
        end
    end : PARSER

    always_ff @(posedge i_clk) begin : LIST_RAM
        if (c_plist && !r_start)
            r_list[{r_ppar, r_cnt[r_ppar]}] <= r_pq;
        r_list_q <= r_list[{r_rpar, r_slot}];
    end : LIST_RAM

    always_ff @(posedge i_clk) begin : ATTRIBUTES
        if (!i_rst_n) begin
            r_ast     <= A_IDLE;
            r_slot    <= 7'd0;
            r_e       <= 9'd0;
            r_yc      <= 16'd0;
            r_zc      <= 16'd0;
            r_x       <= 9'd0;
            r_zx      <= 4'd0;
            r_y       <= 10'd0;
            r_zy      <= 8'd0;
            r_rows    <= 6'd0;
            r_zl      <= 8'd0;
            r_inv     <= 1'b0;
            r_tile    <= 5'd0;
            r_row     <= 4'd0;
            r_code_lo <= 16'd0;
            r_ha      <= 24'd0;
            r_hpal    <= 8'd0;
            r_hflip   <= 1'b0;
            r_hx      <= 9'd0;
            r_hzx     <= 4'd0;
        end
        else if (r_start) begin
            r_ast  <= ((c_rline >= L_FIRST) && (c_rline <= L_LAST)) ? A_LIST : A_IDLE;
            r_slot <= 7'd0;
            r_x    <= 9'd0;
            r_zx   <= 4'd0;
            r_y    <= 10'd0;
            r_zy   <= 8'd0;
            r_rows <= 6'd0;
        end
        else begin
            case (r_ast)
                A_IDLE, A_DONE: ;
                A_LIST:   r_ast <= A_SCB3;
                A_SCB3: begin
                    r_e   <= c_e;
                    r_ast <= A_SCB2;
                end
                A_SCB2: begin
                    r_yc  <= i_vf_dat;
                    r_ast <= A_SCB4;
                end
                A_SCB4: begin
                    r_zc  <= i_vf_dat;
                    r_ast <= A_CHAIN;
                end
                A_CHAIN: begin
                    if (r_yc[6]) begin
                        r_x  <= c_nx;
                        r_zx <= r_zc[11:8];
                    end
                    else begin
                        r_y    <= 10'h200 - {1'b0, r_yc[15:7]};
                        r_x    <= i_vf_dat[15:7];
                        r_zy   <= r_zc[7:0];
                        r_zx   <= r_zc[11:8];
                        r_rows <= r_yc[5:0];
                    end
                    r_ast <= A_TEST;
                end
                A_TEST: begin
                    r_zl  <= c_zl;
                    r_inv <= c_inv;
                    if (c_skip) begin
                        r_slot <= r_slot + 7'd1;
                        r_ast  <= (r_slot == SLOTS - 7'd1) ? A_DONE : A_LIST;
                    end
                    else
                        r_ast <= A_LO;
                end
                A_LO: begin
                    r_row  <= c_lo[3:0] ^ {4{r_inv}};
                    r_tile <= {1'b0, c_lo[7:4]} ^ {5{r_inv}};
                    r_ast  <= A_SCB1E;
                end
                A_SCB1E:  if (i_vs_gnt) r_ast <= A_SCB1E2;
                A_SCB1E2: begin
                    r_code_lo <= i_vs_dat;
                    r_ast     <= A_SCB1O;
                end
                A_SCB1O:  if (i_vs_gnt) r_ast <= A_ATTR;
                A_ATTR: begin
                    r_ha    <= {c_code, r_row ^ {4{i_vs_dat[1]}}};
                    r_hpal  <= i_vs_dat[15:8];
                    r_hflip <= i_vs_dat[0];
                    r_hx    <= r_x;
                    r_hzx   <= r_zx;
                    r_ast   <= A_HAND;
                end
                default: begin                  // A_HAND
                    if (c_bload) begin
                        r_slot <= r_slot + 7'd1;
                        r_ast  <= (r_slot == SLOTS - 7'd1) ? A_DONE : A_LIST;
                    end
                end
            endcase
        end
    end : ATTRIBUTES

    always_ff @(posedge i_clk) begin : CROM
        if (!i_rst_n) begin
            r_bst    <= B_IDLE;
            r_bstale <= 1'b0;
            r_ba     <= 24'd0;
            r_bpal   <= 8'd0;
            r_bflip  <= 1'b0;
            r_bx     <= 9'd0;
            r_bzx    <= 4'd0;
            r_bdat   <= 64'd0;
        end
        else begin
            case (r_bst)
                B_IDLE: begin
                    if (c_bload && !r_start) begin
                        r_ba     <= r_ha;
                        r_bpal   <= r_hpal;
                        r_bflip  <= r_hflip;
                        r_bx     <= r_hx;
                        r_bzx    <= r_hzx;
                        r_bstale <= 1'b0;
                        r_bst    <= B_REQ;
                    end
                end
                B_REQ:  r_bst <= B_WAIT;
                B_WAIT: begin
                    if (i_crom_ack) begin
                        r_bdat <= i_crom_dat;
                        r_bst  <= (r_bstale || c_cload || r_start) ? B_IDLE : B_HOLD;
                    end
                end
                default: begin                  // B_HOLD
                    if (c_cload || r_start)
                        r_bst <= B_IDLE;
                end
            endcase
            // A line ending drops the row: the acknowledge still comes, and is waited for.
            if (r_start && ((r_bst == B_REQ) || (r_bst == B_WAIT)))
                r_bstale <= 1'b1;
        end
    end : CROM

    always_ff @(posedge i_clk) begin : DRAW
        if (!i_rst_n) begin
            r_cbusy <= 1'b0;
            r_ci    <= 3'd0;
            r_cp    <= 9'd0;
            r_cpal  <= 8'd0;
            r_cflip <= 1'b0;
            r_czx   <= 4'd0;
            r_cdat  <= 64'd0;
        end
        else if (r_start)
            r_cbusy <= 1'b0;
        else if (c_cload) begin
            r_cbusy <= 1'b1;
            r_ci    <= 3'd0;
            r_cp    <= r_bx;
            r_cpal  <= r_bpal;
            r_cflip <= r_bflip;
            r_czx   <= r_bzx;
            r_cdat  <= (r_bst == B_HOLD) ? r_bdat : i_crom_dat;
        end
        else if (r_cbusy) begin
            r_cp <= r_cp + {8'd0, c_s0} + {8'd0, c_s1};
            r_ci <= r_ci + 3'd1;
            if (r_ci == 3'd7)
                r_cbusy <= 1'b0;
        end
    end : DRAW

    always_ff @(posedge i_clk) begin : PIXEL
        if (!i_rst_n) begin
            r_de     <= 1'b0;
            r_opaque <= 1'b0;
            r_idx    <= 12'd0;
        end
        else if (i_ce_pix) begin
            r_de     <= c_de;
            r_opaque <= c_de && (c_lb[3:0] != 4'd0);
            r_idx    <= c_lb[11:0];
        end
    end : PIXEL

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Line buffers, one for even x and one for odd: {line parity, x / 2}. Port A: the
    // draw stage writes the line drawn. Port B: the display reads the line shown and
    // clears each pixel at its enable.
    for (genvar b = 0; b < 2; b++) begin : gen_lb
        true_dual_port_memory
        #(  //-------------------------------------//------------------------------------
            // Parameters                          // Descriptions
            //-------------------------------------//------------------------------------
            .D                  ( 16            ), // {4'd0, palette, color}
            .N                  ( 512           ), // Two lines of 256 (160 used)
            .A                  ( 9             ), // {parity, x / 2}
            .REGISTERED         ( 1'b1          )) // Block-RAM reads
        u_lb                                       //------------------------------------
        (   //-------------------------------------//------------------------------------
            // Ports                               // Direction, width, description
            //-------------------------------------//------------------------------------
            .i_aclk             ( i_clk         ), // [I][1]  Master clock
            .i_arst_n           ( i_rst_n       ), // [I][1]  Unused (RESET_RDAT = 0)
            .i_aadr             ( c_wa[b]       ), // [I][9]  Draw address
            .i_aena             ( 1'b1          ), // [I][1]  Always enabled
            .i_awena            ( c_we[b]       ), // [I][1]  Draw write
            .i_awstrb           ( 2'b11         ), // [I][2]  Whole words
            .i_awdat            ( c_wd[b]       ), // [I][16] Pixel
            .o_ardat            (               ), // [O][16] Unused
            .i_bclk             ( i_clk         ), // [I][1]  Master clock
            .i_brst_n           ( i_rst_n       ), // [I][1]  Unused (RESET_RDAT = 0)
            .i_badr             ( c_da          ), // [I][9]  Display address
            .i_bena             ( 1'b1          ), // [I][1]  Always enabled
            .i_bwena            ( i_ce_pix && c_de && (c_dx[0] == 1'(b)) ), // [I][1] Clear
            .i_bwstrb           ( 2'b11         ), // [I][2]  Whole words
            .i_bwdat            ( 16'h0000      ), // [I][16] Cleared
            .o_brdat            ( c_lb_q[b]     )); // [O][16] Pixel shown
    end : gen_lb

endmodule : ng_sprite
`default_nettype wire
