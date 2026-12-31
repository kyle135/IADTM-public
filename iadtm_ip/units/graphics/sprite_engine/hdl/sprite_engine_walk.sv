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
//      eight clocks a sprite and runs beside the walk: it reads the descriptor from the table,
//      cuts the box to the screen and works out where in the texture the line's first dot is.
//      One multiplier does its four products in turn. Up to two sprites that are set up wait.
//
//      From dot to dot A is added to U and C to V, so a size, a turn or a slant costs nothing
//      more. For an upright sprite at full size the loader has put steps of 1 in the table.
//
//      With SMOOTH a dot has up to four texels, two columns by two rows, and where it falls
//      between them, FX and FY. Half a texel is taken off U and V in the setup, so the upper
//      left one is what is before the point. A sharp dot is one whose FX and FY are 0: it has
//      the upper left texel alone.
//
//      Four clocks behind each dot come the addresses of its texels, for sprite_engine_cache:
//      which columns and rows; WRAP, EDGE and the flips; the two rows times the bytes in a row;
//      then the places in them. In a texture of blocks a row is one of blocks, and a texel's
//      place is that in its block. A dot outside the texture has no texel but is passed on all
//      the same, since it takes its clock.
//
//      A sprite's ALPHA, ADD, PRI and COLL go along with its dots. One with ALPHA 0 is walked as
//      well and its texture read, though nothing of it is seen: it may be there to collide with.
//
//      A dot that its sprite's window or MESH hides goes on like one outside the texture: it takes
//      its clock but has no texel, so nothing is read for it. The windows are taken over when a
//      line begins, and which of them the line goes through is worked out then.
//
//      A sprite with WAVE starts as much further to the right as the line table says for the
//      line. That is settled when XY is read; from there on it is like any other.
//
//  Date:        2026-12-31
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
    input  wire  [159:0]   i_windows,           // With i_go: WIN0_MIN, WIN0_MAX and so on, {Y, X}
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
    input  wire  [10:0]    i_rd_shift,          // The line's shift to the right, signed
    input  wire  [63:0]    i_rd_dat,            // The words, two clocks later
    //------------------------------------------//---------------------------------------
    // Dots, held while i_ready is low          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot of a sprite's box
    output logic           o_dot_last,          // The sprite's last
    output logic [3:0]     o_dot_has,           // Which of its four texels count: upper left and
                                                // right, lower left and right
    output logic           o_dot_read,          // They have to be read
    output logic [131:0]   o_dot_place,         // Where each is, in units of 4 bits
    output logic [1:0]     o_dot_low,           // The lowest bit of the upper and the lower row
    output logic           o_dot_apart,         // Left and right aren't neighbours in the texture
    output logic [7:0]     o_dot_fx,            // How far the dot is from left to right
    output logic [7:0]     o_dot_fy,            // and from upper to lower, in 256ths
    output logic [2:0]     o_dot_format,        // The sprite's FORMAT,
    output logic           o_dot_key_off,       // KEY_OFF,
    output logic [5:0]     o_dot_bank,          // palette bank,
    output logic [23:0]    o_dot_tint,          // TINT, {R, G, B},
    output logic [2:0]     o_dot_mix,           // MIX,
    output logic [4:0]     o_dot_level,         // ALPHA, 0 to 16,
    output logic           o_dot_add,           // ADD
    output logic [2:0]     o_dot_pri,           // PRI
    output logic [2:0]     o_dot_coll,          // and COLL
    output logic [9:0]     o_dot_x              // Its column
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] IDX4     = 3'd0;     // CTRL's FORMAT
    localparam logic [2:0] IDX8     = 3'd1;
    localparam logic [2:0] ARGB1555 = 3'd2;

    // Beats of a descriptor, two words each, in the order in which they are read: first what the
    // products need. The loader has used up the last beat, ANIM; it is read so that the setup has
    // the clock in which the last product is added
    localparam logic [2:0] R_BOX   = 3'd0;      // XY, BOX
    localparam logic [2:0] R_AB    = 3'd1;      // A, B
    localparam logic [2:0] R_CD    = 3'd2;      // C, D
    localparam logic [2:0] R_UV    = 3'd3;      // U0, V0
    localparam logic [2:0] R_CTRL  = 3'd4;      // CTRL, LINK
    localparam logic [2:0] R_TEX   = 3'd5;      // TEX_ADR, TEX_SIZE
    localparam logic [2:0] R_COLOR = 3'd6;      // TEX_ROW, COLOR
    localparam logic [2:0] R_LAST  = 3'd7;      // ANIM_STEP, ANIM

    localparam int UW = 33;                     // Bits of U and V, 16 of them behind the point.
                                                // A sum can be longer by one, but what is cut off
                                                // then never brings it into a texture

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // What a sprite's dots all have
        logic [2:0]  format;
        logic        key_off;
        logic [5:0]  bank;
        logic [23:0] tint;
        logic [2:0]  mix;                       // MIX
        logic [4:0]  level;                     // ALPHA, 0 to 16
        logic        add;
        logic [2:0]  pri;
        logic [2:0]  coll;                      // COLL
    } look_t;

    typedef struct packed {                     // Its texture
        logic        hflip;
        logic        vflip;
        logic        block;
        logic        wrap;
        logic        smooth;
        logic        edge_;                     // EDGE. It changes nothing for a sharp sprite
        logic [9:0]  w;                         // Sizes, less one
        logic [9:0]  h;
        logic [31:3] adr;                       // TEX_ADR
        logic [15:3] row;                       // Bytes from a row to the next
    } texture_t;

    typedef struct packed {                     // What hides some of its dots
        logic        mesh;                      // MESH: those with x + y odd
        logic [1:0]  win;                       // WIN
        logic        win_en;                    // WIN_EN: those outside the window,
        logic        win_out;                   // WIN_OUT: or those inside
    } hide_t;

    typedef struct packed {                     // A place in the texture, and the way through it
        logic [21:0]   a;                       // The steps to the right, signed
        logic [21:0]   c;
        logic [UW-1:0] u;                       // Signed; for a smooth sprite half a texel less,
        logic [UW-1:0] v;                       // once it is set up
    } step_t;

    typedef struct packed {                     // A sprite's words, as they are read
        look_t       look;
        hide_t       hide;
        texture_t    tex;
        step_t       at;                        // Of the line's first dot on the screen
        logic [21:0] b;                         // The steps down
        logic [21:0] d;
        logic [15:0] x;                         // Signed
        logic [9:0]  dx;                        // Columns left of the screen
        logic [9:0]  dy;                        // How far the line is into the box
        logic [9:0]  box_w;                     // Less one
    } words_t;

    typedef struct packed {                     // A sprite that is set up
        look_t       look;
        hide_t       hide;
        texture_t    tex;
        step_t       at;
        logic [9:0]  x;                         // Its first column on the screen
        logic [16:0] right;                     // Its last column, signed
    } sprite_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_odd;                  // The line's lowest bit
    logic [9:0]         r_line;                 // The line
    logic [3:0]         r_win_rows;             // The windows it goes through
    logic [9:0]         r_win_first [0:3];      // Each one's first column
    logic [9:0]         r_win_last [0:3];       // and its last
    logic               r_active;               // One is being walked
    logic [LW:0]        r_place;                // The sprite to read next
    logic [2:0]         r_turn;                 // Which of its beats, in the order of R_BOX to R_LAST
    logic [1:0]         r_waiting;              // Sprites being read or set up
    logic               r1_valid;               // Two clocks behind the address
    logic [2:0]         r1_turn;
    logic               r2_valid;
    logic [2:0]         r2_turn;
    logic               r_read;                 // All of r_words is there
    words_t             r_words;
    logic [21:0]        r_mul_step;             // The multiplier: a step, signed,
    logic [9:0]         r_mul_dots;             // times so many dots,
    logic [31:0]        r_mul_out;              // and two registers
    logic [31:0]        r_product;
    logic               r_ready;                // r_next is set up
    sprite_t            r_next;
    logic               r_walking;              // A sprite is being walked
    look_t              r_look;
    hide_t              r_hide;
    texture_t           r_tex;
    logic [9:0]         r_x;                    // The dot's column on the screen
    step_t              r_at;                   // And its place in the texture
    logic [9:0]         r_last;                 // The last column on the screen
    logic               r_dot1_valid;           // Clock 1: the columns [0], [1], the rows [2], [3]
    logic               r_dot1_last;
    logic [9:0]         r_dot1_at [0:3];        // Before WRAP, EDGE and the flips
    logic [3:0]         r_dot1_in;              // In the texture
    logic               r_dot1_hidden;          // By the window or MESH
    logic [1:0]         r_dot1_near;            // Whether the nearest is the second, across and down
    logic [7:0]         r_dot1_fx;
    logic [7:0]         r_dot1_fy;
    logic [9:0]         r_dot1_x;
    look_t              r_dot1_look;
    texture_t           r_dot1_tex;
    logic               r_dot2_valid;           // Clock 2: the same after them
    logic               r_dot2_last;
    logic [9:0]         r_dot2_at [0:3];
    logic [3:0]         r_dot2_has;             // The texels that count
    logic [1:0]         r_dot2_apart;           // The two aren't neighbours, across and down
    logic [7:0]         r_dot2_fx;
    logic [7:0]         r_dot2_fy;
    logic [9:0]         r_dot2_x;
    look_t              r_dot2_look;
    logic               r_dot2_block;
    logic [31:3]        r_dot2_adr;
    logic [15:3]        r_dot2_row;
    logic               r_dot3_valid;           // Clock 3: where the rows start
    logic               r_dot3_last;
    logic [31:3]        r_dot3_adr [0:1];
    logic [13:0]        r_dot3_across [0:1];    // From there to a column, in units of 4 bits,
    logic [5:0]         r_dot3_down [0:1];      // and to a row in its block. They share no bit
    logic [3:0]         r_dot3_has;
    logic [1:0]         r_dot3_low;
    logic               r_dot3_apart;
    logic [7:0]         r_dot3_fx;
    logic [7:0]         r_dot3_fy;
    logic [9:0]         r_dot3_x;
    look_t              r_dot3_look;

    // Combinational signals
    logic [15:0]        c_x;                    // A box's first column, moved by WAVE
    logic               c_begin;                // Reading of a sprite begins
    logic               c_reading;              // A beat is asked for
    logic               c_set_up;               // r_words goes to r_next
    logic               c_take;                 // r_next goes to the walk
    logic               c_step;                 // The dot is given out
    sprite_t            c_next;                 // r_words set up
    logic               c_in_window;            // The dot is in its sprite's window
    logic               c_hidden;               // That or MESH hides it
    logic [UW-1:0]      c_product;              // r_product, as long as U and V
    logic [UW-17:0]     c_whole [0:1];          // U and V before the point
    logic [9:0]         c_size [0:1];           // The texture's sizes, less one
    logic [9:0]         c_size1 [0:1];          // The same a clock later
    logic [9:0]         c_masked [0:3];         // Columns and rows after WRAP or EDGE
    logic [9:0]         c_at [0:3];             // And after the flips
    logic [1:0]         c_apart;
    logic [3:0]         c_has;
    logic               c_near_in;              // The nearest texel is in the texture
    logic [9:0]         c_row [0:1];            // The texels' rows, or rows of blocks
    logic [13:0]        c_across [0:1];
    logic [5:0]         c_down [0:1];

    // Wire / connectivity signals
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused    = &{1'b0, i_rd_dat, r_dot1_tex};     // Not all of a descriptor counts here

    // Reading: a new sprite begins when one of the two places for those that wait is free
    assign c_begin     = r_active && (r_turn == R_BOX) && (r_place < i_rd_kept) && (r_waiting != 2'd2);
    assign c_reading   = c_begin || (r_turn != R_BOX);
    assign o_rd_odd    = r_odd;
    assign o_rd_place  = r_place[LW-1:0];
    always_comb begin : READ_ORDER
        case (r_turn)
            R_BOX:   o_rd_beat = 3'd1;
            R_AB:    o_rd_beat = 3'd4;
            R_CD:    o_rd_beat = 3'd5;
            R_UV:    o_rd_beat = 3'd6;
            R_CTRL:  o_rd_beat = 3'd0;
            R_TEX:   o_rd_beat = 3'd2;
            R_COLOR: o_rd_beat = 3'd3;
            default: o_rd_beat = 3'd7;
        endcase
    end : READ_ORDER

    assign c_set_up    = r_read && !r_ready;
    assign c_take      = r_ready && !r_walking;
    assign c_step      = r_walking && !i_hold && i_ready;

    always_comb begin : SET_UP
        c_next.look  = r_words.look;
        c_next.hide  = r_words.hide;
        c_next.tex   = r_words.tex;
        c_next.at    = r_words.at;
        if (r_words.tex.smooth) begin
            c_next.at.u = r_words.at.u - UW'(33'h8000);
            c_next.at.v = r_words.at.v - UW'(33'h8000);
        end
        c_next.x     = r_words.x[15] ? 10'd0 : r_words.x[9:0];
        c_next.right = {r_words.x[15], r_words.x} + 17'(r_words.box_w);
    end : SET_UP
    assign c_x         = i_rd_dat[15:0] + (i_rd_dat[63] ? {{5{i_rd_shift[10]}}, i_rd_shift} : 16'd0);
    assign c_product   = UW'($signed(r_product));

    // A window's border is inside (section 6). In one that ends before it starts there is nothing
    assign c_in_window = r_win_rows[r_hide.win] && (r_x >= r_win_first[r_hide.win]) &&
                         (r_x <= r_win_last[r_hide.win]);
    assign c_hidden    = (r_hide.win_en && (c_in_window == r_hide.win_out)) ||
                         (r_hide.mesh && (r_x[0] != r_odd));

    assign c_whole[0]  = r_at.u[UW-1:16];
    assign c_whole[1]  = r_at.v[UW-1:16];
    assign c_size[0]   = r_tex.w;
    assign c_size[1]   = r_tex.h;
    assign c_size1[0]  = r_dot1_tex.w;
    assign c_size1[1]  = r_dot1_tex.h;

    // Columns and rows (section 6): WRAP takes the low bits. With EDGE what is before the first
    // is the first, and what is after the last the last; when the nearest texel is in the
    // texture, only the left or upper one can be before, and only the other after.
    // The two of a pair are neighbours but where the texture repeats
    always_comb begin : COLUMNS_ROWS
        for (int i = 0; i < 4; i++) begin
            c_masked[i] = r_dot1_at[i];
            if (r_dot1_tex.wrap)    c_masked[i] = r_dot1_at[i] & c_size1[i/2];
            else if (!r_dot1_in[i]) c_masked[i] = (i % 2 == 0) ? 10'd0 : c_size1[i/2];
            c_at[i] = ((i < 2) ? r_dot1_tex.hflip : r_dot1_tex.vflip) ? c_size1[i/2] - c_masked[i] : c_masked[i];
        end
        for (int i = 0; i < 2; i++)
            c_apart[i] = r_dot1_tex.wrap && ({1'b0, c_masked[2*i+1]} != {1'b0, c_masked[2*i]} + 11'd1);
        c_near_in = r_dot1_in[{1'b0, r_dot1_near[0]}] && r_dot1_in[{1'b1, r_dot1_near[1]}];
        for (int i = 0; i < 4; i++)
            c_has[i] = !r_dot1_hidden &&
                       (r_dot1_tex.wrap || (r_dot1_tex.edge_ ? c_near_in : (r_dot1_in[i%2] && r_dot1_in[2+i/2]))) &&
                       ((i % 2 == 0) || (r_dot1_fx != 8'd0)) && ((i / 2 == 0) || (r_dot1_fy != 8'd0));
    end : COLUMNS_ROWS

    // Where a texel is (section 5). A block is 64 units of 4 bits, whatever the format
    always_comb begin : PLACE
        for (int i = 0; i < 2; i++) begin
            c_row[i]    = r_dot2_at[2+i];
            c_down[i]   = 6'd0;
            c_across[i] = 14'd0;
            if (!r_dot2_block)
                case (r_dot2_look.format)
                    IDX4:     c_across[i] = {4'd0, r_dot2_at[i]};
                    IDX8:     c_across[i] = {3'd0, r_dot2_at[i], 1'd0};
                    ARGB1555: c_across[i] = {2'd0, r_dot2_at[i], 2'd0};
                    default:  c_across[i] = {1'd0, r_dot2_at[i], 3'd0};
                endcase
            else
                case (r_dot2_look.format)
                    IDX4: begin                 // 8 x 8 texels
                        c_row[i]    = {3'd0, r_dot2_at[2+i][9:3]};
                        c_down[i]   = {r_dot2_at[2+i][2:0], 3'd0};
                        c_across[i] = {1'd0, r_dot2_at[i][9:3], 3'd0, r_dot2_at[i][2:0]};
                    end
                    IDX8: begin                 // 8 x 4
                        c_row[i]    = {2'd0, r_dot2_at[2+i][9:2]};
                        c_down[i]   = {r_dot2_at[2+i][1:0], 4'd0};
                        c_across[i] = {1'd0, r_dot2_at[i][9:3], 2'd0, r_dot2_at[i][2:0], 1'd0};
                    end
                    ARGB1555: begin             // 4 x 4
                        c_row[i]    = {2'd0, r_dot2_at[2+i][9:2]};
                        c_down[i]   = {r_dot2_at[2+i][1:0], 4'd0};
                        c_across[i] = {r_dot2_at[i][9:2], 2'd0, r_dot2_at[i][1:0], 2'd0};
                    end
                    default: begin              // 4 x 2
                        c_row[i]    = {1'd0, r_dot2_at[2+i][9:1]};
                        c_down[i]   = {r_dot2_at[2+i][0], 5'd0};
                        c_across[i] = {r_dot2_at[i][9:2], 1'd0, r_dot2_at[i][1:0], 3'd0};
                    end
                endcase
        end
    end : PLACE

    assign o_left      = (r_active && (r_place < i_rd_kept)) || (r_waiting != 2'd0) || r_walking ||
                         r_dot1_valid || r_dot2_valid || r_dot3_valid || o_dot_valid;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n) begin
            r_active  <= 1'b0;
            r_odd     <= 1'b0;
            r_line    <= '0;
            r_place   <= '0;
            r_turn    <= '0;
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
            r_turn    <= '0;
            r_waiting <= '0;
            r1_valid  <= 1'b0;
            r2_valid  <= 1'b0;
            r_read    <= 1'b0;
            r_ready   <= 1'b0;
            r_walking <= 1'b0;
        end
        else begin
            if (c_reading) r_turn <= r_turn + 3'd1;
            if (r_turn == R_LAST) r_place <= r_place + (LW+1)'(1);
            r_waiting <= r_waiting + 2'(c_begin) - 2'(c_take);
            r1_valid  <= c_reading;
            r2_valid  <= r1_valid;
            r_read    <= (r2_valid && (r2_turn == R_LAST)) || (r_read && !c_set_up);
            r_ready   <= c_set_up || (r_ready && !c_take);
            if (c_take) r_walking <= 1'b1;
            else if (c_step && (r_x == r_last)) r_walking <= 1'b0;
        end
    end : CONTROL

    always_ff @(posedge i_clk) begin : DOTS
        if (!i_rst_n || i_stop) begin
            r_dot1_valid <= 1'b0;
            r_dot2_valid <= 1'b0;
            r_dot3_valid <= 1'b0;
            o_dot_valid  <= 1'b0;
        end
        else if (i_ready) begin
            r_dot1_valid <= c_step;
            r_dot2_valid <= r_dot1_valid;
            r_dot3_valid <= r_dot2_valid;
            o_dot_valid  <= r_dot3_valid;
        end
    end : DOTS

    // The windows as they are when the line begins; what software writes later is for the next one
    always_ff @(posedge i_clk) begin : WINDOWS
        if (i_stop) begin
            for (int w = 0; w < 4; w++) begin
                r_win_rows[w]  <= (i_line >= i_windows[40*w+10 +: 10]) && (i_line <= i_windows[40*w+30 +: 10]);
                r_win_first[w] <= i_windows[40*w +: 10];
                r_win_last[w]  <= i_windows[40*w+20 +: 10];
            end
        end
    end : WINDOWS

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : SETUP_DATA
        r1_turn <= r_turn;
        r2_turn <= r1_turn;
        if (r2_valid) begin
            case (r2_turn)
                R_BOX: begin
                    r_words.x     <= c_x;
                    r_words.dx    <= c_x[15] ? 10'd0 - c_x[9:0] : 10'd0;  // At most 1,023
                    r_words.dy    <= r_line - i_rd_dat[25:16];
                    r_words.box_w <= i_rd_dat[41:32];
                end
                R_AB: begin
                    r_words.at.a  <= i_rd_dat[21:0];
                    r_words.b     <= i_rd_dat[53:32];
                end
                R_CD: begin
                    r_words.at.c  <= i_rd_dat[21:0];
                    r_words.d     <= i_rd_dat[53:32];
                end
                R_UV: begin
                    r_words.at.u  <= {i_rd_dat[31], i_rd_dat[31:0]};
                    r_words.at.v  <= {i_rd_dat[63], i_rd_dat[63:32]};
                end
                R_CTRL: begin
                    r_words.tex.hflip    <= i_rd_dat[5];
                    r_words.tex.vflip    <= i_rd_dat[6];
                    r_words.tex.block    <= i_rd_dat[11];
                    r_words.tex.wrap     <= i_rd_dat[12];
                    r_words.tex.smooth   <= i_rd_dat[26];
                    r_words.tex.edge_    <= i_rd_dat[27];
                    r_words.hide.mesh    <= i_rd_dat[15];
                    r_words.hide.win     <= i_rd_dat[23:22];
                    r_words.hide.win_en  <= i_rd_dat[24];
                    r_words.hide.win_out <= i_rd_dat[25];
                    r_words.look.format  <= i_rd_dat[10:8];
                    r_words.look.key_off <= i_rd_dat[13];
                    r_words.look.pri     <= i_rd_dat[18:16];
                    r_words.look.coll    <= i_rd_dat[21:19];
                    r_words.look.add     <= i_rd_dat[14];
                end
                R_TEX: begin
                    r_words.tex.adr <= i_rd_dat[31:3];
                    r_words.tex.w   <= i_rd_dat[41:32];
                    r_words.tex.h   <= i_rd_dat[57:48];
                end
                R_COLOR: begin
                    r_words.tex.row    <= i_rd_dat[15:3];
                    r_words.look.bank  <= i_rd_dat[21:16];
                    r_words.look.tint  <= i_rd_dat[55:32];
                    r_words.look.mix   <= i_rd_dat[63:61];
                    r_words.look.level <= i_rd_dat[60] ? 5'd16 : i_rd_dat[60:56];
                end
                default: ;
            endcase

            // U = U0 + A dx + B dy and V = V0 + C dx + D dy: a product goes in with each beat from
            // A's on, and is added three beats later
            case (r2_turn)
                R_AB:    r_mul_step <= i_rd_dat[21:0];
                R_CD:    r_mul_step <= r_words.b;
                R_UV:    r_mul_step <= r_words.at.c;
                default: r_mul_step <= r_words.d;
            endcase
            r_mul_dots <= ((r2_turn == R_AB) || (r2_turn == R_UV)) ? r_words.dx : r_words.dy;
            if ((r2_turn == R_CTRL) || (r2_turn == R_TEX))   r_words.at.u <= r_words.at.u + c_product;
            if ((r2_turn == R_COLOR) || (r2_turn == R_LAST)) r_words.at.v <= r_words.at.v + c_product;
        end
        r_mul_out <= $signed(r_mul_step) * $signed({1'b0, r_mul_dots});
        r_product <= r_mul_out;
        if (c_set_up) r_next <= c_next;
        if (c_take) begin
            r_look <= r_next.look;
            r_hide <= r_next.hide;
            r_tex  <= r_next.tex;
            r_at   <= r_next.at;
            r_x    <= r_next.x;
            r_last <= ($signed(r_next.right) >= $signed({6'd0, i_width})) ? 10'(i_width - 11'd1)
                                                                         : r_next.right[9:0];
        end
        else if (c_step) begin
            r_x    <= r_x + 10'd1;
            r_at.u <= r_at.u + UW'($signed(r_at.a));
            r_at.v <= r_at.v + UW'($signed(r_at.c));
        end
    end : SETUP_DATA

    // The low two bits of an address and a row don't count with blocks
    always_ff @(posedge i_clk) begin : DOT_DATA
        if (i_ready) begin
            // The second is one on, so it is in the texture where the first is before its last
            for (int i = 0; i < 2; i++) begin
                r_dot1_at[2*i]   <= c_whole[i][9:0];
                r_dot1_at[2*i+1] <= c_whole[i][9:0] + 10'd1;
                r_dot1_in[2*i]   <= (c_whole[i] <= (UW-16)'(c_size[i]));
                r_dot1_in[2*i+1] <= (c_whole[i] < (UW-16)'(c_size[i])) || (c_whole[i] == '1);
            end
            r_dot1_hidden <= c_hidden;
            r_dot1_last   <= (r_x == r_last);
            r_dot1_near   <= {2{r_tex.smooth}} & {r_at.v[15], r_at.u[15]};
            r_dot1_fx     <= r_tex.smooth ? r_at.u[15:8] : 8'd0;
            r_dot1_fy     <= r_tex.smooth ? r_at.v[15:8] : 8'd0;
            r_dot1_x      <= r_x;
            r_dot1_look   <= r_look;
            r_dot1_tex    <= r_tex;

            for (int i = 0; i < 4; i++) r_dot2_at[i] <= c_at[i];
            r_dot2_last   <= r_dot1_last;
            r_dot2_has    <= c_has;
            r_dot2_apart  <= c_apart;
            r_dot2_fx     <= r_dot1_fx;
            r_dot2_fy     <= r_dot1_fy;
            r_dot2_x      <= r_dot1_x;
            r_dot2_look   <= r_dot1_look;
            r_dot2_block  <= r_dot1_tex.block;
            r_dot2_adr    <= {r_dot1_tex.adr[31:5], r_dot1_tex.adr[4:3] & {2{!r_dot1_tex.block}}};
            r_dot2_row    <= {r_dot1_tex.row[15:5], r_dot1_tex.row[4:3] & {2{!r_dot1_tex.block}}};

            for (int i = 0; i < 2; i++) begin
                r_dot3_adr[i]    <= r_dot2_adr + 29'(c_row[i]) * 29'(r_dot2_row);
                r_dot3_across[i] <= c_across[i];
                r_dot3_down[i]   <= c_down[i];
            end
            r_dot3_last   <= r_dot2_last;
            r_dot3_has    <= r_dot2_has;
            r_dot3_low    <= {r_dot2_apart[1] ? !c_row[0][0] : c_row[1][0], c_row[0][0]};
            r_dot3_apart  <= r_dot2_apart[0];
            r_dot3_fx     <= r_dot2_fx;
            r_dot3_fy     <= r_dot2_fy;
            r_dot3_x      <= r_dot2_x;
            r_dot3_look   <= r_dot2_look;

            for (int i = 0; i < 4; i++) begin
                o_dot_place[33*i+4 +: 29] <= r_dot3_adr[i/2] +
                                             29'(r_dot3_across[i%2][13:4] | {8'd0, r_dot3_down[i/2][5:4]});
                o_dot_place[33*i +: 4]    <= r_dot3_across[i%2][3:0] | r_dot3_down[i/2][3:0];
            end
            o_dot_last    <= r_dot3_last;
            o_dot_has     <= r_dot3_has;
            o_dot_read    <= !r_dot3_look.format[2];
            o_dot_low     <= r_dot3_low;
            o_dot_apart   <= r_dot3_apart;
            o_dot_fx      <= r_dot3_fx;
            o_dot_fy      <= r_dot3_fy;
            o_dot_format  <= r_dot3_look.format;
            o_dot_key_off <= r_dot3_look.key_off;
            o_dot_bank    <= r_dot3_look.bank;
            o_dot_tint    <= r_dot3_look.tint;
            o_dot_mix     <= r_dot3_look.mix;
            o_dot_level   <= r_dot3_look.level;
            o_dot_add     <= r_dot3_look.add;
            o_dot_pri     <= r_dot3_look.pri;
            o_dot_coll    <= r_dot3_look.coll;
            o_dot_x       <= r_dot3_x;
        end
    end : DOT_DATA

endmodule : sprite_engine_walk
`default_nettype wire
