//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_bg_tb.sv
//  Module:      sprite_engine_bg_tb
//  Description:
//      sprite_engine_tb on the same small engine as sprite_engine_small_tb, with BG_IN: a
//      background comes in, of random colours and priorities, at any pace, and at times it stops
//      so that a line is lost.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_bg_tb;

    sprite_engine_tb #(.MAX_SPRITES (16), .LINE_SPRITES (8), .LINE_WIDTH (64), .CACHE_KB (2),
                       .DOT_FIFO (16), .POOL (8192), .BG_IN (1'b1), .FRAMES (2000)) u_tb ();

endmodule : sprite_engine_bg_tb
`default_nettype wire
