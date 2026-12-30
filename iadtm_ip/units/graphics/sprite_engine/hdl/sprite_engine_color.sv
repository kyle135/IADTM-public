//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_color.sv
//  Module:      sprite_engine_color
//  Description:
//      From the 8 bytes that a dot's texel is in to its colour (specification, section 7):
//      picks the texel, looks an index up in the palette, widens 15-bit colour, and
//      multiplies by the sprite's TINT. One dot a clock, and three clocks from i_dot_valid to
//      o_dot_valid.
//
//      The palette is written over APB at once, a dot that is looked up later has the new
//      colour.
//
//      Built so far is step 5: one texel a dot and no filter. Only opaque texels are drawn:
//      one that is partly see-through, or a palette entry with ADD, needs the blending of
//      step 7 and is left out until then.
//
//  Date:        2026-12-29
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
    input  wire            i_dot_draw,          // It is in its texture, and may be drawn
    input  wire            i_dot_bad,           // Its texel couldn't be read
    input  wire  [63:0]    i_dot_dat,           // The 8 bytes its texel is in
    input  wire  [3:0]     i_dot_at,            // Where in them, in units of 4 bits
    input  wire  [2:0]     i_dot_format,        // CTRL's FORMAT
    input  wire            i_dot_key_off,       // Index 0 isn't clear
    input  wire  [5:0]     i_dot_bank,          // Palette bank of 16 colours
    input  wire  [23:0]    i_dot_tint,          // {R, G, B}
    input  wire  [9:0]     i_dot_x,             // Column
    //------------------------------------------//---------------------------------------
    // Dots out, sprite_engine_line             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot
    output logic           o_dot_draw,          // It isn't clear
    output logic [9:0]     o_dot_x,             // Column
    output logic [23:0]    o_dot_rgb,           // {R, G, B}
    output logic           o_bus_err            // Pulse: a dot's texel couldn't be read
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
    logic               r1_valid;               // Clock 1: the palette's entry is there
    logic               r1_draw;                // As far as is known before that
    logic               r1_bad;
    logic               r1_index;               // The colour is the palette's
    logic [23:0]        r1_rgb;                 // Otherwise this one
    logic [23:0]        r1_tint;
    logic [9:0]         r1_x;
    logic               r2_valid;               // Clock 2: the colour, before its tint
    logic               r2_draw;
    logic               r2_bad;
    logic [23:0]        r2_rgb;
    logic [23:0]        r2_tint;
    logic [9:0]         r2_x;
    logic               r3_bad;                 // Clock 3: colour times tint
    logic [15:0]        r3_product [0:2];       // B, G, R

    // Combinational signals
    logic [31:0]        c_word;                 // The texel, at the bottom
    logic [7:0]         c_index;
    logic               c_opaque;               // By its own alpha, or its index isn't the clear one
    logic [23:0]        c_rgb;
    logic               c_pal_opaque;

    // Wire / connectivity signals
    wire  [31:0]        w_entry;                // {2'b0, ADD, ALPHA, R, G, B}
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Five bits a channel to eight, by repeating the top three
    function automatic logic [7:0] widen(input logic [4:0] c);
        widen = {c, c[4:2]};
    endfunction

    assign w_unused     = &{1'b0, w_entry[31:30], w_entry[27:24]};

    // Texel 0 is in the lowest bits; one of 8 bits or more begins at a multiple of its size
    assign c_word       = 32'(i_dot_dat >> {i_dot_at, 2'b00});
    assign c_index      = (i_dot_format == IDX4) ? {4'd0, c_word[3:0]} : c_word[7:0];

    always_comb begin : TEXEL
        case (i_dot_format)
            IDX4, IDX8: c_opaque = (c_index != 8'd0) || i_dot_key_off;
            ARGB1555:   c_opaque = c_word[15];
            ARGB8888:   c_opaque = (c_word[31:24] == 8'hFF);
            SOLID:      c_opaque = 1'b1;
            default:    c_opaque = 1'b0;        // There is no such format
        endcase
        case (i_dot_format)
            ARGB1555:   c_rgb = {widen(c_word[14:10]), widen(c_word[9:5]), widen(c_word[4:0])};
            SOLID:      c_rgb = 24'hFF_FFFF;
            default:    c_rgb = c_word[23:0];
        endcase
    end : TEXEL

    // An ALPHA of 16 or more is opaque
    assign c_pal_opaque = w_entry[28] && !w_entry[29];

    // Of the arithmetic of section 7 this is what is left for an opaque texel in an opaque
    // sprite: colour x TINT / 128 to the nearest, at most 255. The 64 is in the product
    always_comb begin : TINT
        for (int c = 0; c < 3; c++)
            o_dot_rgb[8*c +: 8] = r3_product[c][15] ? 8'hFF : r3_product[c][14:7];
    end : TINT

    assign o_left       = r1_valid || r2_valid || o_dot_valid;
    assign o_bus_err    = o_dot_valid && r3_bad && !i_stop;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONTROL
        if (!i_rst_n || i_stop) begin
            r1_valid    <= 1'b0;
            r2_valid    <= 1'b0;
            o_dot_valid <= 1'b0;
        end
        else begin
            r1_valid    <= i_dot_valid;
            r2_valid    <= r1_valid;
            o_dot_valid <= r2_valid;
        end
    end : CONTROL

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : DATA
        r1_draw    <= i_dot_draw && c_opaque && !i_dot_bad;
        r1_bad     <= i_dot_bad;
        r1_index   <= (i_dot_format == IDX4) || (i_dot_format == IDX8);
        r1_rgb     <= c_rgb;
        r1_tint    <= i_dot_tint;
        r1_x       <= i_dot_x;

        r2_draw    <= r1_draw && (!r1_index || c_pal_opaque);
        r2_bad     <= r1_bad;
        r2_rgb     <= r1_index ? w_entry[23:0] : r1_rgb;
        r2_tint    <= r1_tint;
        r2_x       <= r1_x;

        o_dot_draw <= r2_draw;
        r3_bad     <= r2_bad;
        o_dot_x    <= r2_x;
        for (int c = 0; c < 3; c++)
            r3_product[c] <= 16'(r2_rgb[8*c +: 8]) * 16'(r2_tint[8*c +: 8]) + 16'd64;
    end : DATA

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 32                ), // An entry
        .B                  ( 8                 ), // Written by bytes
        .N                  ( 1024              ), // Entries
        .A                  ( 10                )) // Address bits
    u_palette                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_wadr             ( i_pal_adr         ), // [I][10]
        .i_wena             ( i_pal_wr          ), // [I][1]    Write
        .i_wstrb            ( i_pal_strb        ), // [I][4]
        .i_wdat             ( {2'b00, i_pal_dat}), // [I][32]
        .i_radr             ( {i_dot_bank, 4'd0} + 10'(c_index) ), // [I][10]
        .i_rena             ( 1'b1              ), // [I][1]    Read
        .i_rstrb            ( '1                ), // [I][4]    Not used (READ_STRB 0)
        .i_einj_mask        ( '0                ), // [I][32]   Not used (INJECT_PORT 0)
        .o_rdat             ( w_entry           )); // [O][32]  Read data

endmodule : sprite_engine_color
`default_nettype wire
