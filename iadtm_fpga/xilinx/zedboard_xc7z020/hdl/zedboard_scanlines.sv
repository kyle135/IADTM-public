//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_scanlines.sv
//  Module:      zedboard_scanlines
//  Description:
//      An interlaced (CRT scanline) look for a ZedBoard console's VGA picture: with i_mode
//      (a switch) up, every second line is darkened. The timing is not touched, so the
//      signal stays progressive and any monitor that showed it still does.
//
//      BTNU / BTND step the amount while i_mode is up, as zedboard_volume's level: 16
//      levels, 0 = no darkening, 15 = black, START after configuration (kept across
//      resets and while i_mode is down: there is no reset input). The buttons are sampled
//      about 60 times a second (debounced); a press steps once, a hold repeats after 24
//      samples, every 6. A dark line's colours are scaled by (256 - 17 x level) / 256.
//
//      The lines are counted from i_de and the frames from i_vsync's falling edge, so the
//      first line of a frame is bright and, on a line-doubled 240-line picture, the second
//      copy of each line is the dark one. A console that gives no DE (USE_DE = 0) has them
//      counted from i_hsync's falling edges; it must have as many lines, or an even number
//      more or fewer, from the vertical sync to the picture in every frame, and HS_ODD
//      picks which lines are the dark ones. With ALTERNATE the dark lines swap every frame,
//      which is nearer to real interlace but flickers at half the frame rate. A new
//      setting of i_mode or of the amount is taken at the start of a frame.
//
//      Colours, syncs and DE all leave one clock late, with i_mode up or down. The top
//      masks the pad's Up and Down while i_mode is set, and shows o_bar on the LEDs then
//      (LD0 up to LD7, half a LED a level: 0 none, 1-2 LD0, ... 15 all eight).
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_scanlines
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CLK_HZ    = 25_000_000, // i_clk
    parameter int          W         = 6,       // Bits a colour
    parameter logic [3:0]  START     = 4'd8,    // Dark lines at 47 %
    parameter bit          ALTERNATE = 1'b0,    // 1: the dark lines swap every frame
    parameter bit          USE_DE    = 1'b1,    // 0: count the lines from i_hsync, not i_de
    parameter bit          HS_ODD    = 1'b0     // USE_DE = 0: r_odd as the vertical sync starts
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_clk,            // [CLK] Pixel clock
    input  wire               i_mode,           // Switch up (any clock: synchronised here)
    input  wire               i_up,             // BTNU
    input  wire               i_down,           // BTND
    input  wire  [3*W-1:0]    i_rgb,            // {R, G, B}
    input  wire               i_hsync,          // Active low
    input  wire               i_vsync,          // Active low
    input  wire               i_de,             // Active video (USE_DE = 0: only passed on)
    output logic [3*W-1:0]    o_rgb,
    output logic              o_hsync,
    output logic              o_vsync,
    output logic              o_de,
    output wire  [3:0]        o_level,
    output wire  [7:0]        o_bar
);

    localparam int TICK = CLK_HZ / 60;

    //-----------------------------------------------------------------------------------
    // The switch and the buttons
    //-----------------------------------------------------------------------------------
    logic [1:0][1:0]         r_s      = '0;     // {up, down} synchronisers
    logic [1:0]              r_s_mode = '0;
    logic [$clog2(TICK)-1:0] r_tick   = '0;
    logic [1:0]              r_btn    = 2'b00;  // {up, down} at the last sample
    logic [4:0]              r_hold   = '0;     // Samples held
    logic [3:0]              r_level  = START;

    wire                     w_mode = r_s_mode[1];
    wire  [1:0]              w_btn  = w_mode ? r_s[1] : 2'b00;

    always_ff @(posedge i_clk) begin : BUTTONS
        r_s      <= {r_s[0], {i_up, i_down}};
        r_s_mode <= {r_s_mode[0], i_mode};
        if (r_tick != '0) r_tick <= r_tick - 1'b1;
        else begin
            r_tick <= ($bits(r_tick))'(TICK - 1);
            r_btn  <= w_btn;
            if (w_btn != r_btn) r_hold <= '0;
            else if (w_btn != 2'b00) r_hold <= (r_hold == 5'd23) ? 5'd17 : r_hold + 5'd1;
            if ((w_btn != r_btn) || (w_btn != 2'b00 && r_hold == 5'd23)) begin
                if (w_btn == 2'b10 && r_level != 4'd15) r_level <= r_level + 4'd1;
                if (w_btn == 2'b01 && r_level != 4'd0)  r_level <= r_level - 4'd1;
            end
        end
    end : BUTTONS

    wire [4:0] w_leds = (5'(r_level) + 5'd1) >> 1; // 0 .. 8
    assign o_level = r_level;
    assign o_bar   = 8'((9'd1 << w_leds) - 9'd1);

    //-----------------------------------------------------------------------------------
    // The picture
    //-----------------------------------------------------------------------------------
    logic                    r_odd   = 1'b0;    // This line is an odd one
    logic                    r_frame = 1'b0;    // Toggles every frame
    logic [8:0]              r_gain  = 9'd256;  // A dark line's, for this frame
    wire                     w_line_end = USE_DE ? (o_de && !i_de) : (o_hsync && !i_hsync);
    wire                     w_dark  = r_odd ^ (ALTERNATE && r_frame);

    function automatic logic [W-1:0] scale(input logic [W-1:0] c, input logic [8:0] g);
        logic [W+8:0] p;
        p     = c * g;
        scale = p[8 +: W];
    endfunction

    always_ff @(posedge i_clk) begin : PICTURE
        o_hsync <= i_hsync;
        o_vsync <= i_vsync;
        o_de    <= i_de;
        if (o_vsync && !i_vsync) begin          // A frame ends
            r_odd   <= USE_DE ? 1'b0 : HS_ODD;
            r_frame <= !r_frame;
            r_gain  <= w_mode ? 9'd256 - 9'(r_level) * 9'd17 : 9'd256;
        end else if (w_line_end)
            r_odd   <= !r_odd;
        for (int k = 0; k < 3; k++)
            o_rgb[k*W +: W] <= w_dark ? scale(i_rgb[k*W +: W], r_gain) : i_rgb[k*W +: W];
    end : PICTURE

endmodule : zedboard_scanlines
`default_nettype wire
