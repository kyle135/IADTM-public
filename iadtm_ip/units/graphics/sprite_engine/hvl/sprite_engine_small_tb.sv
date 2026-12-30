//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_small_tb.sv
//  Module:      sprite_engine_small_tb
//  Description:
//      sprite_engine_tb on a small engine, 16 sprites and 8 on a line, so that frames are
//      short and the limits are met all the time.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_small_tb;

    sprite_engine_tb #(.MAX_SPRITES (16), .LINE_SPRITES (8), .LINE_WIDTH (320), .FRAMES (2000)) u_tb ();

endmodule : sprite_engine_small_tb
`default_nettype wire
