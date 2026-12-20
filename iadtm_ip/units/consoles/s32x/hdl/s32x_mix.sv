//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_mix.sv
//  Module:      s32x_mix
//  Description:
//      The picture mix: the Mega Drive's pixels and the 32X's dots, a master clock at a
//      time. Sega's 32X Hardware Manual, 3.2.3 (PRI) and 3.3 (Priority):
//
//        32X blank, or no dot     the Mega Drive
//        the Mega Drive shows     the 32X
//        its backdrop
//        otherwise                the 32X if PRI and the dot's through bit differ, else
//                                 the Mega Drive
//
//      Colours are 5 bits. The Mega Drive's 4 get a copy of their top bit below them, so
//      the top 4 bits are unchanged.
//
//      The 32X's dots come 2 clocks after the Mega Drive's pixels, which wait for them.
//      A line with the 32X's picture always has 320 dots: there o_pix_ce marks the last
//      clock of each dot and o_h40 is high. In H32 the Mega Drive's 256 pixels are 10
//      clocks each and the 32X's 320 dots 8, over the same width; the dot takes the pixel
//      that is there at its last clock. All outputs are 3 clocks after md's.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_mix
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // md                                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pix_ce,             // Last clock of a pixel
    input  wire           i_hsync_n,
    input  wire           i_vsync_n,
    input  wire           i_de,                 // Picture area
    input  wire           i_h40,
    input  wire  [11:0]   i_rgb,                // {R, G, B}, 4 bits each
    input  wire           i_bd,                 // Its backdrop shows
    //------------------------------------------//---------------------------------------
    // 32X (s32x_vdp), 2 clocks later           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_last,               // Last clock of a dot
    input  wire           i_on,                 // There is a dot
    input  wire           i_pri,                // PRI for it
    input  wire  [15:0]   i_dot,                // {through, B, G, R}
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,
    output logic          o_hsync_n,
    output logic          o_vsync_n,
    output logic          o_de,
    output logic          o_h40,
    output logic [ 4:0]   o_r,
    output logic [ 4:0]   o_g,
    output logic [ 4:0]   o_b
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [17:0]  r_wait [2];                   // md's outputs, 1 and 2 clocks old
    logic         c_pix_ce, c_hsync_n, c_vsync_n, c_de, c_h40, c_bd;
    logic [11:0]  c_rgb;
    logic         c_mars;                       // The 32X's dot shows

    assign {c_pix_ce, c_hsync_n, c_vsync_n, c_de, c_h40, c_bd, c_rgb} = r_wait[1];
    assign c_mars = i_on && (c_bd || (i_pri != i_dot[15]));

    always_ff @(posedge i_clk) begin : WAIT
        if (!i_rst_n) begin
            r_wait[0] <= {6'b011001, 12'd0};
            r_wait[1] <= {6'b011001, 12'd0};
        end
        else begin
            r_wait[0] <= {i_pix_ce, i_hsync_n, i_vsync_n, i_de, i_h40, i_bd, i_rgb};
            r_wait[1] <= r_wait[0];
        end
    end : WAIT

    always_ff @(posedge i_clk) begin : MIX
        o_pix_ce  <= i_on ? i_last : c_pix_ce;
        o_hsync_n <= c_hsync_n;
        o_vsync_n <= c_vsync_n;
        o_de      <= c_de;
        o_h40     <= c_h40 || i_on;
        o_r       <= c_mars ? i_dot[ 4: 0] : {c_rgb[11:8], c_rgb[11]};
        o_g       <= c_mars ? i_dot[ 9: 5] : {c_rgb[ 7:4], c_rgb[ 7]};
        o_b       <= c_mars ? i_dot[14:10] : {c_rgb[ 3:0], c_rgb[ 3]};
    end : MIX

endmodule : s32x_mix
`default_nettype wire
