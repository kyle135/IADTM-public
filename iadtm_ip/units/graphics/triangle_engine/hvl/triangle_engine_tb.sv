//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_tb.sv
//  Module:      triangle_engine_tb
//  Description:
//      The engine against its model with random pictures. A program writes them as software would,
//      while the raster goes on: triangles of one dot, narrow ones, meshes with shared edges whose corners lie exactly
//      on the middles of dots, ones as large as the numbers allow, and ones without area; shaded, added,
//      from behind; with depths that are often equal. Most lines begin when the one before is
//      finished, some earlier, so that it is late. The display takes dots at its own pace.
//
//      In half of the sets corners come from the geometry unit as well: things as a game has them, some so
//      near that the program has to cut them; numbers of the whole range; corners exactly on the edges of
//      what can be seen; and more to be cut than the list has room for.
//
//      +SEED=n  +PICTURES=n (sets of triangles)
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_tb;
    import triangle_engine_model_pkg::*;
`include "triangle_engine_bench.svh"

    int                 seed = 1, sets = 60;
    bit                 finished = 1'b0;        // The program has ended
    bit                 blank = 1'b0;           // A set was shown: the raster waits for the program
    int                 pace = 0;               // How the display takes dots
    bit                 misused = 1'b0, overed = 1'b0, lost = 1'b0;
    int                 cuts = 0;

    function automatic int below(input int n);
        below = int'($urandom_range(n - 1));
    endfunction

    // ---- The display ----
    always @(posedge clk) begin : DISPLAY
        if (line_go) pace <= below(8);
        case (pace)
            0:       bg_ready <= 1'($urandom);
            1:       bg_ready <= (below(5) == 0);
            2:       bg_ready <= (below(40) != 0);
            default: bg_ready <= 1'b1;
        endcase
    end : DISPLAY

    // ---- The raster ----
    task automatic raster();
        int height, n;
        while (!finished) begin
            frame_go <= 1'b1;
            @(posedge clk);
            if (dut.w_swap) blank <= 1'b1;
            frame_go <= 1'b0;
            repeat (3) @(posedge clk);
            while (blank) @(posedge clk);
            height = dut.w_double ? 480 : triangle_engine_height();
            for (int l = -2; l < height; l++) begin
                line    <= 11'(l);
                line_go <= 1'b1;
                @(posedge clk);
                line_go <= 1'b0;
                n = (below(25) == 0) ? 1 + below(below(3) == 0 ? 3000 : 900) : 0;
                if (n != 0) begin
                    cuts++;
                    repeat (n) @(posedge clk);
                end
                else begin
                    repeat (4) @(posedge clk);
                    while (dut.u_line.r_drawing || dut.u_line.r_show || dut.u_line.r_read || bg_valid) begin
                        @(posedge clk);
                        n++;
                        if (n == 2_000_000) begin
                            $display("FAIL: line %0d doesn't end", l);
                            $finish;
                        end
                    end
                    if (shown_line >= 0) check(taken == 640, "dots shown on a line", 64'(taken), 640);
                    repeat (below(4)) @(posedge clk);
                end
            end
            repeat (below(50) == 0 ? 1 : 200) @(posedge clk);
        end
    endtask

    // ---- The program ----
    logic signed [15:0] cx [0:2047], cy [0:2047];
    int                 uv_size = 0, uv_at = 0; // Where in the textures corners are, in 1/16 texel; size 0: anywhere
    int                 many = 64;              // Textures that the triangles have
    function automatic logic signed [15:0] near(input int middle, input int size);
        near = 16'(middle - size / 2 + below(size + 1));
    endfunction
    task automatic corner(input int n, input logic signed [15:0] x, input logic signed [15:0] y, input int look);
        logic [15:0] w;
        cx[n] = x;
        cy[n] = y;
        case (look)
            0:       w = 16'(30000 + 100 * below(3));                       // Often equal
            1:       w = 16'(below(8));
            2:       w = 16'(65535 - below(8));
            default: w = 16'($urandom);
        endcase
        put(16'(32768 + 16 * n), {x, y});
        put(16'(32772 + 16 * n), {w, 16'd0});
        put(16'(32776 + 16 * n), (below(4) == 0) ? 32'hFFFF_FFFF : (uv_size == 0) ? $urandom : {16'(uv_at + below(uv_size)), 16'(uv_at + below(uv_size))});
        put(16'(32780 + 16 * n), (below(3) == 0) ? {8'd0, 8'(255 * below(2)), 8'(255 * below(2)), 8'(255 * below(2))} : {8'd0, 24'($urandom)});
    endtask
    task automatic triangle(input int a, input int b, input int c, input logic [9:0] kind);
        put(16'h0030, {kind, 11'(b), 11'(a)});
        put(16'h0034, {9'd0, 1'(below(4) == 0), 6'(below(many)), 5'd0, 11'(c)});      // Fog doesn't cover some
        while (below(3) == 0) @(posedge clk);
    endtask
    function automatic logic [2:0] clear();
        clear = (below(2) == 0) ? 3'd0 : 3'($urandom);
    endfunction
    // {TEXTURE, ADD, BOTH, HOLES, PRI, CLEAR}
    function automatic logic [9:0] kind(input bit both);
        kind = {1'(below(4) != 0), 1'(below(4) == 0), both, 1'($urandom), 3'($urandom), clear()};
    endfunction

    // One picture's corners and triangles
    task automatic picture(input int style);
        int n, look, x, y, a, b, m;
        logic [9:0] k;
        look = below(6);
        case (below(4))
            0:       uv_size = 0;
            1:       uv_size = 300;
            2:       uv_size = 3000;
            default: uv_size = 20000;
        endcase
        uv_at = below(40000);
        many  = (below(2) == 0) ? 64 : 2;
        // Far away, and at the textures' far end: W is so small that what is cut off it makes U and V too large
        if (below(5) == 0) begin
            look    = 1;
            uv_size = 500;
            uv_at   = 65535 - 500;
        end
        case (style)
            // Small ones all over the place, some off the screen
            0, 1: begin
                n = 20 + below(150);
                for (int i = 0; i < n; i++) begin
                    x = below(11000) - 300;
                    y = below(8300) - 300;
                    m = (style == 1) ? 24 : 40 + below(900);
                    for (int j = 0; j < 3; j++) corner(3*i + j, near(x, m), near(y, m), look);
                    triangle(3*i, 3*i + 1, 3*i + 2, kind(1'b1));
                end
            end
            // A mesh, bent or straight, its corners on the middles of dots or on their edges; as light, so that no dot may come twice
            2, 3: begin
                m = 9;
                b = 16 * (4 + below(20));
                x = below(3000);
                y = below(2000);
                k = kind(1'b0);
                if (style == 2) k[8] = 1'b1;
                for (int i = 0; i < m * m; i++)
                    corner(2047 - i, 16'(((x + b * (i % m)) & ~15) + 8 * below(2) + ((style == 3) ? near(0, b / 2) : 0)),
                                     16'(((y + b * (i / m)) & ~15) + 8 * below(2) + ((style == 3) ? near(0, b / 2) : 0)), look);
                for (int i = 0; i < m - 1; i++)
                    for (int j = 0; j < m - 1; j++) begin
                        a = 2047 - (i * m + j);
                        triangle(a, a - 1, a - m, k);
                        triangle(a - 1, a - m - 1, a - m, k);
                    end
            end
            // As large as can be
            4: begin
                n = 6 + below(10);
                for (int i = 0; i < 3 * n; i++) corner(i, (below(4) == 0) ? (1'($urandom) ? 16'sh7FFF : 16'sh8000) : 16'($urandom), (below(4) == 0) ? (1'($urandom) ? 16'sh7FFF : 16'sh8000) : 16'($urandom), look);
                for (int i = 0; i < n; i++) triangle(3*i, 3*i + 1, 3*i + 2, kind(1'b1));
            end
            // Narrow ones: two corners close together, the third far off; or nearly in a line
            5: begin
                n = 40 + below(60);
                for (int i = 0; i < n; i++) begin
                    x = below(9000);
                    y = below(6000);
                    corner(3*i, 16'(x), 16'(y), look);
                    corner(3*i + 1, near(x, 40), near(y, 40), look);
                    a = below(9000);
                    b = below(7600);
                    corner(3*i + 2, 16'(a), 16'(b), look);
                    if (below(3) == 0) corner(3*i + 1, near((x + a) / 2, 6), near((y + b) / 2, 6), look);
                    triangle(3*i, 3*i + 1, 3*i + 2, kind(1'b1));
                end
            end
            // Without area, level, upright, on the first and last lines
            6: begin
                n = 60;
                for (int i = 0; i < n; i++) begin
                    x = below(5000);
                    y = (below(3) == 0) ? 16 * (239 + 240 * below(2)) + below(32) : (below(2) == 0) ? below(40) - 20 : below(3800);
                    a = below(4);
                    corner(3*i, 16'(x), 16'(y), look);
                    corner(3*i + 1, 16'((a == 0) ? x : x + below(800)), 16'((a == 1) ? y : y + below(40)), look);
                    corner(3*i + 2, 16'((a == 2) ? x : x - below(800)), 16'((a == 3) ? y : y - below(40)), look);
                    triangle(3*i, (below(12) == 0) ? 3*i : 3*i + 1, 3*i + 2, kind(1'b1));
                end
            end
            // Glass and light in pairs, each a little nearer: one ends on the very dot on which the next begins, which then has to
            // see it. Both are wide enough for the next to be ready by then, so it follows as closely as can be
            7: begin
                n = 60 + below(60);
                x = 16 * (30 + below(250));
                y = 16 * below(200);
                for (int i = 0; i < n; i++) begin
                    a = 16 * (12 + below(12));
                    for (int j = 0; j < 3; j++) begin
                        if (i % 2 == 0) put(16'(32768 + 16 * (3*i + j)), {16'((j == 0) ? x - a : x), 16'((j == 2) ? y + 2000 : y)});
                        else            put(16'(32768 + 16 * (3*i + j)), {16'((j == 1) ? x - 16 + a : x - 16), 16'((j == 2) ? y + 2000 : y)});
                        put(16'(32772 + 16 * (3*i + j)), {16'(20000 + 100 * i), 16'd0});
                        put(16'(32780 + 16 * (3*i + j)), {8'd0, 24'($urandom)});
                    end
                    // Texels, or not: the corners of the last picture say which
                    triangle(3*i, 3*i + 1, 3*i + 2, {1'(below(4) == 0), 1'(below(4) == 0), 1'b1, 1'b0, 3'($urandom), 3'(1 + below(7))});
                end
            end
            // Very many
            default: begin
                n = 1000 + below(60);
                for (int i = 0; i < 300; i++) corner(i, near(2500 + 40 * (i / 3), 200), near(1200 + 60 * (i % 90), 200), look);
                for (int i = 0; i < n; i++) begin
                    a = 3 * below(100);
                    triangle(a, a + 1, a + 2, {1'(below(4) == 0), 1'(below(4) == 0), 1'b1, 4'($urandom), clear()});
                end
            end
        endcase
    endtask

    // ---- The geometry unit ----
    int                 stands = 0;             // Which kind of camera
    int                 fx = 0, fy = 0, mx = 0, my = 0, nearest = 0;
    function automatic logic [15:0] any16();
        case (below(6))
            0:       any16 = 16'h7FFF;
            1:       any16 = 16'h8000;
            2:       any16 = 16'(below(5) - 2);
            default: any16 = 16'($urandom);
        endcase
    endfunction
    task automatic matrix(input int n, input int m00, input int m01, input int m02, input int m10, input int m11, input int m12, input int m20, input int m21, input int m22,
                          input int tx, input int ty, input int tz);
        put(16'(4096 + 32 * n),      {16'(m00), 16'(m01)});
        put(16'(4096 + 32 * n + 4),  {16'(m02), 16'(m10)});
        put(16'(4096 + 32 * n + 8),  {16'(m11), 16'(m12)});
        put(16'(4096 + 32 * n + 12), {16'(m20), 16'(m21)});
        put(16'(4096 + 32 * n + 16), {16'(m22), 16'($urandom)});
        put(16'(4096 + 32 * n + 20), tx);
        put(16'(4096 + 32 * n + 24), ty);
        put(16'(4096 + 32 * n + 28), tz);
    endtask
    task automatic space(input int n, input logic [15:0] x, input logic [15:0] y, input logic [15:0] z);
        put(16'(16384 + 8 * n), {x, y});
        put(16'(16388 + 8 * n), {z, 16'($urandom)});
    endtask
    task automatic run(input int m, input int first, input int last);
        put(16'h007C, {5'(m), 5'($urandom), 11'(last), 11'(first)});
    endtask
    // How they look, while others are being turned
    task automatic paint(input int n);
        put(16'(32776 + 16 * n), $urandom);
        put(16'(32780 + 16 * n), $urandom);
    endtask
    // What has to be cut: as the program would, or only taken off the list, or left there
    task automatic cutting(input int spare);
        logic [31:0] got;
        int          n, how;
        how = below(8);
        do get(16'h0024, got); while (got[3]);
        get(16'h0080, got);
        check(got == triangle_engine_cut(0), "CUT_STAT", 64'(got), 64'(triangle_engine_cut(0)));
        if (how == 0) return;
        n = (how == 1) ? 0 : triangle_engine_cutter(32'(spare));
        while (triangle_engine_cut(0) != 0) begin
            get(16'h0084, got);
            check(got == triangle_engine_cut(1), "CUT_A", 64'(got), 64'(triangle_engine_cut(1)));
            get(16'h0088, got);
            check(got == triangle_engine_cut(2), "CUT_B", 64'(got), 64'(triangle_engine_cut(2)));
            void'(triangle_engine_cut(3));
            if (how == 2 && below(20) == 0) return;
        end
        get(16'h0080, got);
        check(got == 0, "CUT_STAT, all taken", 64'(got), 0);
        if (how == 2) get(16'h0088, got);       // From an empty list: nothing happens
        for (int i = 0; i < n; i++) put(16'(triangle_engine_piece_adr(i)), triangle_engine_piece_dat(i));
    endtask

    task automatic things(input int style);
        int n, m, first, a, b, c, s, m0;
        real u, v, k;
        logic [31:0] got;
        n = 0;
        // The camera. In style 2 its numbers are such that corners lie exactly on the edges
        fx = (style == 1) ? int'(any16()) : (style == 2) ? 1024 << below(4) : 1000 + below(8000);
        fy = (style == 1) ? int'(any16()) : (style == 2) ? 1024 << below(4) : 1000 + below(8000);
        mx = (style == 1) ? int'(any16()) : (style == 2) ? 512 * below(20) : 2560 * (1 + below(2)) + below(200);
        my = (style == 1) ? int'(any16()) : (style == 2) ? 512 * below(15) : 1920 * (1 + below(2)) + below(200);
        nearest = (style == 1) ? int'(any16()) : (style == 2) ? ((below(4) == 0) ? 0 : 1 << below(16)) : 2000 + below(30000);
        put(16'h0070, {16'(fx), 16'(fy)});
        put(16'h0074, {16'(mx), 16'(my)});
        put(16'h0078, {16'($urandom), 16'(nearest)});
        case (style)
            // Boxes that turn, some around the viewer. Each has a matrix of its own, which stays until the set is shown
            0, 3: begin
                m0 = below(32);
                for (int t = 0; t < ((style == 3) ? 6 : 4 + below(24)); t++) begin
                    u = real'(below(6283)) / 1000.0;
                    v = real'(below(6283)) / 1000.0;
                    k = 16384.0 * (0.3 + real'(below(1600)) / 1000.0);
                    m = (m0 + t) % 32;
                    s = (style == 3) ? 3000 : 50 + below(800);
                    matrix(m, int'(k * $cos(u)), 0, int'(-k * $sin(u)), int'(-k * $sin(v) * $sin(u)), int'(k * $cos(v)), int'(-k * $sin(v) * $cos(u)),
                           int'(k * $cos(v) * $sin(u)), int'(k * $sin(v)), int'(k * $cos(v) * $cos(u)),
                           (below(2001) - 1000) * 256, (below(1601) - 800) * 256, (style == 3) ? 0 : (below(4000) - 300) * 256);
                    first = n;
                    for (int i = 0; i < 8; i++) begin
                        space(n + i, 16'(i[0] ? s : -s), 16'(i[1] ? s : -s), 16'(i[2] ? s : -s));
                        if (below(2) == 0) paint(n + i);
                    end
                    n += 8;
                    run(m, first, n - 1);
                    if (below(3) == 0) for (int i = 0; i < 8; i++) paint(first + i);
                    // Its faces and others: any three of its corners. In style 3 so many that the list is full
                    for (int i = 0; i < ((style == 3) ? 40 : 12); i++) triangle(first + below(8), first + below(8), first + below(8), kind(1'b1));
                end
            end
            // Anything
            1: begin
                n = 200 + below(400);
                for (int i = 0; i < 32; i++) matrix(i, int'(any16()), int'(any16()), int'(any16()), int'(any16()), int'(any16()), int'(any16()), int'(any16()), int'(any16()), int'(any16()),
                                                    int'($urandom) >>> below(24), int'($urandom) >>> below(24), int'($urandom) >>> below(24));
                for (int i = 0; i < n; i++) space(i, 16'($signed(any16()) >>> below(12)), 16'($signed(any16()) >>> below(12)), 16'($signed(any16()) >>> below(12)));
                // Again and again, before a triangle has them
                if (below(6) == 0) run(below(32), 0, 2047);
                for (int t = 0; t < 20; t++) begin
                    a = below(n);
                    b = a + below(40);
                    if (b >= n) b = n - 1;
                    if (below(8) == 0) run(below(32), a + 1, a);        // None at all
                    run(below(32), a, b);
                end
                // Then bit by bit, each with triangles of all there are by then
                a = 0;
                while (a < n) begin
                    b = a + below(40);
                    if (b >= n) b = n - 1;
                    run(below(32), a, b);
                    if (below(2) == 0) put(16'(32768 + 16 * (a + below(b - a + 1)) + 8), $urandom);
                    for (int i = 0; i < 6; i++) triangle(below(b + 1), below(b + 1), a + below(b - a + 1), kind(1'b1));
                    a = b + 1;
                end
            end
            // On the edges, or one step beside them. Nothing is turned, so that the numbers stay as they are
            default: begin
                n = 300;
                matrix(5, 16384, 0, 0, 0, 16384, 0, 0, 0, 16384, 0, 0, 0);
                matrix(6, 64, 0, 0, 0, 64, 0, 0, 0, 64, 0, 0, 0);       // A 256th: every step of the depth
                for (int i = 0; i < n; i++) begin
                    c = (below(3) == 0) ? 1 << below(15) : (below(3) == 0) ? nearest / 256 + below(3) - 1 : 1 + below(2000);
                    if (i >= n / 2) c = (below(2) == 0) ? nearest + below(3) - 1 : 1 << below(15);
                    a = (below(4) == 0) ? 8 * c * (2 * below(2) - 1) : -(mx - ((below(2) == 0) ? 0 : dut.w_double_set ? 5120 : 10240)) * c / fx;
                    b = (below(4) == 0) ? 8 * c * (2 * below(2) - 1) : (my - ((below(2) == 0) ? 0 : dut.w_double_set ? 3840 : 7680)) * c / fy;
                    space(i, 16'(a + below(3) - 1), 16'(b + below(3) - 1), 16'(c));
                end
                run(5, 0, n / 2 - 1);
                run(6, n / 2, n - 1);
                for (int i = 0; i < 150; i++) triangle(below(n), below(n), below(n), kind(1'b1));
            end
        endcase
        // The next ones may have been among those to be turned
        if (style == 1) do get(16'h0024, got); while (got[3]);
        // Some by their place on the screen, among the others: they are never held back
        for (int i = 0; i < 20; i++) begin
            a = 1900 + 3 * i;
            for (int j = 0; j < 3; j++) corner(a + j, 16'(below(9000)), 16'(below(7000)), 3);
        end
        for (int i = 0; i < 20; i++) begin
            a = 1900 + 3 * i;
            triangle(a, a + 1, a + 2, kind(1'b1));
        end
        cutting(1000);
    endtask

    logic [31:0] tex_base = '0;
    int          bad_then = 0;
    logic [31:0] pair;
    task automatic texture(input int n);
        logic [31:0] adr;
        case (below(4))
            0:       adr = $urandom;
            1:       adr = (below(2) == 0) ? tex_base + 32'(64 * below(300)) : tex_base ^ (32'h40 << below(26));      // One bit apart: only the tag tells them from each other
            2:       adr = 32'hFFFF_FFC0 - 32'(64 * below(20));
            default: begin adr = $urandom; tex_base = adr; end
        endcase
        put(16'h0040, 32'(n));
        put(16'h0044, {adr[31:6], 3'($urandom), 3'($urandom)});
    endtask

    // None, over the whole depth, or only where W is about what many corners have; slow or all at once
    task automatic fog();
        logic [31:0] got, want;
        want = $urandom;
        if (below(3) == 0) want[31:24] = 8'hFF;
        if (below(4) == 0) want[23:0] = 24'hFFFFFF;
        put(16'h0094, want);
        get(16'h0094, got);
        check(got == want, "FOG_COLOR", 64'(got), 64'(want));
        case (below(5))
            0:       want = 0;
            1:       want = 32'hFFFF;
            2:       want = 32'(30000 + below(400));
            3:       want = 32'(below(20));
            default: want = 32'(below(65536));
        endcase
        put(16'h0098, want | ($urandom << 16));                 // Its upper half isn't kept
        get(16'h0098, got);
        check(got == want, "FOG_FROM", 64'(got), 64'(want));
        want = $urandom;
        want = want >> (16 + below(12));
        if (below(4) == 0) want = 32'hFFFF_FFFF;
        put(16'h009C, want);
    endtask

    task automatic program_();
        logic [31:0] got;
        bit          err;
        logic [6:0]  want;
        int          style;
        for (int s = 0; s < sets; s++) begin
            style = (s % 30 == 29) ? 8 : below(8);
            if (below(2) == 0) things(below(4));
            else picture(style);
            repeat (2) @(posedge clk);
            get(16'h0060, got);
            overed = (triangle_engine_over() != 0);
            lost   = (triangle_engine_lost() != 0);
            // Half of the programs wait until all is worked out, and look at the counts; the others don't
            if (below(2) == 0) begin
                // The last ones may still be in the queue
                do get(16'h0024, got); while (got[2]);
                check(got == 32'h1, "STATE before COMMIT", 64'(got), 1);
                get(16'h0060, got);
                check(got == {5'd0, 11'(triangle_engine_kept()), 5'd0, 11'(triangle_engine_handed())}, "STAT_SET", 64'(got), 64'(triangle_engine_kept() * 65536 + triangle_engine_handed()));
                get(16'h008C, got);
                check(got == 32'(triangle_engine_outside() * 65536 + triangle_engine_to_cut()), "STAT_GEO", 64'(got), 64'(triangle_engine_outside() * 65536 + triangle_engine_to_cut()));
                check(triangle_engine_to_come() == 0, "corners or triangles not done", 64'(triangle_engine_to_come()), 0);
            end
            // While the last set is still shown, whose fog stays as it is; sometimes only after COMMIT
            if (below(3) != 0) fog();
            // A picture ends before the set is handed over: the next one still has the old set, and its fog
            if (below(3) == 0) begin
                @(posedge clk);
                while (!frame_go) @(posedge clk);
                @(posedge clk);
            end
            put(16'h0028, 32'h1);
            if (below(4) == 0) fog();
            // What isn't FREE can't be written
            misused = (below(3) == 0);
            if (misused) begin
                case (below(7))
                    0: bus(1'b1, 16'h8000, 32'h12345678, got, err);
                    1: bus(1'b1, 16'h0034, 32'h1, got, err);
                    2: bus(1'b1, 16'h0028, 32'h1, got, err);
                    3: bus(1'b1, 16'h007C, 32'h1, got, err);
                    4: bus(1'b1, 16'h4008, 32'h1, got, err);
                    5: bus(1'b1, 16'h1008, 32'h1, got, err);
                    default: bus(1'b1, 16'h0030, 32'h1, got, err);
                endcase
                repeat (2) @(posedge clk);
            end
            while (!blank) begin
                @(posedge clk);
                if (below(300) == 0 && !blank) get(16'h0024, got);
            end
            // Shown now. What happened until then
            get(16'h0024, got);
            check(got == 32'h1, "STATE after the change", 64'(got), 1);
            get(16'h0068, got);
            check(got == 32'(last_lates), "STAT_LATE", 64'(got), 64'(last_lates));
            get(16'h0064, got);
            check(got[15:0] == last_slowest, "STAT_LINE", 64'(got[15:0]), 64'(last_slowest));
            get(16'h006C, got);
            check(got == 32'(last_fetched), "STAT_READS", 64'(got), 64'(last_fetched));
            get(16'h0090, got);
            check(got == 32'(last_passed), "STAT_PASSED", 64'(got), 64'(last_passed));
            all_passed += 64'(last_passed);
            get(16'h0008, got);
            want = {lost, misused, bad_beats != bad_then, overed, 1'b0, 2'b11};
            check((got[6:0] & 7'b1111011) == want, "IRQ_STATUS", 64'(got[6:0]), 64'(want));
            check(irq == |(got[5:0] & 6'b000010), "the interrupt", 64'(irq), 64'(got[1]));
            bus(1'b1, 16'h0008, 32'h7F, got, err);
            get(16'h0008, got);
            check(got == 0, "IRQ_STATUS cleared", 64'(got), 0);
            bad_then = bad_beats;
            // Other textures, some of them where others are, and another pace of the memory
            for (int i = 0; i < 8; i++) texture(below(64));
            // The first two, which many pictures use alone, differ in one bit of their address
            pair = {$urandom} & ~32'h3F;
            put(16'h0040, 0);
            put(16'h0044, pair);
            put(16'h0044, pair ^ (32'h40 << ((below(2) == 0) ? 25 : below(26))));
            put(16'h0048, 32'(below(256)));
            for (int i = 0; i < 8; i++) put(16'h004C, $urandom);
            if (below(3) == 0) triangle_engine_fill($urandom);
            case (below(6))
                0:       begin latency = 0;   jitter = 0;   gaps = 0; end
                1:       begin latency = 200; jitter = 0;   gaps = 0; end
                2:       begin latency = 30;  jitter = 170; gaps = 3; end
                3:       begin latency = 20;  jitter = 20;  gaps = 1; end
                4:       begin latency = 900; jitter = 300; gaps = 0; end      // Longer than it takes to wipe a line
                default: begin latency = 40;  jitter = 10;  gaps = 30; end
            endcase
            // The next picture's mode, and some lines' backdrop
            put(16'h0020, (below(12) == 0) ? 32'h2 : (below(5) == 0) ? 32'h1 : 32'h3);
            put(16'h0050, 32'(below(470)));
            for (int i = 0; i < 10; i++) put(16'h0054, $urandom);
            blank <= 1'b0;
            @(posedge clk);
        end
        // The last one is still to be seen whole
        repeat (3) begin
            @(posedge clk);
            while (!frame_go) @(posedge clk);
        end
        finished = 1'b1;
    endtask

    initial begin : MAIN
        logic [31:0] got;
        bit          err;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("PICTURES=%d", sets));
        void'($urandom(seed));
        triangle_engine_reset();
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);
        get(16'h0000, got);
        check(got == 32'h5445_0002, "ID", 64'(got), 64'h54450002);
        get(16'h0004, got);
        check(got == 32'h0800_0400, "CAP", 64'(got), 64'h08000400);
        bus(1'b0, 16'h00A0, '0, got, err);
        check(err, "no register at 0xA0", 64'(err), 1);
        bus(1'b1, 16'h1434, '0, got, err);
        check(err, "no register at 0x1434", 64'(err), 1);
        bus(1'b0, 16'h2000, '0, got, err);
        check(err, "no register at 0x2000", 64'(err), 1);
        put(16'h0070, 32'h1234_5678);
        get(16'h0070, got);
        check(got == 32'h1234_5678, "FOCAL", 64'(got), 64'h12345678);
        bus(1'b1, 16'h000C, 32'h2, got, err);
        put(16'h0050, 0);
        for (int i = 0; i < 480; i++) put(16'h0054, $urandom);
        triangle_engine_fill(32'(seed));
        for (int i = 0; i < 64; i++) texture(i);
        put(16'h0048, 0);
        for (int i = 0; i < 256; i++) put(16'h004C, (below(4) == 0) ? 32'h00FF_FFFF : $urandom);
        put(16'h0020, 32'h3);
        fork
            raster();
            program_();
        join
        check(swaps == sets, "sets shown", 64'(swaps), 64'(sets));
        check(lates > 0, "lines that were late", 64'(lates), 1);
        $display("seed %0d: %0d sets in %0d pictures, %0d planes, %0d lines drawn, %0d of them late, %0d dots shown, %0d reads, %0d beats with an error", seed, swaps, pictures, planes, lines, lates, all_dots, reads, bad_beats);
        $display("geometry: %0d corners turned, %0d of them with a place, %0d clocks held up; triangles: %0d to setup, %0d outside, %0d to be cut, %0d lost", corners, placed, held, judged[0], judged[1], judged[2], judged[3]);
        for (int i = 0; i < 4; i++) check((judged[i] > 0) || (sets < 40), "a kind of triangle that never came", 64'(i), 0);
        check((held > 0) || (sets < 40), "the program and the unit never write a corner at once", 0, 1);
        $display("%0d dots passed over", all_passed);
        $display("fog before %0d dots; %0d shone through it", fogged, shining);
        check(((fogged > 0) && (shining > 0)) || (sets < 40), "no fog, or nothing that it doesn't cover", fogged, shining);
        check((all_passed > 0) || (sets < 40), "no dots passed over", 0, 1);
        $display("%0d lines without a wait took %0d clocks, the model counts %0d; at most %0d more on one", free_lines, took, expected, excess);
        check(excess <= 40, "clocks of a line over what the model counts", 64'(excess), 40);
        if (errors == 0) $display("PASS: %0d checks", checks);
        else $display("FAIL: %0d of %0d checks", errors, checks);
        $finish;
    end : MAIN

    initial begin : WATCHDOG
        repeat (400) #10_000_000;
        $display("FAIL: it hangs");
        $finish;
    end : WATCHDOG
endmodule : triangle_engine_tb
`default_nettype wire
