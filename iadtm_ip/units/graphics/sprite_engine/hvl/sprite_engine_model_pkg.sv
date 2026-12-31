//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_model_pkg.sv
//  Module:      sprite_engine_model_pkg
//  Description:
//      The sprite engine's reference model (hvl/c_model, C++) over DPI: registers and
//      memory in, dots out. `model` is what sprite_engine_new gives. Nothing here takes
//      simulation time, so a bench calls it where the RTL does the same.
//
//      A bench for the RTL gives both the same register writes and memory, calls
//      sprite_engine_frame_go with i_frame_go and sprite_engine_line_go with i_line_go,
//      and compares each line's dots with sprite_engine_shown. The table, the line lists
//      and the line buffer can be compared as well, for the steps that have no dots yet.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
package sprite_engine_model_pkg;

    // A model with the RTL's parameters; bg_in is 0 or 1
    import "DPI-C" function chandle sprite_engine_new(
        input int max_sprites, input int line_sprites, input int line_width,
        input int cache_kb, input int bg_in);
    import "DPI-C" function void sprite_engine_free(input chandle model);
    import "DPI-C" function void sprite_engine_reset(input chandle model);

    // Registers: 1 when the address is mapped, 0 where the RTL answers PSLVERR
    import "DPI-C" function int sprite_engine_write(
        input chandle model, input int unsigned adr, input int unsigned data,
        input int unsigned strobes);
    import "DPI-C" function int sprite_engine_read(
        input chandle model, input int unsigned adr, output int unsigned data);
    import "DPI-C" function int sprite_engine_irq(input chandle model);

    // External memory, 32 bits at any byte address; reads of a bad range give an error
    import "DPI-C" function void sprite_engine_poke(
        input chandle model, input int unsigned adr, input int unsigned data);
    import "DPI-C" function int unsigned sprite_engine_peek(
        input chandle model, input int unsigned adr);
    import "DPI-C" function void sprite_engine_bad_memory(
        input chandle model, input int unsigned adr, input int unsigned bytes);
    import "DPI-C" function void sprite_engine_good_memory(input chandle model); // no bad ranges

    // Vertical blank: the list is loaded. descriptors is -1, or how many were read before
    // time ran out.
    import "DPI-C" function void sprite_engine_frame_go(
        input chandle model, input int descriptors);
    // Shows line, draws the next, finds the one after; from -2 to the last line
    import "DPI-C" function void sprite_engine_line_go(input chandle model, input int line);
    // The next time this line is drawn, time runs out after so many sprites and dots of
    // the next one
    import "DPI-C" function void sprite_engine_cut(
        input chandle model, input int line, input int sprites, input int dots);
    // Whether there is an incoming background, with bg_in; at first there is
    import "DPI-C" function void sprite_engine_background_on(input chandle model, input int on);
    // A dot of the incoming background, with bg_in
    import "DPI-C" function void sprite_engine_background(
        input chandle model, input int x, input int y, input int unsigned rgb, input int pri);
    // The same dot: its priority in 26:24, its colour below
    import "DPI-C" function int unsigned sprite_engine_back(
        input chandle model, input int x, input int y);

    import "DPI-C" function int sprite_engine_width(input chandle model);
    import "DPI-C" function int sprite_engine_height(input chandle model);
    // Dot x of the line shown last, {R, G, B}
    import "DPI-C" function int unsigned sprite_engine_shown(input chandle model, input int x);
    // Dot x of the line buffer drawn last. part 0: C. part 1: 16 drawn, 15:12 collision
    // flags, 11:9 PRI, 8:0 K
    import "DPI-C" function int unsigned sprite_engine_drawn(
        input chandle model, input int x, input int part);
    // The groups that met in the line drawn last, as COLLISION has them
    import "DPI-C" function int unsigned sprite_engine_pairs(input chandle model);
    // CRC-32 of the frame's R, G and B, as the program prints it
    import "DPI-C" function int unsigned sprite_engine_crc(input chandle model);

    // A palette entry as the engine holds it
    import "DPI-C" function int unsigned sprite_engine_palette(
        input chandle model, input int entry);
    // The table: a descriptor's 16 words with origin, animation and matrix settled
    import "DPI-C" function int sprite_engine_table_size(input chandle model);
    import "DPI-C" function int unsigned sprite_engine_table(
        input chandle model, input int sprite, input int word);
    // The line table's shift for a line that is found or drawn
    import "DPI-C" function int sprite_engine_shift(input chandle model, input int line);
    // A line's list: how many sprites with n = -1, otherwise the nth one's place in the table
    import "DPI-C" function int sprite_engine_find(
        input chandle model, input int line, input int n);

    // Loads a scene file (memory, palette, registers); 1 when it could
    import "DPI-C" function int sprite_engine_scene(input chandle model, input string path);
    // 1 when a background comes in in this scene, so that it needs a model and an RTL with bg_in
    import "DPI-C" function int sprite_engine_scene_behind(input string path);
    // How many frames until the last scene's picture is as it stays: 2 when it has sprites that are
    // drawn when two groups have met, or unless they have. Between them its list in memory is
    // changed for the COLLISION given, as software would do it
    import "DPI-C" function int sprite_engine_frames(input chandle model);
    import "DPI-C" function void sprite_engine_react(input chandle model, input int unsigned collision);
    // Writes the frame as a BMP file; 1 when it could
    import "DPI-C" function int sprite_engine_picture(input chandle model, input string path);
    // Runs the C++ hand cases: how many failed
    import "DPI-C" function int sprite_engine_cases(output int checks);

    // A picture that a bench collects from the RTL: so many black dots, row by row; one of
    // them; and all of them as a BMP file, 1 when it could
    import "DPI-C" function void sprite_engine_canvas(input int dots);
    import "DPI-C" function void sprite_engine_canvas_dot(input int n, input int unsigned rgb);
    import "DPI-C" function int sprite_engine_canvas_save(
        input string path, input int width, input int height);

endpackage : sprite_engine_model_pkg
`default_nettype wire
