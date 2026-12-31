//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_dither.sv
//  Module:      zedboard_dither
//  Description:
//      Eight bits a colour for the ZedBoard's VGA port, which has four. Without this a glow
//      or a shadow has 16 steps that show as bands. Here a colour between two of the port's
//      levels becomes a pattern of both: each dot of a 4 x 4 square has a threshold of its
//      own (Bayer's order), so of 16 dots as many take the upper level as the colour is
//      sixteenths on its way there.
//
//      Level n of the port is colour 17 n. A colour c is c - c / 16 sixteenths of a level (at
//      most 240), the threshold is 0 to 15, and what is over 16 of their sum is the level. So
//      a colour that the port has comes out even, black and white among them.
//
//      The pattern stands still, since one that changed with each picture would flicker. It is
//      counted from i_de and i_vsync. With i_flat (a switch) up the low four bits are
//      dropped instead, to compare; it is taken over at the start of a frame.
//
//      Colours and syncs leave one clock late, with i_flat up or down.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_dither
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          DOT_CLOCKS = 4       // Clocks a dot, a power of two
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // [CLK] Clock
    input  wire            i_flat,              // Switch up (any clock: synchronised here)
    input  wire  [23:0]    i_rgb,               // {R, G, B}
    input  wire            i_hsync,             // Active low
    input  wire            i_vsync,             // Active low
    input  wire            i_de,                // Active video, without a gap in a line
    output logic [11:0]    o_rgb,               // {R, G, B}, 4 bits each
    output logic           o_hsync,
    output logic           o_vsync
);
    localparam int DW = $clog2(DOT_CLOCKS);

    (* ASYNC_REG = "TRUE" *)
    logic [1:0]    r_flat_sync = 2'b00;
    logic          r_flat = 1'b0;
    logic          r_de   = 1'b0;
    logic          r_vs   = 1'b1;
    logic [DW+1:0] r_at   = '0;                 // Clocks into the line, modulo four dots
    logic [1:0]    r_y    = '0;                 // The line, modulo four
    logic [1:0]    c_x;
    logic [3:0]    c_threshold;

    assign c_x         = r_at[DW +: 2];
    assign c_threshold = {c_x[0] ^ r_y[0], r_y[0], c_x[1] ^ r_y[1], r_y[1]};

    function automatic logic [3:0] level(input logic [7:0] c, input logic [3:0] threshold);
        logic [7:0] sum;                        // At most 240 + 15
        sum   = c - {4'd0, c[7:4]} + {4'd0, threshold};
        level = sum[7:4];
    endfunction

    always_ff @(posedge i_clk) begin : DITHER
        r_flat_sync <= {r_flat_sync[0], i_flat};
        r_de        <= i_de;
        r_vs        <= i_vsync;
        r_at        <= i_de ? r_at + (DW+2)'(1) : '0;
        if (r_vs && !i_vsync) begin
            r_y    <= '0;
            r_flat <= r_flat_sync[1];
        end
        else if (r_de && !i_de) r_y <= r_y + 2'd1;
        for (int i = 0; i < 3; i++)
            o_rgb[4*i +: 4] <= r_flat ? i_rgb[8*i+4 +: 4] : level(i_rgb[8*i +: 8], c_threshold);
        o_hsync     <= i_hsync;
        o_vsync     <= i_vsync;
    end : DITHER
endmodule : zedboard_dither
`default_nettype wire
