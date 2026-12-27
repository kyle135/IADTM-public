//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_tb.sv
//  Module:      ss_vdp2_tb
//  Description:
//      VDP2's picture (Gate 5 step 3, doc/SS_GATE5.md; make vdp2_scenes): whole frames
//      of ss_vdp2 against the pictures that sw/tools/vdp2_ref.py draws of the same
//      states, dot for dot. The scenes come from sw/tools/vdp2_scenes.py.
//
//      For each scene VRAM and colour RAM are put straight into the memories (the bus
//      to them is ss_vdp2_mem_tb's); the registers go over the B-bus in V-blank, and
//      the scene's later writes after the last dot of the line before theirs. The dot
//      clock comes every 8 clocks, or in every other scene every 8 to 14 at random.
//      The sprite layer (Gate 6 step 6) comes from the scene's VDP1 framebuffer (.fb): a
//      stand-in for ss_vdp1_disp copies each line VDP2 asks for into its half of a line
//      buffer and answers reads two clocks later, as ss_vdp1_disp does (its own checks
//      are in ss_vdp1_tb).
//
//      Arguments: +DIR=<folder> (with list.txt), +PART=k +PARTS=n (every n-th scene
//      from k; default all), +DUMP=<file> (every dot of the picture, three bytes each),
//      +STOP (end at the first wrong scene), +NO_FIELDS (leave v2_fields out).
//      Checks: v2_frame   every dot of every frame
//              v2_fields  two fields in four screen modes: lines, TVSTAT's ODD, HCNT, VCNT
//              v2_video   the number of dots and lines in the picture, one vertical sync
//                         a frame, one horizontal sync a line, black outside the picture
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-19, 2026-12-20 (Gate 6 step 6: sprites)
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_vdp2_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int errors = 0;

    logic ce_dot = 1'b0, jitter = 1'b0;
    int   to_dot = 8;
    always @(posedge clk) begin
        ce_dot <= (to_dot == 1);
        to_dot <= (to_dot == 1) ? (jitter ? $urandom_range(8, 14) : 8) : to_dot - 1;
    end

    logic        req = 1'b0, we = 1'b0, ready;
    logic [18:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;
    logic        vblank, pix_ce, hs, vs, de;
    logic [7:0]  r, g, b;

    // VDP1's framebuffer on display and the line buffer
    logic [7:0]  fb [262144];
    int          tvm = -1;
    logic        spr_load, spr_half, spr_b8, spr_turn;
    logic [1:0][19:0] spr_beg;                  // TVM 2 and 3: the rotated line's X and Y
    logic [1:0][11:0] spr_stp;
    logic [8:0]  spr_named;                     // the line last asked for
    logic [8:0]  spr_line;
    logic [9:0]  spr_x;                         // in half dots
    logic        dut_fine;                      // high resolution
    int          spr_i;
    assign spr_i = (dut_fine && tvm == 1) ? int'(spr_x) : int'(spr_x[9:1]);
    logic [15:0] spr_dat = '0, spr_q = '0;
    logic [15:0] lbuf [2][704];
    assign spr_b8 = (tvm >= 0) && tvm[0];
    always @(posedge clk) begin
        if (spr_load) spr_named <= spr_line;
        if (spr_turn && (tvm == 2 || tvm == 3))
            for (int x = 0; x < 352; x++) begin
                automatic int tx = (int'($signed(spr_beg[0])) + x * int'($signed(spr_stp[0]))) >>> 9;
                automatic int ty = (int'($signed(spr_beg[1])) + x * int'($signed(spr_stp[1]))) >>> 9;
                automatic int a = ty * ((tvm == 3) ? 512 : 1024);
                lbuf[spr_named[0]][x] <= (tx < 0 || tx > 511 || ty < 0 || ty > (tvm == 3 ? 511 : 255)) ? 16'd0
                                         : (tvm == 3) ? {8'd0, fb[a + tx]} : {fb[a + 2 * tx], fb[a + 2 * tx + 1]};
            end
        if (spr_load && tvm != 2 && tvm != 3)
            for (int x = 0; x < (tvm == 1 ? 704 : 352); x++) begin
                automatic int a = int'(spr_line) * 1024;
                lbuf[spr_line[0]][x] <= (tvm < 0) ? 16'd0 : tvm[0] ? {8'd0, fb[a + x]}
                                     : {fb[a + 2 * x], fb[a + 2 * x + 1]};
            end
        spr_q   <= (spr_i < (tvm == 1 ? 704 : 352)) ? lbuf[spr_half][spr_i] : 16'hDEAD;
        spr_dat <= spr_q;
    end

    /* verilator lint_off PINCONNECTEMPTY */
    ss_vdp2 dut (
        .i_clk(clk), .i_ce_dot(ce_dot), .i_rst_n(rst_n),
        .i_b_req(req), .i_b_sel(2'd2), .i_b_ofs(ofs), .i_b_we(we), .i_b_be(be),
        .i_b_wdat(wdat), .o_b_ready(ready), .o_b_rdat(rdat),
        .o_spr_load(spr_load), .o_spr_line(spr_line),
        .o_spr_turn(spr_turn), .o_spr_beg(spr_beg), .o_spr_stp(spr_stp), .o_spr_half(spr_half), .o_spr_x(spr_x), .o_spr_fine(dut_fine),
        .i_spr_dat(spr_dat), .i_spr_b8(spr_b8),
        .o_vblank_in(), .o_vblank_out(), .o_hblank_in(), .o_vblank(vblank), .o_hres352(),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de));
    /* verilator lint_on PINCONNECTEMPTY */

    task automatic put(input int a, input logic [15:0] d);      // one register
        @(posedge clk);
        req <= 1'b1; we <= 1'b1; ofs <= 19'(a & ~3);
        be <= (a & 2) != 0 ? 4'b0011 : 4'b1100; wdat <= {d, d};
        do @(posedge clk); while (!ready);
        req <= 1'b0;
        @(posedge clk);
    endtask

    localparam logic [15:0] MODES [4] = '{16'h8000, 16'h8002, 16'h8081, 16'h80C3};

    task automatic get(input int a, output logic [31:0] d);     // two registers
        @(posedge clk);
        req <= 1'b1; we <= 1'b0; ofs <= 19'(a & ~3); be <= 4'b1111;
        do @(posedge clk); while (!ready);
        d = rdat;
        req <= 1'b0;
        @(posedge clk);
    endtask

    // Two fields in one screen mode: their lines, TVSTAT's ODD, and the counters as
    // EXTEN's read latches them (tables 2.3 and 2.4)
    task automatic fields(input logic [15:0] tvmd);
        logic lace, both, wide;
        logic [31:0] d;
        int   odd [2], len [2];
        lace = tvmd[7]; both = &tvmd[7:6]; wide = tvmd[1];
        while (!vs) @(posedge clk);
        put(0, tvmd);
        while (vs) @(posedge clk);
        while (vblank) @(posedge clk);          // a field starts
        for (int f = 0; f < 2; f++) begin
            automatic int halves = 0;
            repeat (20000) @(posedge clk);
            get(4, d);
            odd[f] = int'(d[17]);
            for (int n = 0; n < 12; n++) begin
                automatic int line, dot;
                automatic logic [15:0] h, v;
                get(0, d);                      // the latch
                line = int'(dut.r_line); dot = int'(dut.r_dot);
                get(8, d);
                h = d[31:16]; v = d[15:0];
                halves |= 1 << h[0];
                if (int'(v) != (both ? 2 * line + 1 - odd[f] : line)) begin
                    errors++; $display("FAIL v2_fields: TVMD %h: VCNT %0d on line %0d", tvmd, v, line);
                end
                if (int'(h[15:1]) > dot || int'(h[15:1]) + 2 < dot) begin
                    errors++; $display("FAIL v2_fields: TVMD %h: HCNT %h at dot %0d", tvmd, h, dot);
                end
                repeat (101 + n) @(posedge clk);
            end
            if (halves != (wide ? 3 : 1)) begin
                errors++; $display("FAIL v2_fields: TVMD %h: HCNT's lowest bit", tvmd);
            end
            while (!vs) @(posedge clk);         // from sync to sync is a field
            while (vs) @(posedge clk);
            while (vblank) @(posedge clk);
        end
        // the lines: r_line's highest value in each of two fields
        for (int f = 0; f < 2; f++) begin
            automatic int top = 0;
            while (!vblank) @(posedge clk);
            get(4, d);
            while (vblank) begin
                if (int'(dut.r_line) > top) top = int'(dut.r_line);
                @(posedge clk);
            end
            len[f] = top + 1;
            if (len[f] != ((lace && !d[17]) ? 262 : 263)) begin
                errors++; $display("FAIL v2_fields: TVMD %h: a field of %0d lines", tvmd, len[f]);
            end
        end
        if (lace ? odd[0] + odd[1] != 1 : odd[0] + odd[1] != 2) begin
            errors++; $display("FAIL v2_fields: TVMD %h: ODD is %0d, then %0d", tvmd, odd[0], odd[1]);
        end
    endtask

    // The scene and its picture
    localparam int FIXED = 512 + 4096 + 524288;
    logic [7:0] st [FIXED + 6 * 1024];
    logic [7:0] want [704 * 240 * 3];
    int    width, height, n_wr, bad, x, y, vs_n, hs_n;
    string name;
    logic  run = 1'b0, vs_q = 1'b0, hs_q = 1'b0;
    int    dump = 0;
    logic  eol = 1'b0;                          // the last dot of a line has come

    always @(posedge clk) begin
        eol <= 1'b0;
        if (pix_ce) begin
            vs_q <= vs; hs_q <= hs;
            if (vs && !vs_q) vs_n++;
            if (hs && !hs_q) hs_n++;
            if (!de && {r, g, b} != 24'd0) begin
                errors++;
                if (errors < 20) $display("FAIL v2_video: %s: not black outside the picture", name);
            end
            if (de && run) begin
                if (dump != 0) $fwrite(dump, "%c%c%c", r, g, b);
                if (y < height && x < width) begin
                    automatic int k = (y * width + x) * 3;
                    if ({r, g, b} !== {want[k], want[k + 1], want[k + 2]}) begin
                        if (bad == 0)
                            $display("FAIL v2_frame: %s: line %0d dot %0d is %02x%02x%02x, want %02x%02x%02x",
                                     name, y, x, r, g, b, want[k], want[k + 1], want[k + 2]);
                        bad++;
                    end
                end
                if (x == width - 1) begin x = 0; y++; eol <= 1'b1; end else x++;
            end
        end
    end

    function automatic logic [31:0] word(input int a);
        word = {st[a], st[a + 1], st[a + 2], st[a + 3]};
    endfunction

    string dir = ".", path, dpath;
    int    fl, fd, part = 0, parts = 1, k = 0, scenes = 0, dots = 0, got, next_tvm, even;
    initial begin
        void'($value$plusargs("DIR=%s", dir));
        void'($value$plusargs("PART=%d", part));
        void'($value$plusargs("PARTS=%d", parts));
        if ($value$plusargs("DUMP=%s", dpath)) dump = $fopen(dpath, "wb");
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (5) @(posedge clk);
        fl = $fopen({dir, "/list.txt"}, "r");
        if (fl == 0) $fatal(1, "no %s/list.txt", dir);
        while (!($test$plusargs("STOP") && errors != 0) &&
               $fscanf(fl, "%d %d %d %s %d %d", width, height, n_wr, name, next_tvm, even) == 6) begin
            k++;
            if ((k - 1) % parts != part) continue;
            path = {dir, "/", name, ".st"};
            fd = $fopen(path, "rb"); got = $fread(st, fd); $fclose(fd);
            if (got != FIXED + 6 * n_wr) $fatal(1, "%s: %0d bytes", path, got);
            path = {dir, "/", name, ".rgb"};
            fd = $fopen(path, "rb"); got = $fread(want, fd); $fclose(fd);
            if (got != 3 * width * height) $fatal(1, "%s: %0d bytes", path, got);
            if (next_tvm >= 0) begin             // after the last scene's last line
                path = {dir, "/", name, ".fb"};
                fd = $fopen(path, "rb"); got = $fread(fb, fd); $fclose(fd);
                if (got != 262144) $fatal(1, "%s: %0d bytes", path, got);
            end
            tvm = next_tvm;

            while (!vs) @(posedge clk);
            while (vs) @(posedge clk);          // blank in every mode, unlike line 224
            jitter = scenes[0];
            for (int n = 0; n < 1024; n++) dut.u_mem.r_cram[n] = word(512 + 4 * n);
            for (int n = 0; n < 32768; n++) begin
                dut.u_mem.g_bank[0].u_bank.r_mem[n] = word(4608 + 4 * n);
                dut.u_mem.g_bank[1].u_bank.r_mem[n] = word(4608 + 131072 + 4 * n);
                dut.u_mem.g_bank[2].u_bank.r_mem[n] = word(4608 + 262144 + 4 * n);
                dut.u_mem.g_bank[3].u_bank.r_mem[n] = word(4608 + 393216 + 4 * n);
            end
            for (int a = 'h0E; a < 'h120; a += 2) put(a, {st[a], st[a + 1]});
            put(0, {st[0], st[1]});
            dut.r_even = !even[0];              // of an interlaced picture this field is next
            bad = 0; x = 0; y = 0;
            while (vblank) @(posedge clk);
            run = 1'b1; vs_n = 0; hs_n = 0;
            for (int n = 0; n < n_wr; n++) begin
                automatic int a = FIXED + 6 * n;
                while (y < int'({st[a], st[a + 1]})) @(posedge clk);
                put(int'({st[a + 2], st[a + 3]}), {st[a + 4], st[a + 5]});
            end
            while (!vblank) @(posedge clk);
            repeat (40) @(posedge clk);
            run = 1'b0;
            scenes++;
            dots += width * height;
            if (bad != 0) begin
                errors++;
                $display("FAIL v2_frame: %s: %0d dots of %0d", name, bad, width * height);
            end
            if (x != 0 || y != height || hs_n != height || vs_n != 0) begin
                errors++;
                $display("FAIL v2_video: %s: %0d lines and %0d dots, %0d line syncs, %0d frame syncs",
                         name, y, x, hs_n, vs_n);
            end
        end
        while (vs) @(posedge clk);              // and one whole frame's syncs
        vs_n = 0;
        while (!vs) @(posedge clk);
        while (vs) @(posedge clk);
        if (vs_n != 1) begin errors++; $display("FAIL v2_video: %0d frame syncs in a frame", vs_n); end
        // the screen modes are shared out between the parts, like the scenes
        if (!$test$plusargs("NO_FIELDS"))
            for (int m = 0; m < 4; m++)
                if (m % parts == part) begin
                    fields(MODES[m]);
                    $display("check v2_fields: TVMD %h", MODES[m]);
                end
        $display("check v2_frame: %0d scenes, %0d dots", scenes, dots);
        if (scenes == 0) errors++;
        if (errors != 0) $fatal(1, "ss_vdp2_tb: FAIL (%0d errors)", errors);
        $display("ss_vdp2_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
