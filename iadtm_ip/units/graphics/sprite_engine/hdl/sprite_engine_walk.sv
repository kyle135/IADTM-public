//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_walk.sv
//  Module:      sprite_engine_walk
//  Description:
//      Goes through the sprites on a line, in the list's order, and through each one's dots
//      from left to right, one a clock (specification, sections 4 and 10). Setup takes eight
//      clocks a sprite and runs beside the walk: it reads the descriptor from the table and
//      cuts the box to the screen. Up to two sprites that are set up wait. Between two
//      sprites the walk leaves four clocks, so that dots of both never meet where they are
//      blended. A sprite so costs its dots on the screen plus four clocks, and at least eight.
//
//      Built so far is step 3: opaque SOLID sprites, upright. A dot past TEX_SIZE is walked
//      but not drawn. Sprites with a texture, an ALPHA under 16 or ADD are walked and not
//      drawn at all. AFFINE, WRAP, MESH, the windows, PRI and COLL are not looked at.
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
    // Dots                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot of a sprite's box
    output logic           o_dot_draw,          // It isn't clear
    output logic [9:0]     o_dot_x,             // Its column
    output logic [23:0]    o_dot_rgb            // Its colour, {R, G, B}
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] GAP   = 2'd3;        // Clocks between two sprites, less one
    localparam logic [2:0] SOLID = 3'd4;        // CTRL's FORMAT

    // Beats of a descriptor, two words each. All eight are read, for the build steps to come
    localparam logic [2:0] B_CTRL  = 3'd0;      // CTRL, LINK
    localparam logic [2:0] B_BOX   = 3'd1;      // XY, BOX
    localparam logic [2:0] B_TEX   = 3'd2;      // TEX_ADR, TEX_SIZE
    localparam logic [2:0] B_COLOR = 3'd3;      // TEX_ROW, COLOR
    localparam logic [2:0] B_LAST  = 3'd7;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // A sprite's words, as they are read
        logic        draw;                      // SOLID and opaque
        logic [15:0] x;                         // Signed
        logic [9:0]  dy;                        // How far the line is into the box
        logic [9:0]  box_w;                     // Sizes, less one
        logic [9:0]  tex_w;
        logic [9:0]  tex_h;
        logic [23:0] tint;
    } words_t;

    typedef struct packed {                     // A sprite that is set up
        logic        draw;                      // This line of it isn't clear
        logic        off_left;                  // Its box begins left of the screen
        logic [9:0]  x;                         // Its first column there, if it doesn't
        logic [9:0]  skipped;                   // Columns left of the screen, if it does
        logic [16:0] right;                     // Its last column, signed
        logic [9:0]  tex_w;
        logic [23:0] rgb;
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
    logic [1:0]         r_gap;                  // Clocks until the next one may come
    logic [9:0]         r_x;                    // The dot's column on the screen
    logic [9:0]         r_u;                    // And in the box
    logic [9:0]         r_last;                 // The last one on the screen
    logic [9:0]         r_tex_w;
    logic               r_draw;
    logic [23:0]        r_rgb;

    // Combinational signals
    logic               c_begin;                // Reading of a sprite begins
    logic               c_reading;              // A beat is asked for
    logic               c_set_up;               // r_words goes to r_next
    logic               c_take;                 // r_next goes to the walk
    logic               c_step;                 // The dot is given out
    sprite_t            c_next;                 // r_words set up

    // Wire / connectivity signals
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // What the arithmetic of section 7 makes of white with a TINT, opaque: T / 128 of 255,
    // to the nearest, and 255 from 80h on. It is 2T, and 1 less above 64
    function automatic logic [7:0] solid(input logic [7:0] t);
        return t[7] ? 8'hFF : {t[6:0], 1'b0} - 8'(t[6:0] > 7'd64);
    endfunction

    assign w_unused    = &{1'b0, i_rd_dat};     // Most of these are for later steps

    // Reading: a new sprite begins when one of the two places for those that wait is free
    assign c_begin     = r_active && (r_beat == B_CTRL) && (r_place < i_rd_kept) && (r_waiting != 2'd2);
    assign c_reading   = c_begin || (r_beat != B_CTRL);
    assign o_rd_odd    = r_odd;
    assign o_rd_place  = r_place[LW-1:0];
    assign o_rd_beat   = r_beat;

    assign c_set_up    = r_read && !r_ready;
    assign c_take      = r_ready && !r_walking && (r_gap == 2'd0);
    assign c_step      = r_walking && !i_hold;

    always_comb begin : SET_UP
        c_next.draw     = r_words.draw && (r_words.dy <= r_words.tex_h);
        c_next.off_left = r_words.x[15];
        c_next.x        = r_words.x[9:0];
        c_next.skipped  = 10'd0 - r_words.x[9:0];   // The box is at most 1,024 wide
        c_next.right    = {r_words.x[15], r_words.x} + 17'(r_words.box_w);
        c_next.tex_w    = r_words.tex_w;
        c_next.rgb      = {solid(r_words.tint[23:16]), solid(r_words.tint[15:8]), solid(r_words.tint[7:0])};
    end : SET_UP

    assign o_left      = (r_active && (r_place < i_rd_kept)) || (r_waiting != 2'd0) || r_walking;
    assign o_dot_valid = c_step;
    assign o_dot_draw  = r_draw && (r_u <= r_tex_w);
    assign o_dot_x     = r_x;
    assign o_dot_rgb   = r_rgb;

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
            r_gap     <= '0;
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
            r_gap     <= '0;
        end
        else begin
            if (c_reading) r_beat <= r_beat + 3'd1;
            if (r_beat == B_LAST) r_place <= r_place + (LW+1)'(1);
            r_waiting <= r_waiting + 2'(c_begin) - 2'(c_take);
            r1_valid  <= c_reading;
            r2_valid  <= r1_valid;
            r_read    <= (r2_valid && (r2_beat == B_LAST)) || (r_read && !c_set_up);
            r_ready   <= c_set_up || (r_ready && !c_take);
            if (r_gap != 2'd0) r_gap <= r_gap - 2'd1;
            if (c_take) r_walking <= 1'b1;
            else if (c_step && (r_x == r_last)) begin
                r_walking <= 1'b0;
                r_gap     <= GAP;
            end
        end
    end : CONTROL

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : DATA
        r1_beat <= r_beat;
        r2_beat <= r1_beat;
        if (r2_valid) begin
            case (r2_beat)
                B_CTRL:  r_words.draw <= (i_rd_dat[10:8] == SOLID) && !i_rd_dat[14];
                B_BOX: begin
                    r_words.x     <= i_rd_dat[15:0];
                    r_words.dy    <= r_line - i_rd_dat[25:16];
                    r_words.box_w <= i_rd_dat[41:32];
                end
                B_TEX: begin
                    r_words.tex_w <= i_rd_dat[41:32];
                    r_words.tex_h <= i_rd_dat[57:48];
                end
                B_COLOR: begin
                    r_words.tint  <= i_rd_dat[55:32];
                    r_words.draw  <= r_words.draw && i_rd_dat[60];
                end
                default: ;
            endcase
        end
        if (c_set_up) r_next <= c_next;
        if (c_take) begin
            r_x     <= r_next.off_left ? 10'd0 : r_next.x;
            r_u     <= r_next.off_left ? r_next.skipped : 10'd0;
            r_last  <= ($signed(r_next.right) >= $signed({6'd0, i_width})) ? 10'(i_width - 11'd1)
                                                                          : r_next.right[9:0];
            r_tex_w <= r_next.tex_w;
            r_draw  <= r_next.draw;
            r_rgb   <= r_next.rgb;
        end
        else if (c_step) begin
            r_x <= r_x + 10'd1;
            r_u <= r_u + 10'd1;
        end
    end : DATA

endmodule : sprite_engine_walk
`default_nettype wire
