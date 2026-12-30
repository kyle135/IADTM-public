//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_model_tb.sv
//  Module:      sprite_engine_model_tb
//  Description:
//      Checks that the reference model can be used from SystemVerilog: hand cases built
//      here and drawn over DPI, each imported function called at least once, then the C++
//      hand cases in this simulator. There is no RTL in it. With +SCENE=<file> and
//      +CRC=<hex> it also draws a scene file, and its picture must have the CRC that the
//      stand-alone program printed.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_model_tb;
    import sprite_engine_model_pkg::*;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int unsigned IRQ_STATUS = 'h08;
    localparam int unsigned IRQ_ENABLE = 'h0C;
    localparam int unsigned CTRL       = 'h20;
    localparam int unsigned LIST_ADR   = 'h24;
    localparam int unsigned SCREEN     = 'h28;
    localparam int unsigned COLLISION  = 'h34;
    localparam int unsigned STAT_LOST  = 'h68;
    localparam int unsigned PAL_ADR    = 'h6C;
    localparam int unsigned PAL_DAT    = 'h70;
    localparam int unsigned LIST       = 'h1000;
    localparam int unsigned TEX        = 'h8000;
    localparam int unsigned OPAQUE     = 'h1080_8080;       // ALPHA 16, TINT 80h
    localparam int          W          = 8;                 // the picture is 8 x 2
    localparam int          H          = 2;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // verilator tracing_off
    // (Verilator 5.020 writes C++ that does not compile for a traced chandle)
    chandle      model;
    // verilator tracing_on
    int          checks;
    int          failed;
    int unsigned picture [H][W];

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    function automatic void check(input int unsigned got, input int unsigned want,
                                  input string what);
        checks++;
        if (got !== want) begin
            failed++;
            $display("[FAIL] %s: got %08x, want %08x", what, got, want);
        end
    endfunction

    function automatic void write(input int unsigned adr, input int unsigned data);
        check(sprite_engine_write(model, adr, data, 'hF), 1, "a register write");
    endfunction

    function automatic int unsigned read(input int unsigned adr);
        int unsigned data;
        check(sprite_engine_read(model, adr, data), 1, "a register read");
        return data;
    endfunction

    // Descriptor n: a box at (x, y) with its texture one texel a dot
    function automatic void sprite(input int n, input int unsigned ctrl, input int x, input int y,
                                   input int bw, input int bh, input int unsigned color);
        automatic int unsigned a = LIST + 64 * n;
        for (int i = 0; i < 16; i++) sprite_engine_poke(model, a + 4 * i, 0);
        sprite_engine_poke(model, a,      ctrl);
        sprite_engine_poke(model, a + 8,  {16'(y), 16'(x)});
        sprite_engine_poke(model, a + 12, {16'(bh - 1), 16'(bw - 1)});
        sprite_engine_poke(model, a + 16, TEX);
        sprite_engine_poke(model, a + 20, {16'(bh - 1), 16'(bw - 1)});
        sprite_engine_poke(model, a + 24, 8);
        sprite_engine_poke(model, a + 28, color);
    endfunction

    // One frame as the raster runs it, its dots taken line by line
    function automatic void frame();
        sprite_engine_frame_go(model, -1);
        for (int line = -2; line < H; line++) begin
            sprite_engine_line_go(model, line);
            if (line >= 0)
                for (int x = 0; x < W; x++) picture[line][x] = sprite_engine_shown(model, x);
        end
    endfunction

    function automatic void check_line(input int y, input int unsigned want [W], input string what);
        for (int x = 0; x < W; x++) check(picture[y][x], want[x], $sformatf("%s, dot %0d", what, x));
    endfunction

    //-----------------------------------------------------------------------------------
    // Hand cases
    //-----------------------------------------------------------------------------------
    function automatic void hand_cases();
        automatic int unsigned data;
        model = sprite_engine_new(256, 128, 640, 16, 1);
        check(sprite_engine_write(model, 'h74, 0, 'hF), 0, "no register there");
        check(sprite_engine_read(model, 'h74, data), 0, "none to read either");
        write(SCREEN, {16'(H - 1), 16'(W - 1)});
        write(CTRL, 1);
        write(LIST_ADR, LIST);
        write(IRQ_ENABLE, 'h04);

        // White box, 3 x 1 at (2, 0); half see-through red over all of it (7):
        // (255 + 0) / 2 = 127.5 over white, and over the background 204060 half of that
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++) sprite_engine_background(model, x, y, 'h204060, 0);
        sprite(0, 'h0008_0400, 0, 0, 8, 1, 'h0880_0000);    // SOLID, group 1, ALPHA 8, red
        sprite(1, 'h0010_0400, 2, 0, 3, 1, OPAQUE);         // SOLID, group 2
        sprite(2, 'h0000_0002, 0, 0, 1, 1, OPAQUE);         // the end
        check(sprite_engine_irq(model), 0, "no interrupt yet");
        frame();
        check_line(0, '{'h902030, 'h902030, 'hFF8080, 'hFF8080, 'hFF8080, 'h902030, 'h902030, 'h902030},
                   "red over white and the background");
        check_line(1, '{W{'h204060}}, "the background alone");
        check(read(COLLISION), 'h002, "groups 1 and 2 meet");
        check(sprite_engine_irq(model), 1, "FRAME");
        write(IRQ_STATUS, 'hFF);
        check(read(IRQ_STATUS), 0, "cleared");
        check(sprite_engine_width(model), W, "width");
        check(sprite_engine_height(model), H, "height");
        check(sprite_engine_table_size(model), 2, "two sprites loaded");
        check(sprite_engine_table(model, 1, 2), 2, "the second one's XY");
        check(sprite_engine_table(model, 1, 8), 'h10000, "its step, settled without AFFINE");
        check(sprite_engine_find(model, 0, -1), 2, "both are on line 0");
        check(sprite_engine_find(model, 0, 1), 1, "the second of them");
        check(sprite_engine_find(model, 1, -1), 0, "none on line 1");
        check(sprite_engine_drawn(model, 3, 0), 0, "nothing in the line buffer for line 1");
        // The line buffer of line 0: at dot 0, C = 128, 0, 0 and K = 128; at dot 2 K = 256
        sprite_engine_frame_go(model, -1);
        sprite_engine_line_go(model, -1);
        check(sprite_engine_drawn(model, 0, 0), 'h800000, "C beside the box");
        check(sprite_engine_drawn(model, 0, 1), 'h11080, "drawn, group 1, PRI 0, K 128");
        check(sprite_engine_drawn(model, 2, 1), 'h13100, "drawn, groups 1 and 2, PRI 0, K 256");

        // Time runs out: the list after one descriptor, line 0 after 5 dots
        sprite_engine_frame_go(model, 1);
        check(sprite_engine_table_size(model), 1, "a list that wasn't loaded in time");
        write(IRQ_STATUS, 'hFF);
        sprite_engine_cut(model, 0, 0, 5);
        frame();
        check_line(0, '{'h902030, 'h902030, 'h902030, 'h902030, 'h902030, 'h204060, 'h204060, 'h204060},
                   "a line cut after 5 dots");
        check(read(STAT_LOST), 1, "one line not finished");

        // Texels: 8 bits, indices 1, 2, 0 (clear), 1 on line 1, then a read with an error
        write(PAL_ADR, 1);
        write(PAL_DAT, 'h10_112233);
        write(PAL_DAT, 'h10_445566);
        sprite_engine_poke(model, TEX, 'h0100_0201);
        check(sprite_engine_peek(model, TEX + 1), 'h00010002, "memory, at any byte");
        sprite(0, 'h0000_0100, 1, 1, 4, 1, OPAQUE);
        sprite(1, 'h0000_0002, 0, 0, 1, 1, OPAQUE);
        frame();
        check_line(1, '{'h204060, 'h112233, 'h445566, 'h204060, 'h112233, 'h204060, 'h204060, 'h204060},
                   "indexed texels");
        write(IRQ_STATUS, 'hFF);
        sprite_engine_bad_memory(model, TEX, 32);
        frame();
        check_line(1, '{W{'h204060}}, "texels of a read with an error");
        check(read(IRQ_STATUS) >> 7, 1, "BUS_ERR");
        sprite_engine_reset(model);
        check(read(CTRL), 0, "reset");
        sprite_engine_free(model);
    endfunction

    //-----------------------------------------------------------------------------------
    // A scene file, against the stand-alone program's CRC
    //-----------------------------------------------------------------------------------
    function automatic void scene();
        automatic string       path;
        automatic string       bmp;
        automatic int unsigned crc;
        if (!$value$plusargs("SCENE=%s", path)) return;
        model = sprite_engine_new(256, 128, 640, 16, sprite_engine_scene_behind(path));
        check(sprite_engine_scene(model, path), 1, "the scene can be read");
        for (int frame = 0; frame < sprite_engine_frames(model); frame++) begin
            if (frame > 0) sprite_engine_react(model, read(COLLISION));
            sprite_engine_frame_go(model, -1);
            for (int line = -2; line < sprite_engine_height(model); line++)
                sprite_engine_line_go(model, line);
        end
        if ($value$plusargs("CRC=%h", crc)) check(sprite_engine_crc(model), crc, "the scene's CRC");
        if ($value$plusargs("PICTURE=%s", bmp)) check(sprite_engine_picture(model, bmp), 1, "the picture");
        $display("%s: crc %08x over DPI", path, sprite_engine_crc(model));
        sprite_engine_free(model);
    endfunction

    initial begin : TEST
        int cpp_checks;
        int cpp_failed;
        checks = 0;
        failed = 0;
        hand_cases();
        scene();
        cpp_failed = sprite_engine_cases(cpp_checks);
        if (failed == 0 && cpp_failed == 0 && cpp_checks > 0)
            $display("PASS: %0d checks here and %0d in C++", checks, cpp_checks);
        else
            $display("SIMULATION FAIL: %0d of %0d checks here and %0d of %0d in C++",
                     failed, checks, cpp_failed, cpp_checks);
        $finish;
    end : TEST

endmodule : sprite_engine_model_tb
`default_nettype wire
