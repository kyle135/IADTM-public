//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hdmi_pmod_pattern.sv
//  Module:      hdmi_pmod_pattern
//  Description:
//      640x480 test patterns, 8 bits a colour, one clock after the raster position. The
//      same four pictures as sipeed_dvi's dvi_zedboard, so the two modules compare:
//      0 colour bars over a grey ramp, 1 gradient, 2 scrolling checkerboard, 3 bouncing
//      square. The pattern number and the animation change only at the end of a frame.
//
//  Date:        2026-12-23
//---------------------------------------------------------------------------------------
`default_nettype none
module hdmi_pmod_pattern
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int H_TOTAL = 800,                // Clocks per line
    parameter int V_TOTAL = 525                 // Lines per frame
)  (//------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Pixel clock
    input  wire           i_rst_n,              // Synchronous reset, active low
    input  wire  [10:0]   i_x,                  // Raster position
    input  wire  [10:0]   i_y,
    input  wire  [1:0]    i_pat,                // Pattern number
    input  wire           i_freeze,             // Stop the animation
    output logic [7:0]    o_r,                  // Colour, one clock after i_x/i_y
    output logic [7:0]    o_g,
    output logic [7:0]    o_b,
    output wire           o_beat                // Toggles every 32 frames
);

    //-----------------------------------------------------------------------------------
    // Per-frame state
    //-----------------------------------------------------------------------------------
    wire  [9:0]           w_x = i_x[9:0];
    wire  [9:0]           w_y = i_y[9:0];
    wire                  w_frame_end = (i_x == 11'(H_TOTAL - 1)) && (i_y == 11'(V_TOTAL - 1));

    logic [8:0]           r_anim;
    logic [5:0]           r_frames;
    logic [1:0]           r_pat;
    logic [9:0]           r_box_x, r_box_y;     // 0..576, 0..416
    logic                 r_dx, r_dy;
    logic [2:0]           r_hue;                // {R, G, B}, never 0

    wire                  w_turn_x = r_dx ? (r_box_x >= 10'd574) : (r_box_x <= 10'd2);
    wire                  w_turn_y = r_dy ? (r_box_y >= 10'd414) : (r_box_y <= 10'd2);

    assign o_beat = r_frames[5];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_anim  <= '0;      r_frames <= '0;      r_pat <= '0;
            r_box_x <= 10'd100; r_box_y  <= 10'd100;
            r_dx    <= 1'b1;    r_dy     <= 1'b1;    r_hue <= 3'd4;
        end else if (w_frame_end) begin
            r_pat    <= i_pat;
            r_frames <= r_frames + 6'd1;
            if (!i_freeze) begin
                r_anim  <= r_anim + 9'd1;
                r_box_x <= r_dx ? r_box_x + 10'd2 : r_box_x - 10'd2;
                r_box_y <= r_dy ? r_box_y + 10'd2 : r_box_y - 10'd2;
                if (w_turn_x) r_dx <= ~r_dx;
                if (w_turn_y) r_dy <= ~r_dy;
                if (w_turn_x || w_turn_y) r_hue <= (r_hue == 3'd7) ? 3'd1 : r_hue + 3'd1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Pictures
    //-----------------------------------------------------------------------------------
    wire  [2:0]           w_bar    = 3'(w_x / 10'd80);  // Eight 80-pixel bars
    wire  [4:0]           w_ramp   = 5'(w_x / 10'd20);  // 32 grey steps of 20 pixels
    wire  [7:0]           w_grey   = {w_ramp, w_ramp[4:2]};
    wire  [7:0]           w_tri    = r_anim[8] ? ~r_anim[7:0] : r_anim[7:0];
    wire  [9:0]           w_cx     = w_x - {r_anim, 1'b0};
    wire  [9:0]           w_cy     = w_y - {r_anim, 1'b0};
    wire                  w_square = w_cx[5] ^ w_cy[5];
    wire                  w_in_box = (w_x >= r_box_x) && (w_x < r_box_x + 10'd64) &&
                                     (w_y >= r_box_y) && (w_y < r_box_y + 10'd64);

    logic [23:0]          c_rgb;
    always_comb begin
        case (r_pat)
            2'd0:    c_rgb = (w_y >= 10'd360) ? {3{w_grey}} // White yellow cyan green magenta red blue black
                           : {{8{~w_bar[1]}}, {8{~w_bar[2]}}, {8{~w_bar[0]}}};
            2'd1:    c_rgb = {w_grey, w_y[8:1], w_tri};
            2'd2:    c_rgb = w_square ? 24'hFFFFFF : 24'h000060;
            default: c_rgb = w_in_box ? {{8{r_hue[2]}}, {8{r_hue[1]}}, {8{r_hue[0]}}} : 24'h000000;
        endcase
    end

    always_ff @(posedge i_clk) {o_r, o_g, o_b} <= c_rgb;

endmodule : hdmi_pmod_pattern
`default_nettype wire
