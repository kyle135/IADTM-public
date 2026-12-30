//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_scene_bg_tb.sv
//  Module:      sprite_engine_scene_bg_tb
//  Description:
//      sprite_engine_scene_tb for the scenes whose background comes in from outside. It takes the
//      same options.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_scene_bg_tb;

    sprite_engine_scene_tb #(.BG_IN (1'b1), .SCENE ("hvl/scenes/16_ruins.txt")) u_tb ();

endmodule : sprite_engine_scene_bg_tb
`default_nettype wire
