//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_vdp2.sv
//  Module:      ss_vdp2
//  Description:
//      VDP2, the background processor: NBG0-NBG3, RBG0/RBG1, the sprite layer from
//      VDP1's front framebuffer, priority and colour calculation, and the display
//      timing (H/V counters, blanking to the SCU). Its 512 KB VRAM (four 128 KB banks)
//      and 4 KB colour RAM are inside the module: they are read every dot, and the
//      memory plan keeps them on chip.
//
//      Gate 0: the port list. B-bus cycles finish at once and read 0; no picture, no
//      timing. Display timing and the scroll planes are Gate 5; the rest is Gate 8.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce_dot,             // Dot clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, colour RAM, registers)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 colour RAM, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Sprite layer reads (to ss_vdp1)          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_spr_req,            // Read request
    output logic [17:0]   o_spr_adr,            // Byte address in the front buffer
    input  wire           i_spr_ready,          // Read done
    input  wire  [15:0]   i_spr_dat,            // Sprite data
    //------------------------------------------//---------------------------------------
    // Timing outputs                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vblank_in,          // V-blank start pulse (SCU)
    output logic          o_vblank_out,         // V-blank end pulse (SCU)
    output logic          o_hblank_in,          // H-blank start pulse (SCU)
    output logic          o_vblank,             // In V-blank (VDP1 buffer change)
    output logic          o_hres352,            // 352/704-wide mode (clock choice)
    //------------------------------------------//---------------------------------------
    // Video out                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // One pixel
    output logic [7:0]    o_r,                  // Red
    output logic [7:0]    o_g,                  // Green
    output logic [7:0]    o_b,                  // Blue
    output logic          o_hs,                 // Horizontal sync
    output logic          o_vs,                 // Vertical sync
    output logic          o_de                  // Active picture
);
    assign o_b_ready    = i_b_req;
    assign o_b_rdat     = '0;
    assign o_spr_req    = 1'b0;
    assign o_spr_adr    = '0;
    assign o_vblank_in  = 1'b0;
    assign o_vblank_out = 1'b0;
    assign o_hblank_in  = 1'b0;
    assign o_vblank     = 1'b0;
    assign o_hres352    = 1'b0;
    assign o_pix_ce     = 1'b0;
    assign o_r          = '0;
    assign o_g          = '0;
    assign o_b          = '0;
    assign o_hs         = 1'b0;
    assign o_vs         = 1'b0;
    assign o_de         = 1'b0;

    wire unused = &{1'b0, i_clk, i_ce_dot, i_rst_n, i_b_sel, i_b_ofs, i_b_we, i_b_be,
                    i_b_wdat, i_spr_ready, i_spr_dat};
endmodule
`default_nettype wire
