//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_walk.sv
//  Module:      sprite_engine_walk
//  Description:
//      Goes through the sprites on a line, in the list's order, and through each one's dots
//      from left to right, one a clock (specification, sections 4 to 6 and 10). Setup takes
//      eight clocks a sprite and runs beside the walk: it reads the descriptor from the table
//      and cuts the box to the screen. Up to two sprites that are set up wait.
//
//      Three clocks behind each dot comes the address of its texel, for sprite_engine_cache:
//      the flips, then the texel's row times the bytes in a row, then its place in the row.
//      In a texture of blocks a row is one of blocks, and the texel's place is that in its
//      block. A dot outside the texture has no texel but is passed on all the same, since it
//      takes its clock.
//
//      Built so far is step 4: upright sprites at full size, so a dot's texel is its place in
//      the box. AFFINE, WRAP, MESH, the windows, PRI and COLL are not looked at. SMOOTH and
//      EDGE change nothing at full size. A sprite with an ALPHA under 16 or with ADD is walked
//      and its texture read, but it is not drawn.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_walk
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          LINE_SPRITES = 128,  // Sprites kept for a line
    parameter int          LW = $clog2(LINE_SPRITES)    // Bits of a place in a list (derived)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // A line or a frame begins: drop what is left
    input  wire            i_go,                // With i_stop: walk a line's sprites
    input  wire  [9:0]     i_line,              // The line
    input  wire  [10:0]    i_width,             // Dots a line
    input  wire            i_hold,              // No dots yet
    input  wire            i_ready,             // The dots move on
    output logic           o_left,              // There are dots still to come
    //------------------------------------------//---------------------------------------
    // The line's sprites, sprite_engine_find   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_rd_odd,            // Bit 0 of the line
    output logic [LW-1:0]  o_rd_place,          // Place in its list
    output logic [2:0]     o_rd_beat,           // Two of the descriptor's words
    input  wire  [LW:0]    i_rd_kept,           // Sprites in the list
    input  wire  [63:0]    i_rd_dat,            // The words, two clocks later
    //------------------------------------------//---------------------------------------
    // Dots, held while i_ready is low          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot of a sprite's box
    output logic           o_dot_last,          // The sprite's last
    output logic           o_dot_draw,          // It is in the texture, and may be drawn
    output logic           o_dot_read,          // Its texel has to be read
    output logic [31:3]    o_dot_adr,           // The 8 bytes its texel is in
    output logic [3:0]     o_dot_at,            // Where in them, in units of 4 bits
    output logic [2:0]     o_dot_format,        // The sprite's FORMAT,
    output logic           o_dot_key_off,       // KEY_OFF,
    output logic [5:0]     o_dot_bank,          // palette bank
    output logic [23:0]    o_dot_tint,          // and TINT, {R, G, B}
    output logic [9:0]     o_dot_x              // Its column
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] IDX4     = 3'd0;     // CTRL's FORMAT
    localparam logic [2:0] IDX8     = 3'd1;
    localparam logic [2:0] ARGB1555 = 3'd2;

    // Beats of a descriptor, two words each. All eight are read, for the build steps to come
    localparam logic [2:0] B_CTRL  = 3'd0;      // CTRL, LINK
    localparam logic [2:0] B_BOX   = 3'd1;      // XY, BOX
    localparam logic [2:0] B_TEX   = 3'd2;      // TEX_ADR, TEX_SIZE
    localparam logic [2:0] B_COLOR = 3'd3;      // TEX_ROW, COLOR
    localparam logic [2:0] B_LAST  = 3'd7;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // What a sprite's dots all have
        logic        draw;                      // Opaque, and not ADD
        logic [2:0]  format;
        logic        key_off;
        logic [5:0]  bank;
        logic [23:0] tint;
    } look_t;

    typedef struct packed {                     // Its texture
        logic        hflip;
        logic        vflip;
        logic        block;
        logic [9:0]  w;                         // Sizes, less one
        logic [9:0]  h;
        logic [31:3] adr;                       // TEX_ADR
        logic [15:3] row;                       // Bytes from a row to the next
    } texture_t;

    typedef struct packed {                     // A sprite's words, as they are read
        look_t       look;
        texture_t    tex;
        logic [15:0] x;                         // Signed
        logic [9:0]  dy;                        // How far the line is into the box
        logic [9:0]  box_w;                     // Less one
    } words_t;

    typedef struct packed {                     // A sprite that is set up
        look_t       look;
        texture_t    tex;
        logic [9:0]  dy;
        logic        off_left;                  // Its box begins left of the screen
        logic [9:0]  x;                         // Its first column there, if it doesn't
        logic [9:0]  skipped;                   // Columns left of the screen, if it does
        logic [16:0] right;                     // Its last column, signed
    } sprite_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_odd;                  // The line's lowest bit
    logic [9:0]         r_line;                 // The line
    logic               r_active;               // One is being walked
    logic [LW:0]        r_place;                // The sprite to read next
    logic [2:0]         r_beat;                 // Its beat
    logic [1:0]         r_waiting;              // Sprites being read or set up
    logic               r1_valid;               // Two clocks behind the address
    logic [2:0]         r1_beat;
    logic               r2_valid;
    logic [2:0]         r2_beat;
    logic               r_read;                 // All of r_words is there
    words_t             r_words;
    logic               r_ready;                // r_next is set up
    sprite_t            r_next;
    logic               r_walking;              // A sprite is being walked
    look_t              r_look;
    texture_t           r_tex;
    logic [9:0]         r_x;                    // The dot's column on the screen
    logic [9:0]         r_u;                    // And its place in the box
    logic [9:0]         r_v;
    logic [9:0]         r_last;                 // The last column on the screen
    logic               r_dot1_valid;           // Clock 1: the texel
    logic               r_dot1_last;
    logic               r_dot1_in;              // It is in the texture
    logic [9:0]         r_dot1_u;               // After the flips
    logic [9:0]         r_dot1_v;
    logic [9:0]         r_dot1_x;
    look_t              r_dot1_look;
    logic               r_dot1_block;
    logic [31:3]        r_dot1_adr;
    logic [15:3]        r_dot1_row;
    logic               r_dot2_valid;           // Clock 2: the start of its row
    logic               r_dot2_last;
    logic               r_dot2_in;
    logic [31:3]        r_dot2_adr;
    logic [13:0]        r_dot2_at;              // From there, in units of 4 bits
    logic [9:0]         r_dot2_x;
    look_t              r_dot2_look;

    // Combinational signals
    logic               c_begin;                // Reading of a sprite begins
    logic               c_reading;              // A beat is asked for
    logic               c_set_up;               // r_words goes to r_next
    logic               c_take;                 // r_next goes to the walk
    logic               c_step;                 // The dot is given out
    sprite_t            c_next;                 // r_words set up
    logic [9:0]         c_row;                  // The texel's row, or row of blocks
    logic [13:0]        c_at;                   // Its place there, in units of 4 bits

    // Wire / connectivity signals
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused    = &{1'b0, i_rd_dat};     // Some of these are for later steps

    // Reading: a new sprite begins when one of the two places for those that wait is free
    assign c_begin     = r_active && (r_beat == B_CTRL) && (r_place < i_rd_kept) && (r_waiting != 2'd2);
    assign c_reading   = c_begin || (r_beat != B_CTRL);
    assign o_rd_odd    = r_odd;
    assign o_rd_place  = r_place[LW-1:0];
    assign o_rd_beat   = r_beat;

    assign c_set_up    = r_read && !r_ready;
    assign c_take      = r_ready && !r_walking;
    assign c_step      = r_walking && !i_hold && i_ready;

    always_comb begin : SET_UP
        c_next.look     = r_words.look;
        c_next.tex      = r_words.tex;
        c_next.dy       = r_words.dy;
        c_next.off_left = r_words.x[15];
        c_next.x        = r_words.x[9:0];
        c_next.skipped  = 10'd0 - r_words.x[9:0];   // The box is at most 1,024 wide
        c_next.right    = {r_words.x[15], r_words.x} + 17'(r_words.box_w);
    end : SET_UP

    // Where the texel is (section 5). A block is 64 units of 4 bits, whatever the format
    always_comb begin : PLACE
        if (!r_dot1_block) begin
            c_row = r_dot1_v;
            case (r_dot1_look.format)
                IDX4:     c_at = {4'd0, r_dot1_u};
                IDX8:     c_at = {3'd0, r_dot1_u, 1'd0};
                ARGB1555: c_at = {2'd0, r_dot1_u, 2'd0};
                default:  c_at = {1'd0, r_dot1_u, 3'd0};
            endcase
        end
        else
            case (r_dot1_look.format)
                IDX4: begin                     // 8 x 8 texels
                    c_row = {3'd0, r_dot1_v[9:3]};
                    c_at  = {1'd0, r_dot1_u[9:3], r_dot1_v[2:0], r_dot1_u[2:0]};
                end
                IDX8: begin                     // 8 x 4
                    c_row = {2'd0, r_dot1_v[9:2]};
                    c_at  = {1'd0, r_dot1_u[9:3], r_dot1_v[1:0], r_dot1_u[2:0], 1'd0};
                end
                ARGB1555: begin                 // 4 x 4
                    c_row = {2'd0, r_dot1_v[9:2]};
                    c_at  = {r_dot1_u[9:2], r_dot1_v[1:0], r_dot1_u[1:0], 2'd0};
                end
                default: begin                  // 4 x 2
                    c_row = {1'd0, r_dot1_v[9:1]};
                    c_at  = {r_dot1_u[9:2], r_dot1_v[0], r_dot1_u[1:0], 3'd0};
                end
            endcase
    end : PLACE

    assign o_left      = (r_active && (r_place < i_rd_kept)) || (r_waiting != 2'd0) || r_walking ||
                         r_dot1_valid || r_dot2_valid || o_dot_valid;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n) begin
            r_active  <= 1'b0;
            r_odd     <= 1'b0;
            r_line    <= '0;
            r_place   <= '0;
            r_beat    <= '0;
            r_waiting <= '0;
            r1_valid  <= 1'b0;
            r2_valid  <= 1'b0;
            r_read    <= 1'b0;
            r_ready   <= 1'b0;
            r_walking <= 1'b0;
        end
        else if (i_stop) begin
            r_active  <= i_go;
            r_odd     <= i_line[0];
            r_line    <= i_line;
            r_place   <= '0;
            r_beat    <= '0;
            r_waiting <= '0;
            r1_valid  <= 1'b0;
            r2_valid  <= 1'b0;
            r_read    <= 1'b0;
            r_ready   <= 1'b0;
            r_walking <= 1'b0;
        end
        else begin
            if (c_reading) r_beat <= r_beat + 3'd1;
            if (r_beat == B_LAST) r_place <= r_place + (LW+1)'(1);
            r_waiting <= r_waiting + 2'(c_begin) - 2'(c_take);
            r1_valid  <= c_reading;
            r2_valid  <= r1_valid;
            r_read    <= (r2_valid && (r2_beat == B_LAST)) || (r_read && !c_set_up);
            r_ready   <= c_set_up || (r_ready && !c_take);
            if (c_take) r_walking <= 1'b1;
            else if (c_step && (r_x == r_last)) r_walking <= 1'b0;
        end
    end : CONTROL

    always_ff @(posedge i_clk) begin : DOTS
        if (!i_rst_n || i_stop) begin
            r_dot1_valid <= 1'b0;
            r_dot2_valid <= 1'b0;
            o_dot_valid  <= 1'b0;
        end
        else if (i_ready) begin
            r_dot1_valid <= c_step;
            r_dot2_valid <= r_dot1_valid;
            o_dot_valid  <= r_dot2_valid;
        end
    end : DOTS

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : SETUP_DATA
        r1_beat <= r_beat;
        r2_beat <= r1_beat;
        if (r2_valid) begin
            case (r2_beat)
                B_CTRL: begin
                    r_words.tex.hflip    <= i_rd_dat[5];
                    r_words.tex.vflip    <= i_rd_dat[6];
                    r_words.tex.block    <= i_rd_dat[11];
                    r_words.look.format  <= i_rd_dat[10:8];
                    r_words.look.key_off <= i_rd_dat[13];
                    r_words.look.draw    <= !i_rd_dat[14];
                end
                B_BOX: begin
                    r_words.x        <= i_rd_dat[15:0];
                    r_words.dy       <= r_line - i_rd_dat[25:16];
                    r_words.box_w    <= i_rd_dat[41:32];
                end
                B_TEX: begin
                    r_words.tex.adr  <= i_rd_dat[31:3];
                    r_words.tex.w    <= i_rd_dat[41:32];
                    r_words.tex.h    <= i_rd_dat[57:48];
                end
                B_COLOR: begin
                    r_words.tex.row   <= i_rd_dat[15:3];
                    r_words.look.bank <= i_rd_dat[21:16];
                    r_words.look.tint <= i_rd_dat[55:32];
                    r_words.look.draw <= r_words.look.draw && i_rd_dat[60];
                end
                default: ;
            endcase
        end
        if (c_set_up) r_next <= c_next;
        if (c_take) begin
            r_look <= r_next.look;
            r_tex  <= r_next.tex;
            r_v    <= r_next.dy;
            r_x    <= r_next.off_left ? 10'd0 : r_next.x;
            r_u    <= r_next.off_left ? r_next.skipped : 10'd0;
            r_last <= ($signed(r_next.right) >= $signed({6'd0, i_width})) ? 10'(i_width - 11'd1)
                                                                         : r_next.right[9:0];
        end
        else if (c_step) begin
            r_x <= r_x + 10'd1;
            r_u <= r_u + 10'd1;
        end
    end : SETUP_DATA

    // The low two bits of an address and a row don't count with blocks
    always_ff @(posedge i_clk) begin : DOT_DATA
        if (i_ready) begin
            r_dot1_last   <= (r_x == r_last);
            r_dot1_in     <= (r_u <= r_tex.w) && (r_v <= r_tex.h);
            r_dot1_u      <= r_tex.hflip ? r_tex.w - r_u : r_u;
            r_dot1_v      <= r_tex.vflip ? r_tex.h - r_v : r_v;
            r_dot1_x      <= r_x;
            r_dot1_look   <= r_look;
            r_dot1_block  <= r_tex.block;
            r_dot1_adr    <= {r_tex.adr[31:5], r_tex.adr[4:3] & {2{!r_tex.block}}};
            r_dot1_row    <= {r_tex.row[15:5], r_tex.row[4:3] & {2{!r_tex.block}}};

            r_dot2_last   <= r_dot1_last;
            r_dot2_in     <= r_dot1_in;
            r_dot2_adr    <= r_dot1_adr + 29'(c_row) * 29'(r_dot1_row);
            r_dot2_at     <= c_at;
            r_dot2_x      <= r_dot1_x;
            r_dot2_look   <= r_dot1_look;

            o_dot_last    <= r_dot2_last;
            o_dot_draw    <= r_dot2_in && r_dot2_look.draw;
            o_dot_read    <= r_dot2_in && !r_dot2_look.format[2];
            o_dot_adr     <= r_dot2_adr + 29'(r_dot2_at[13:4]);
            o_dot_at      <= r_dot2_at[3:0];
            o_dot_format  <= r_dot2_look.format;
            o_dot_key_off <= r_dot2_look.key_off;
            o_dot_bank    <= r_dot2_look.bank;
            o_dot_tint    <= r_dot2_look.tint;
            o_dot_x       <= r_dot2_x;
        end
    end : DOT_DATA

endmodule : sprite_engine_walk
`default_nettype wire
