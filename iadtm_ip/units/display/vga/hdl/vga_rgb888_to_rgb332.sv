//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        vga_rgb888_to_rgb332.sv
//  Module:      vga_rgb888_to_rgb332
//  Description:
//      Reduces 24-bit RGB (8 bits/channel) down to 8-bit RGB (3/3/2) for boards
//      whose VGA DAC is a simple resistor ladder (e.g. Basys 2: 3-bit red,
//      3-bit green, 2-bit blue). Truncates each channel to its top bits.
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_rgb888_to_rgb332
(   //-------------------------------------//------------------------------------------
    // 24-bit RGB input                    // Descriptions
    //-------------------------------------//------------------------------------------
    input  wire [7:0] i_red,               // 8-bit red channel
    input  wire [7:0] i_green,             // 8-bit green channel
    input  wire [7:0] i_blue,              // 8-bit blue channel
    //-------------------------------------//------------------------------------------
    // 8-bit RGB output (3/3/2)            // Descriptions
    //-------------------------------------//------------------------------------------
    output wire [2:0] o_red,               // 3-bit red channel
    output wire [2:0] o_green,             // 3-bit green channel
    output wire [1:0] o_blue               // 2-bit blue channel
);
    assign o_red   = i_red[7:5];
    assign o_green = i_green[7:5];
    assign o_blue  = i_blue[7:6];

endmodule
`default_nettype wire
