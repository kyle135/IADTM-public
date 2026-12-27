//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_video_tb.sv
//  Module:      qk7_video_tb
//  Description:
//      qk7_line_scaler and qk7_dvi_out together: a picture of the TurboDuo's shape (682
//      clocks a line, 526 lines, 512 x 480) at its clock, decoded again from the TMDS
//      wires. Every pixel of FRAMES frames is compared with the interpolation worked out
//      here, the syncs' lengths and places are measured, and the output may be put right
//      once only, after the reset. Line 100 is 320 pixels wide and line 101 empty.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1fs
`default_nettype none
module qk7_video_tb;
    localparam int LINE = 682, LINES = 526, H_TOTAL = 794, FRAMES = 2;
    logic clk = 0, pclk = 0, clk5 = 0, rst_n = 0, prst_n = 0;
    initial forever #23.284457 clk = ~clk;   // 20 ns x 794 / 682: rounded to 1 ps it drifts 8 pixels a frame
    // the pixel clock and five times it, in phase as from one MMCM
    initial begin
        #7;
        forever for (int i = 0; i < 10; i++) begin
            clk5 = ~i[0];
            if (i == 0) pclk = 1;
            if (i == 5) pclk = 0;
            #4;
        end
    end

    // The console
    int   h = 0, v = 300, f = 0;
    logic de, hs, vs;
    logic [23:0] rgb;
    function automatic int width(int y); return (y == 100) ? 320 : (y == 101) ? 0 : 512; endfunction
    function automatic logic [23:0] src(int x, int y, int fr);
        int k = (x * 7919 + y * 104729 + fr * 31337) & 32'h7fffffff;
        return 24'((k * 2654435 + (k >> 7)) ^ (k >> 13));
    endfunction
    always @(posedge clk) begin
        if (h == LINE - 1) begin
            h <= 0;
            if (v == LINES - 1) begin v <= 0; f <= f + 1; end else v <= v + 1;
        end else h <= h + 1;
        hs  <= !(h >= 560 && h < 641);
        vs  <= !(v == 490 || v == 491);
        de  <= (v < 480) && (h < width(v));
        rgb <= src(h, v, f);
    end

    wire [23:0] w_rgb;
    wire w_hs, w_vs, w_de, w_resync, ckp, ckn;
    wire [2:0] dp, dn;
    qk7_line_scaler #(.H_TOTAL(H_TOTAL), .V_TOTAL(LINES), .V_OFFSET(35)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(1'b1), .i_de(de), .i_hsync(hs), .i_vsync(vs), .i_rgb(rgb),
        .i_pclk(pclk), .i_prst_n(prst_n), .o_rgb(w_rgb), .o_hsync(w_hs), .o_vsync(w_vs), .o_de(w_de),
        .o_resync(w_resync));
    qk7_dvi_out dvi (.i_clk(pclk), .i_clk_5x(clk5), .i_rst_n(prst_n), .i_rgb(w_rgb), .i_hsync(w_hs),
        .i_vsync(w_vs), .i_de(w_de), .o_tmds_clk_p(ckp), .o_tmds_clk_n(ckn), .o_tmds_d_p(dp), .o_tmds_d_n(dn));

    int resyncs = 0, errors = 0;
    always @(posedge pclk) if (w_resync) resyncs++;
    task automatic bad(string s); errors++; if (errors < 10) $display("[FAIL] %s", s); endtask

    // The monitor: bits in the middle of each half of clk5, words from the clock pair's edge
    logic [9:0] sh [3];
    logic [9:0] shc = 0;
    int   n = 0;
    bit   lock = 0;
    logic mde, mhs, mvs;
    logic [23:0] mrgb;
    event word;
    function automatic logic [7:0] dec(logic [9:0] q);
        logic [7:0] d = q[9] ? ~q[7:0] : q[7:0];
        logic [7:0] r;
        r[0] = d[0];
        for (int i = 1; i < 8; i++) r[i] = q[8] ? d[i] ^ d[i-1] : ~(d[i] ^ d[i-1]);
        return r;
    endfunction
    function automatic int ctl(logic [9:0] q);          // {c1, c0}, or -1
        case (q)
            10'b1101010100: return 0;
            10'b0010101011: return 1;
            10'b0101010100: return 2;
            10'b1010101011: return 3;
            default: return -1;
        endcase
    endfunction
    always @(clk5) begin
        #2;
        if (ckp === ckn || dp !== ~dn) if (lock) bad("a pair's wires are not opposite");
        shc = {ckp, shc[9:1]};
        for (int c = 0; c < 3; c++) sh[c] = {dp[c], sh[c][9:1]};
        n++;
        if (shc == 10'b0000011111) begin
            if (lock && n != 10) bad("the clock pair is irregular");
            n = 0; lock = prst_n;
            mde  = (ctl(sh[0]) < 0);
            if (!mde) begin {mvs, mhs} = 2'(ctl(sh[0])); if (ctl(sh[1]) != 0 || ctl(sh[2]) != 0) bad("controls on green or red"); end
            mrgb = {dec(sh[2]), dec(sh[1]), dec(sh[0])};
            -> word;
        end
    end

    // The picture that ought to be there
    int   x = 0, y = 0, fr = -1, hsl = 0, since_hs = 0, lines = 0, pixels = 0;
    logic dq = 0, hq = 1, vq = 1;
    function automatic logic [23:0] want(int px, int py, int ff);
        int w = width(py), step = (w * 6554) >> 6, pos = px * step, i = pos >> 16, fx = (pos >> 8) & 255;
        logic [23:0] a = src(i, py, ff), b = src(i + 1, py, ff), r;
        if (w == 0) return 0;
        for (int c = 0; c < 3; c++)
            r[8*c +: 8] = 8'((int'(a[8*c +: 8]) * 256 + ((i + 1 >= w) ? 0 : (int'(b[8*c +: 8]) - int'(a[8*c +: 8])) * fx)) >>> 8);
        return r;
    endfunction
    always @(word) begin
        since_hs++;
        if (hq && !mhs && !mde) begin
            if (fr >= 0 && since_hs != H_TOTAL) bad($sformatf("%0d pixels from sync to sync", since_hs));
            since_hs = 0; hsl = 0; lines++;
        end
        if (!mde && !mhs) hsl++;
        if (!hq && mhs && !mde && fr >= 0 && hsl != 96) bad($sformatf("horizontal sync of %0d", hsl));
        if (vq && !mvs && !mde) begin
            if (fr >= 0 && (y != 480 || lines != LINES)) bad($sformatf("%0d picture lines, %0d lines", y, lines));
            lines = 0; y = 0;
            fr = (v >= 400) ? f : f - 1;                // this vertical sync ends the console's frame fr
            fr = fr + 1;                                // and the next picture is fr + 1
            if (resyncs == 0) fr = -1;
        end
        if (mde) begin
            if (fr >= 0) begin
                pixels++;
                if (mrgb !== want(x, y, fr)) bad($sformatf("frame %0d (%0d, %0d): %06x, not %06x", fr, x, y, mrgb, want(x, y, fr)));
            end
            x++;
        end else if (dq) begin
            if (fr >= 0 && x != 640) bad($sformatf("a line of %0d", x));
            x = 0; y++;
        end
        dq = mde; if (!mde) begin hq = mhs; vq = mvs; end
    end

    initial begin
        #500 rst_n = 1; prst_n = 1;
        wait (pixels >= FRAMES * 640 * 480);
        if (resyncs != 1) bad($sformatf("put right %0d times", resyncs));
        if (errors == 0) $display("PASS: %0d pixels of %0d frames through the DVI wires, put right once", pixels, FRAMES);
        else $display("FAIL: %0d errors", errors);
        $finish;
    end
    initial begin #120ms; $display("FAIL: no end (%0d pixels, %0d resyncs)", pixels, resyncs); $finish; end
endmodule
`default_nettype wire
