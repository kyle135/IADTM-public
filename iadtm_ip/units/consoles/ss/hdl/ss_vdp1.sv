//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_vdp1.sv
//  Module:      ss_vdp1
//  Description:
//      VDP1, the sprite and polygon processor. It walks the command tables in its
//      512 KB VRAM and draws into the back framebuffer of two 256 KB framebuffers; VDP2
//      reads the front one as its sprite layer.
//
//      Memories: VRAM and both framebuffers are outside the module, on one memory port
//      (the board puts them in DDR): o_mem_adr[19] = 0 VRAM (512 KB), 1 framebuffers
//      (bit 18 picks the buffer). VDP2's sprite-layer reads come in on their own port.
//
//      Gate 0: the port list. B-bus cycles finish at once and read 0; nothing is drawn.
//      The VDP1 is Gate 6.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, framebuffer, registers)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 framebuffer, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // VRAM and framebuffer memory port         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Cycle request
    output logic [19:0]   o_mem_adr,            // Byte address (see above)
    output logic          o_mem_we,             // Write
    output logic [1:0]    o_mem_be,             // Byte enables (16-bit)
    output logic [15:0]   o_mem_wdat,           // Write data
    input  wire           i_mem_ready,          // Cycle done
    input  wire  [15:0]   i_mem_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Display: VDP2 sprite layer               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank,             // VDP2 V-blank (framebuffer change)
    input  wire           i_spr_req,            // VDP2 sprite-layer read
    input  wire  [17:0]   i_spr_adr,            // Byte address in the front buffer
    output logic          o_spr_ready,          // Read done
    output logic [15:0]   o_spr_dat,            // Sprite data
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_draw_end            // Draw end (to the SCU)
);
    assign o_b_ready   = i_b_req;
    assign o_b_rdat    = '0;
    assign o_mem_req   = 1'b0;
    assign o_mem_adr   = '0;
    assign o_mem_we    = 1'b0;
    assign o_mem_be    = '0;
    assign o_mem_wdat  = '0;
    assign o_spr_ready = i_spr_req;
    assign o_spr_dat   = '0;
    assign o_draw_end  = 1'b0;

    wire unused = &{1'b0, i_clk, i_ce, i_rst_n, i_b_sel, i_b_ofs, i_b_we, i_b_be,
                    i_b_wdat, i_mem_ready, i_mem_rdat, i_vblank, i_spr_adr};
endmodule
`default_nettype wire
