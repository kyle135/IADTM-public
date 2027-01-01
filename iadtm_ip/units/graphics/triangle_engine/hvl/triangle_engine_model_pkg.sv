//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_model_pkg.sv
//  Module:      triangle_engine_model_pkg
//  Description:
//      The triangle engine's reference model over DPI (hvl/c_model/triangle_engine_dpi.cpp says what
//      each function does).
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
package triangle_engine_model_pkg;
    import "DPI-C" function void triangle_engine_reset();
    import "DPI-C" function void triangle_engine_fill(input int unsigned seed);
    import "DPI-C" function int unsigned triangle_engine_word(input int unsigned adr, input int upper);
    import "DPI-C" function int triangle_engine_bad(input int unsigned adr);
    import "DPI-C" function void triangle_engine_write(input int unsigned adr, input int unsigned data);
    import "DPI-C" function void triangle_engine_frame_go(input int ready);
    import "DPI-C" function int unsigned triangle_engine_turned(input int part);
    import "DPI-C" function int unsigned triangle_engine_judged(input int part);
    import "DPI-C" function int triangle_engine_to_come();
    import "DPI-C" function int unsigned triangle_engine_cut(input int part);
    import "DPI-C" function int triangle_engine_cutter(input int unsigned spare);
    import "DPI-C" function int unsigned triangle_engine_spare();
    import "DPI-C" function int unsigned triangle_engine_piece_adr(input int n);
    import "DPI-C" function int unsigned triangle_engine_piece_dat(input int n);
    import "DPI-C" function int triangle_engine_program(input string path, input int picture);
    import "DPI-C" function int triangle_engine_outside();
    import "DPI-C" function int triangle_engine_to_cut();
    import "DPI-C" function int triangle_engine_lost();
    import "DPI-C" function int triangle_engine_on();
    import "DPI-C" function int triangle_engine_width();
    import "DPI-C" function int triangle_engine_height();
    import "DPI-C" function int triangle_engine_line(input int y, input int limit);
    import "DPI-C" function int triangle_engine_expected(input int y, input int way);
    import "DPI-C" function int unsigned triangle_engine_dot(input int x);
    import "DPI-C" function int triangle_engine_kept();
    import "DPI-C" function int triangle_engine_handed();
    import "DPI-C" function int triangle_engine_over();
    import "DPI-C" function longint triangle_engine_plane(input int n, input int which, input int part);
    import "DPI-C" function int triangle_engine_scene(input string path, input int picture);
    import "DPI-C" function int unsigned triangle_engine_scene_adr(input int n);
    import "DPI-C" function int unsigned triangle_engine_scene_dat(input int n);
    import "DPI-C" function void triangle_engine_canvas(input int n, input int unsigned rgb);
    import "DPI-C" function int triangle_engine_save(input string path, input int width, input int height);
endpackage : triangle_engine_model_pkg
`default_nettype wire
