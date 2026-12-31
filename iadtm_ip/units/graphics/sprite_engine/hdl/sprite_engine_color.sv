//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_color.sv
//  Module:      sprite_engine_color
//  Description:
//      From the 32 bits that each of a dot's four texels is in to the dot's colour
//      (specification, section 7): picks the texels, looks indices up in the palette, widens
//      15-bit colour, multiplies each by its own alpha, weighs the four by where the dot falls
//      between them, and multiplies by the sprite's TINT, or with MIX goes part of the way from
//      there to TINT. One dot a clock, and seven clocks from
//      i_dot_valid to o_dot_valid.
//
//      A texel's alpha is 0 to 256: 256 levels of it in ARGB8888, 16 in the palette. The filter
//      goes from left to right in the upper and the lower row, then from the one to the other:
//      a + (b - a) F / 256, twice, with every bit kept, so the result is that of the four
//      weights. Three things go through it: colour times alpha, alpha, and the alpha of what
//      covers, which leaves out palette entries with ADD. A clear texel is black with no alpha,
//      so it thins its neighbours out and leaves their colour alone. A sharp dot takes the same
//      way, with one texel that has all the weight.
//
//      A sprite with ADD covers nothing, and its ALPHA is left to sprite_engine_line. A dot
//      whose alpha comes to 0, or whose sprite has ALPHA 0, isn't drawn.
//
//      A dot counts for collisions when its nearest texel isn't clear, whatever the filter takes
//      from the others, and when its alpha isn't 0; its sprite's ALPHA doesn't matter.
//
//      Each texel has a palette of its own, all four written together over APB, at once: a dot
//      that is looked up later has the new colour.
//
//      Both are one sum: colour times GAIN, and alpha times FLAT, which are worked out from TINT
//      and MIX for each channel. Without MIX GAIN is TINT and FLAT is 0; with L eighths of the
//      way to go GAIN is 16 (8 - L) and FLAT is TINT times L, which counts 16 times.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_color
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Palette writes, sprite_engine_regs       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pal_wr,            // Write
    input  wire  [9:0]     i_pal_adr,           // Entry
    input  wire  [29:0]    i_pal_dat,           // {ADD, ALPHA, R, G, B}
    input  wire  [3:0]     i_pal_strb,          // Byte strobes
    //------------------------------------------//---------------------------------------
    // Dots in, sprite_engine_cache             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // A line or a frame begins: drop the dots
    output logic           o_left,              // There are dots still to come
    input  wire            i_dot_valid,         // A dot
    input  wire  [3:0]     i_dot_has,           // The texels that count: upper left and right,
                                                // lower left and right
    input  wire  [3:0]     i_dot_bad,           // Those that couldn't be read
    input  wire  [127:0]   i_dot_dat,           // The 32 bits that each is in
    input  wire  [11:0]    i_dot_at,            // Where in them, in units of 4 bits
    input  wire  [7:0]     i_dot_fx,            // How far it is from left to right
    input  wire  [7:0]     i_dot_fy,            // and from upper to lower, in 256ths
    input  wire  [2:0]     i_dot_format,        // CTRL's FORMAT
    input  wire            i_dot_key_off,       // Index 0 isn't clear
    input  wire  [5:0]     i_dot_bank,          // Palette bank of 16 colours
    input  wire  [23:0]    i_dot_tint,          // {R, G, B}
    input  wire  [2:0]     i_dot_mix,           // MIX: eighths of the way to TINT, 7 all of it; 0 none
    input  wire  [4:0]     i_dot_level,         // Its sprite's ALPHA, 0 to 16
    input  wire            i_dot_add,           // and ADD
    input  wire  [2:0]     i_dot_pri,           // Its sprite's PRI
    input  wire  [2:0]     i_dot_coll,          // and COLL
    input  wire  [9:0]     i_dot_x,             // Column
    //------------------------------------------//---------------------------------------
    // Dots out, sprite_engine_line             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot
    output logic           o_dot_draw,          // It is drawn, if PRI lets it
    output logic           o_dot_bad,           // One of its texels couldn't be read
    output logic [2:0]     o_dot_pri,           // Its sprite's PRI
    output logic [3:0]     o_dot_group,         // The group it collides in, a bit each, if any
    output logic [9:0]     o_dot_x,             // Column
    output logic [4:0]     o_dot_level,         // ALPHA
    output logic [47:0]    o_dot_rgb,           // Colour times alpha {R, G, B}, each up to 65,280
    output logic [8:0]     o_dot_cover          // How much of what is beneath it covers, 0 to 256
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] IDX4     = 3'd0;     // CTRL's FORMAT
    localparam logic [2:0] IDX8     = 3'd1;
    localparam logic [2:0] ARGB1555 = 3'd2;
    localparam logic [2:0] ARGB8888 = 3'd3;
    localparam logic [2:0] SOLID    = 3'd4;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [6:1]         r_valid;                // Clocks 1 to 6
    logic [6:1]         r_bad;                  // And what goes beside the texels
    logic [5:1]         r_add;
    logic [4:0]         r_level [1:6];
    logic [2:0]         r_pri [1:6];
    logic [2:0]         r_coll [1:6];
    logic [9:0]         r_x [1:6];
    logic [23:0]        r_tint [1:4];
    logic [2:0]         r_mix [1:3];
    logic [3:0]         r4_part;                // Eighths of the way to TINT, 0 to 8
    logic [7:0]         r5_gain [0:2];          // What colour is multiplied by
    logic [10:0]        r5_flat [0:2];          // And alpha, up to 255 times 8
    logic [7:0]         r_fx [1:3];
    logic [7:0]         r_fy [1:4];
    logic [3:0]         r1_has;                 // Clock 1: the palettes' entries are there
    logic               r1_index;               // The texels are the palettes'
    logic [23:0]        r1_rgb [0:3];           // Otherwise these
    logic [8:0]         r1_alpha [0:3];
    logic [23:0]        r2_rgb [0:3];           // Clock 2: the texels' colours
    logic [8:0]         r2_alpha [0:3];         // And alphas, 0 for one that is clear
    logic [3:0]         r2_add;                 // It is a palette entry with ADD
    logic [47:0]        r3_rgb [0:3];           // Clock 3: colour times alpha
    logic [8:0]         r3_alpha [0:3];
    logic [8:0]         r3_cover [0:3];         // Alpha of what covers
    logic [6:3]         r_solid;                // The nearest texel isn't clear
    logic [23:0]        r4_rgb [0:1][0:2];      // Clock 4: B, G, R of the upper and the lower row
    logic [16:0]        r4_alpha [0:1];
    logic [16:0]        r4_cover [0:1];
    logic [15:0]        r5_rgb [0:2];           // Clock 5: B, G, R of the dot
    logic [8:0]         r5_alpha;
    logic [8:0]         r5_cover;
    logic [23:0]        r6_tinted [0:2];        // Clock 6: times TINT
    logic [18:0]        r6_flat [0:2];          // Alpha times FLAT
    logic [8:0]         r6_alpha;
    logic [8:0]         r6_cover;

    // Combinational signals
    logic [31:0]        c_word [0:3];           // Each texel, at the bottom
    logic [7:0]         c_index [0:3];
    logic [3:0]         c_there;                // Its index isn't the clear one, or it has none
    logic [23:0]        c_rgb [0:3];
    logic [8:0]         c_alpha [0:3];
    logic [8:0]         c_entry_alpha [0:3];    // The palette's, at most 256
    logic [15:0]        c_most;                 // 255 times alpha
    logic [23:0]        c_sum [0:2];            // 128 times the colour, not more than 24 bits
    logic [16:0]        c_colour [0:2];

    // Wire / connectivity signals
    wire  [31:0]        w_entry [0:3];          // {2'b0, ADD, ALPHA, R, G, B}
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Five bits a channel to eight, by repeating the top three
    function automatic logic [7:0] widen(input logic [4:0] c);
        widen = {c, c[4:2]};
    endfunction

    // {R, G, B} times an alpha of up to 256, each to 16 bits. R and B share a multiplier: neither
    // product is longer than 16 bits, so they stay apart
    function automatic logic [47:0] times(input logic [23:0] rgb, input logic [8:0] alpha);
        logic [31:0] rb;
        rb    = 32'({rgb[23:16], 8'd0, rgb[7:0]} * 33'(alpha));
        times = {rb[31:16], 16'(rgb[15:8]) * 16'(alpha), rb[15:0]};
    endfunction

    // From a to b by f 256ths, times 256, and 128 more: 256 a + (b - a) f + 128. The 128 is down's
    // rounding: here it goes where a's low bits are 0, there it would take an adder of its own
    function automatic logic [23:0] across(input logic [15:0] a, input logic [15:0] b, input logic [7:0] f);
        logic signed [16:0] less;
        logic signed [8:0]  part;
        logic signed [25:0] sum;
        less   = {1'b0, b} - {1'b0, a};
        part   = {1'b0, f};
        sum    = less * part + $signed({2'b00, a, 8'd128});
        across = sum[23:0];
    endfunction

    // The same on what comes of that, divided by 65,536 to the nearest: the 128 in a is the half, and
    // in b - a it is gone
    function automatic logic [15:0] down(input logic [23:0] a, input logic [23:0] b, input logic [7:0] f);
        logic signed [24:0] less;
        logic signed [8:0]  part;
        logic signed [33:0] sum;
        less = {1'b0, b} - {1'b0, a};
        part = {1'b0, f};
        sum  = less * part + $signed({2'b00, a, 8'd0});
        down = sum[31:16];
    endfunction

    assign w_unused     = &{1'b0, w_entry[0], w_entry[1], w_entry[2], w_entry[3]};  // Not all of each

    // Texel 0 is in the lowest bits; one of 8 bits or more begins at a multiple of its size
    always_comb begin : TEXELS
        for (int i = 0; i < 4; i++) begin
            c_word[i]  = i_dot_dat[32*i +: 32] >> {i_dot_at[3*i +: 3], 2'b00};
            c_index[i] = (i_dot_format == IDX4) ? {4'd0, c_word[i][3:0]} : c_word[i][7:0];
            c_there[i] = 1'b1;
            c_alpha[i] = 9'd256;
            c_rgb[i]   = c_word[i][23:0];
            case (i_dot_format)
                IDX4, IDX8: c_there[i] = (c_index[i] != 8'd0) || i_dot_key_off;
                ARGB1555: begin
                    c_there[i] = c_word[i][15];
                    c_rgb[i]   = {widen(c_word[i][14:10]), widen(c_word[i][9:5]), widen(c_word[i][4:0])};
                end
                ARGB8888:   c_alpha[i] = {1'b0, c_word[i][31:24]} + 9'(c_word[i][31]);  // 255 is 256
                SOLID:      c_rgb[i]   = 24'hFF_FFFF;
                default:    c_there[i] = 1'b0;  // There is no such format
            endcase
        end
    end : TEXELS

    // A palette entry's alpha is in 16ths, and one of 16 or more is opaque
    always_comb begin : LOOKED_UP
        for (int i = 0; i < 4; i++)
            c_entry_alpha[i] = w_entry[i][28] ? 9'd256 : {1'b0, w_entry[i][27:24], 4'd0};
    end : LOOKED_UP

    // Section 7's step 3: colour x GAIN / 128 + alpha x FLAT / 8 to the nearest, at most 255 times
    // alpha. With MIX the first is 65,280 x 112 at most, so with the second it stays in 24 bits
    assign c_most       = {r6_alpha[7:0], 8'd0} - 16'(r6_alpha);
    always_comb begin : TINTED
        for (int c = 0; c < 3; c++) begin
            c_sum[c]    = r6_tinted[c] + {1'b0, r6_flat[c], 4'd0};
            c_colour[c] = c_sum[c][23:7];
        end
    end : TINTED
    assign o_left       = (r_valid != '0) || o_dot_valid;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n || i_stop) begin
            r_valid     <= '0;
            o_dot_valid <= 1'b0;
        end
        else {o_dot_valid, r_valid} <= {r_valid, i_dot_valid};
    end : CONTROL

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : DATA
        r_bad      <= {r_bad[5:1], (i_dot_bad != 4'd0)};
        r_add      <= {r_add[4:1], i_dot_add};
        r_level[1] <= i_dot_level;
        r_pri[1]   <= i_dot_pri;
        r_coll[1]  <= i_dot_coll;
        r_x[1]     <= i_dot_x;
        r_tint[1]  <= i_dot_tint;
        r_mix[1]   <= i_dot_mix;
        r_fx[1]    <= i_dot_fx;
        r_fy[1]    <= i_dot_fy;
        for (int n = 2; n <= 6; n++) r_level[n] <= r_level[n-1];
        for (int n = 2; n <= 6; n++) r_pri[n] <= r_pri[n-1];
        for (int n = 2; n <= 6; n++) r_coll[n] <= r_coll[n-1];
        for (int n = 2; n <= 6; n++) r_x[n] <= r_x[n-1];
        for (int n = 2; n <= 4; n++) r_tint[n] <= r_tint[n-1];
        for (int n = 2; n <= 3; n++) r_mix[n] <= r_mix[n-1];
        r4_part <= (r_mix[3] == 3'd7) ? 4'd8 : {1'b0, r_mix[3]};
        for (int c = 0; c < 3; c++) begin
            r5_gain[c] <= (r4_part == 4'd0) ? r_tint[4][8*c +: 8] : {4'd8 - r4_part, 4'd0};
            r5_flat[c] <= 11'(r_tint[4][8*c +: 8]) * 11'(r4_part);
        end
        for (int n = 2; n <= 3; n++) r_fx[n] <= r_fx[n-1];
        for (int n = 2; n <= 4; n++) r_fy[n] <= r_fy[n-1];

        r1_has   <= i_dot_has & c_there & ~i_dot_bad;
        r1_index <= (i_dot_format == IDX4) || (i_dot_format == IDX8);
        for (int i = 0; i < 4; i++) begin
            r1_rgb[i]   <= c_rgb[i];
            r1_alpha[i] <= c_alpha[i];
            // Without a texel its colour is 0, not what happens to be there: times alpha 0 that is the
            // same, but in simulation what is unknown would stay so
            r2_rgb[i]   <= !r1_has[i] ? 24'd0 : r1_index ? w_entry[i][23:0] : r1_rgb[i];
            r2_alpha[i] <= !r1_has[i] ? 9'd0 : r1_index ? c_entry_alpha[i] : r1_alpha[i];
            r2_add[i]   <= r1_index && w_entry[i][29];
            r3_rgb[i]   <= times(r2_rgb[i], r2_alpha[i]);
            r3_alpha[i] <= r2_alpha[i];
            r3_cover[i] <= r2_add[i] ? 9'd0 : r2_alpha[i];
        end
        // The second of a pair is the nearest from the middle between them on
        r_solid <= {r_solid[5:3], (r2_alpha[{r_fy[2][7], r_fx[2][7]}] != 9'd0)};

        for (int i = 0; i < 2; i++) begin
            for (int c = 0; c < 3; c++)
                r4_rgb[i][c] <= across(r3_rgb[2*i][16*c +: 16], r3_rgb[2*i+1][16*c +: 16], r_fx[3]);
            r4_alpha[i] <= 17'(across(16'(r3_alpha[2*i]), 16'(r3_alpha[2*i+1]), r_fx[3]));
            r4_cover[i] <= 17'(across(16'(r3_cover[2*i]), 16'(r3_cover[2*i+1]), r_fx[3]));
        end

        for (int c = 0; c < 3; c++) begin
            r5_rgb[c]    <= down(r4_rgb[0][c], r4_rgb[1][c], r_fy[4]);
            r6_tinted[c] <= 24'(r5_rgb[c]) * 24'(r5_gain[c]) + 24'd64;
            r6_flat[c]   <= 19'(r5_alpha) * 19'(r5_flat[c]);
        end
        r5_alpha     <= 9'(down(24'(r4_alpha[0]), 24'(r4_alpha[1]), r_fy[4]));
        r5_cover     <= 9'(down(24'(r4_cover[0]), 24'(r4_cover[1]), r_fy[4]));
        r6_alpha     <= r5_alpha;
        r6_cover     <= r_add[5] ? 9'd0 : r5_cover;

        for (int c = 0; c < 3; c++)
            o_dot_rgb[16*c +: 16] <= (c_colour[c] > 17'(c_most)) ? c_most : c_colour[c][15:0];
        o_dot_cover  <= r6_cover;
        o_dot_level  <= r_level[6];
        o_dot_draw   <= (r6_alpha != 9'd0) && (r_level[6] != 5'd0);
        o_dot_bad    <= r_bad[6];
        o_dot_pri    <= r_pri[6];
        for (int g = 0; g < 4; g++)
            o_dot_group[g] <= r_solid[6] && (r6_alpha != 9'd0) && (r_coll[6] == 3'(g + 1));
        o_dot_x      <= r_x[6];
    end : DATA

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    genvar gt;
    generate
        for (gt = 0; gt < 4; gt = gt + 1) begin : gen_palette
            simple_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D          ( 32                ), // An entry
                .B          ( 8                 ), // Written by bytes
                .N          ( 1024              ), // Entries
                .A          ( 10                )) // Address bits
            u_palette                              //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk      ( i_clk             ), // [I][1]    Clock
                .i_rst_n    ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
                .i_wadr     ( i_pal_adr         ), // [I][10]
                .i_wena     ( i_pal_wr          ), // [I][1]    Write
                .i_wstrb    ( i_pal_strb        ), // [I][4]
                .i_wdat     ( {2'b00, i_pal_dat}), // [I][32]
                .i_radr     ( {i_dot_bank, 4'd0} + 10'(c_index[gt]) ), // [I][10]
                .i_rena     ( 1'b1              ), // [I][1]    Read
                .i_rstrb    ( '1                ), // [I][4]    Not used (READ_STRB 0)
                .i_einj_mask( '0                ), // [I][32]   Not used (INJECT_PORT 0)
                .o_rdat     ( w_entry[gt]       )); // [O][32]  Read data
        end : gen_palette
    endgenerate

endmodule : sprite_engine_color
`default_nettype wire
