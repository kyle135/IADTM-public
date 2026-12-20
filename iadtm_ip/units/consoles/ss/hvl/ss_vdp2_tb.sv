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
//      +STOP (end at the first wrong scene).
//      Checks: v2_frame   every dot of every frame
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
    logic [31:0] wdat = '0;
    logic        vblank, pix_ce, hs, vs, de;
    logic [7:0]  r, g, b;

    // VDP1's framebuffer on display and the line buffer
    logic [7:0]  fb [262144];
    int          tvm = -1;
    logic        spr_load, spr_half, spr_b8;
    logic [8:0]  spr_line, spr_x;
    logic [15:0] spr_dat = '0, spr_q = '0;
    logic [15:0] lbuf [2][352];
    assign spr_b8 = (tvm >= 0) && tvm[0];
    always @(posedge clk) begin
        if (spr_load)
            for (int x = 0; x < 352; x++) begin
                automatic int a = int'(spr_line) * ((tvm == 3) ? 512 : 1024);
                lbuf[spr_line[0]][x] = (tvm < 0) ? 16'd0 : tvm[0] ? {8'd0, fb[a + x]}
                                     : {fb[a + 2 * x], fb[a + 2 * x + 1]};
            end
        spr_q   <= (spr_x < 352) ? lbuf[spr_half][spr_x] : 16'hDEAD;
        spr_dat <= spr_q;
    end

    /* verilator lint_off PINCONNECTEMPTY */
    ss_vdp2 dut (
        .i_clk(clk), .i_ce_dot(ce_dot), .i_rst_n(rst_n),
        .i_b_req(req), .i_b_sel(2'd2), .i_b_ofs(ofs), .i_b_we(we), .i_b_be(be),
        .i_b_wdat(wdat), .o_b_ready(ready), .o_b_rdat(),
        .o_spr_load(spr_load), .o_spr_line(spr_line), .o_spr_half(spr_half), .o_spr_x(spr_x),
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

    // The scene and its picture
    localparam int FIXED = 512 + 4096 + 524288;
    logic [7:0] st [FIXED + 6 * 1024];
    logic [7:0] want [352 * 240 * 3];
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
    int    fl, fd, part = 0, parts = 1, k = 0, scenes = 0, dots = 0, got, next_tvm;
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
               $fscanf(fl, "%d %d %d %s %d", width, height, n_wr, name, next_tvm) == 5) begin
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
        $display("check v2_frame: %0d scenes, %0d dots", scenes, dots);
        if (scenes == 0) errors++;
        if (errors != 0) $fatal(1, "ss_vdp2_tb: FAIL (%0d errors)", errors);
        $display("ss_vdp2_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
