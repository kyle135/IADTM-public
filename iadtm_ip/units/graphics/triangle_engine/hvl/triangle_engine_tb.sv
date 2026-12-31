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
    bit                 misused = 1'b0, overed = 1'b0;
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
        put(16'h0034, {10'd0, 6'(below(many)), 5'd0, 11'(c)});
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

    task automatic program_();
        logic [31:0] got;
        bit          err;
        logic [5:0]  want;
        int          style;
        for (int s = 0; s < sets; s++) begin
            style = (s % 30 == 29) ? 8 : below(8);
            picture(style);
            repeat (2) @(posedge clk);
            get(16'h0060, got);
            overed = (triangle_engine_over() != 0);
            // The last ones may still be in the queue
            do get(16'h0024, got); while (got[2]);
            check(got == 32'h1, "STATE before COMMIT", 64'(got), 1);
            get(16'h0060, got);
            check(got == {5'd0, 11'(triangle_engine_kept()), 5'd0, 11'(triangle_engine_handed())}, "STAT_SET", 64'(got), 64'(triangle_engine_kept() * 65536 + triangle_engine_handed()));
            put(16'h0028, 32'h1);
            // What isn't FREE can't be written
            misused = (below(3) == 0);
            if (misused) begin
                case (below(4))
                    0: bus(1'b1, 16'h8000, 32'h12345678, got, err);
                    1: bus(1'b1, 16'h0034, 32'h1, got, err);
                    2: bus(1'b1, 16'h0028, 32'h1, got, err);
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
            get(16'h0008, got);
            want = {misused, bad_beats != bad_then, overed, 1'b0, 2'b11};
            check((got[5:0] & 6'b111011) == want, "IRQ_STATUS", 64'(got[5:0]), 64'(want));
            check(irq == |(got[5:0] & 6'b000010), "the interrupt", 64'(irq), 64'(got[1]));
            bus(1'b1, 16'h0008, 32'h3F, got, err);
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
        check(got == 32'h5445_0001, "ID", 64'(got), 64'h54450001);
        get(16'h0004, got);
        check(got == 32'h0800_0400, "CAP", 64'(got), 64'h08000400);
        bus(1'b0, 16'h0070, '0, got, err);
        check(err, "no register at 0x70", 64'(err), 1);
        bus(1'b1, 16'h1034, '0, got, err);
        check(err, "no register at 0x1034", 64'(err), 1);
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
