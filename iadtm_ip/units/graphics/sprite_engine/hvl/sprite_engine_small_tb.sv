//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_small_tb.sv
//  Module:      sprite_engine_small_tb
//  Description:
//      sprite_engine_tb on a small engine, 16 sprites, 8 on a line and 64 dots wide, with a
//      cache of 2 KB and 16 dots in the FIFO, so that frames are short, the limits are met all
//      the time and textures drive each other out of the cache.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_small_tb;

    sprite_engine_tb #(.MAX_SPRITES (16), .LINE_SPRITES (8), .LINE_WIDTH (64), .CACHE_KB (2),
                       .DOT_FIFO (16), .POOL (8192), .FRAMES (2000)) u_tb ();

endmodule : sprite_engine_small_tb
`default_nettype wire
