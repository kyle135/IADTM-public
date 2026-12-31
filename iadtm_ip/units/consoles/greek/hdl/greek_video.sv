//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_video.sv
//  Module:      greek_video
//  Description:
//      The raster: 640 x 480 at 60 Hz from a pixel every fourth clock, 25.0 MHz at 100 MHz (VGA's
//      own is 25.175 MHz). It tells the sprite engine when a line or the picture's end comes, and
//      takes a dot for each pixel.
//
//      A line begins with its sync and back porch, so the engine has 576 clocks from i_line_go to
//      the first pixel. Lines 0 to 479 are seen; the picture ends as line 480 begins, and the
//      engine's lines -2 and -1 are the last two of the blank.
//
//      After reset the raster stands at the end of a picture.
//
//      With i_double the engine makes 240 lines and sends the dots of each twice, so a line of its
//      own begins every second line of the display.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module greek_video
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock, 100 MHz
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Sprite engine                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_double,            // Each of 240 lines twice: its CTRL bit 1
    output logic           o_frame_go,          // Pulse: the picture has ended
    output logic           o_line_go,           // Pulse: line o_line begins
    output logic signed [10:0] o_line,          // From -2
    output logic           o_screen_go,         // The same for the display's own lines, whatever i_double is:
    output logic signed [10:0] o_screen_line,   // for the triangle engine
    input  wire            i_pix_valid,         // A dot is there
    output logic           o_pix_ready,         // It is taken
    input  wire  [23:0]    i_pix_rgb,           // {R, G, B}
    //------------------------------------------//---------------------------------------
    // Display                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_pix_ce,            // The outputs below are a new pixel's
    output logic           o_hs_n,              // Horizontal sync, active low
    output logic           o_vs_n,              // Vertical sync, active low
    output logic           o_de,                // The pixel is in the picture
    output logic [23:0]    o_rgb,               // {R, G, B}, 0 outside it
    output logic           o_underflow          // Stays 1: a dot came too late
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [9:0] H_SYNC  = 10'd96;    // A line: sync, back porch, picture, front porch
    localparam logic [9:0] H_FIRST = 10'd144;
    localparam logic [9:0] H_END   = 10'd784;
    localparam logic [9:0] H_TOTAL = 10'd800;
    localparam logic [9:0] V_END   = 10'd480;   // A frame: picture, front porch, sync, back porch
    localparam logic [9:0] V_SYNC  = 10'd490;
    localparam logic [9:0] V_BACK  = 10'd492;
    localparam logic [9:0] V_TOTAL = 10'd525;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_div;                         // Clocks of a pixel
    logic [9:0]  r_h;                           // Pixel of the line
    logic [9:0]  r_v;                           // Line of the frame
    logic        r_double;                      // i_double, taken over with o_frame_go as the engine does
    wire  signed [10:0] w_v = (r_v < V_END) ? signed'({1'b0, r_v}) : signed'({1'b0, r_v}) - 11'sd525;
    wire         w_early  = (r_v >= V_TOTAL - (r_double ? 10'd4 : 10'd2));     // Two of the engine's lines
    wire         w_tick   = (r_div == 2'd3);    // A pixel ends
    wire         w_begin  = (r_h == 10'd0) && (r_div == 2'd0);
    wire         w_active = (r_h >= H_FIRST) && (r_h < H_END) && (r_v < V_END);

    assign o_pix_ready = w_tick && w_active;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : RASTER
        if (!i_rst_n) begin
            r_div <= 2'd0;
            r_h   <= 10'd0;
            r_v   <= V_END;
        end
        else begin
            r_div <= r_div + 2'd1;
            if (w_tick) begin
                r_h <= r_h + 10'd1;
                if (r_h == H_TOTAL - 10'd1) begin
                    r_h <= 10'd0;
                    r_v <= (r_v == V_TOTAL - 10'd1) ? 10'd0 : r_v + 10'd1;
                end
            end
        end
    end : RASTER

    always_ff @(posedge i_clk) begin : EVENTS
        o_frame_go <= i_rst_n && w_begin && (r_v == V_END);
        o_line_go  <= i_rst_n && w_begin && ((r_v < V_END) || w_early) && !(r_double && w_v[0]);
        o_line     <= r_double ? (w_v >>> 1) : w_v;
        o_screen_go   <= i_rst_n && w_begin && ((r_v < V_END) || (r_v >= V_TOTAL - 10'd2));
        o_screen_line <= w_v;
        if (!i_rst_n)        r_double <= 1'b0;
        else if (o_frame_go) r_double <= i_double;
    end : EVENTS

    always_ff @(posedge i_clk) begin : PICTURE
        o_pix_ce <= i_rst_n && w_tick;
        if (!i_rst_n) begin
            o_hs_n      <= 1'b1;
            o_vs_n      <= 1'b1;
            o_de        <= 1'b0;
            o_rgb       <= 24'd0;
            o_underflow <= 1'b0;
        end
        else if (w_tick) begin
            o_hs_n <= !(r_h < H_SYNC);
            o_vs_n <= !((r_v >= V_SYNC) && (r_v < V_BACK));
            o_de   <= w_active;
            o_rgb  <= (w_active && i_pix_valid) ? i_pix_rgb : 24'd0;
            if (w_active && !i_pix_valid) o_underflow <= 1'b1;
        end
    end : PICTURE

endmodule : greek_video
`default_nettype wire
