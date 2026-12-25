//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        hdmi_pmod_zedboard_tb.sv
// Module:      hdmi_pmod_zedboard_tb
// Description: Self-checking bench for hdmi_pmod_zedboard (ZedBoard + iCESugar PMOD-HDMI).
//              The module is modelled as wires from JD to the HDMI connector, as in the v1.1
//              schematic or, with `mirrored` set, with its P and N rows exchanged. A DVI
//              receiver (from dvi_demo_tb) samples the pairs at 250 Mbit/s, aligns on the
//              control tokens as a monitor does, and rebuilds 640 x 480 frames.
//               T1 pairs complementary; clock channel 0000011111; running disparity bounded;
//               T2 800 x 525 timing, 640 x 480 active, HS low 96, VS low 2 lines, red and
//                  green blank with the 00 token;
//               T3-T6 the four patterns pixel for pixel; SW2 freezes the animation;
//               T7 LD0 lock, LD4 DE seen, LD7 follows SW7;
//               T8 rows mirrored, SW7 down: the receiver still aligns, HS is inverted and
//                  every colour is d ^ FE (a negative picture);
//               T9 rows mirrored, SW7 up: T1-T3 hold again.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module hdmi_pmod_zedboard_tb;

    logic       clk = 0;
    logic [7:0] sw = 8'h00;
    bit         mirrored = 0;            // the module's P and N rows exchanged
    wire        jd_ck_p, jd_ck_n;
    wire  [2:0] jd_d_p, jd_d_n;
    wire  [7:0] led;

    always #5 clk = ~clk;                // 100 MHz

    hdmi_pmod_zedboard dut (.i_clk_100(clk), .i_sw(sw), .o_led(led),
        .o_tmds_clk_p(jd_ck_p), .o_tmds_clk_n(jd_ck_n), .o_tmds_d_p(jd_d_p), .o_tmds_d_n(jd_d_n));

    // HDMI connector
    wire        ck_p = mirrored ? jd_ck_n : jd_ck_p;
    wire        ck_n = mirrored ? jd_ck_p : jd_ck_n;
    wire  [2:0] d_p  = mirrored ? jd_d_n  : jd_d_p;
    wire  [2:0] d_n  = mirrored ? jd_d_p  : jd_d_n;

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // ------------------------------------------------------------------ receiver
    logic [9:0] win [4];                 // last ten bits per lane (0..2 = B,G,R, 3 = clock)
    bit         locked_rx = 0;
    int         bitn = 0;
    int         pn_bad = 0, clk_bad = 0, disp_max = 0;
    int         disp [3] = '{0, 0, 0};

    function automatic logic [7:0] tmds_data(input logic [9:0] w);
        logic [7:0] q = w[9] ? ~w[7:0] : w[7:0];
        logic [7:0] d;
        d[0] = q[0];
        for (int i = 1; i < 8; i++) d[i] = w[8] ? (q[i] ^ q[i-1]) : ~(q[i] ^ q[i-1]);
        return d;
    endfunction

    // control token -> {valid, c1, c0}
    function automatic logic [2:0] tmds_ctl(input logic [9:0] w);
        case (w)
            10'b1101010100: return 3'b100;
            10'b0010101011: return 3'b101;
            10'b0101010100: return 3'b110;
            10'b1010101011: return 3'b111;
            default:        return 3'b000;
        endcase
    endfunction

    // video timing and frame assembly
    int  hcnt = 0, hs_low = 0, vs_low = 0, lines = 0, de_len = 0, de_lines = 0, y = -1, x = 0;
    int  line_bad = 0, hs_bad = 0, de_bad = 0, frame_bad = 0, vs_bad = 0, ctl_bad = 0;
    bit  p_hs = 1, p_vs = 1, p_de = 0;
    int  nframes = 0;
    // Two frame buffers: one fills while the other, the last whole frame, is checked. (Copying
    // whole frames, or tracing them, makes Verilator generate more C++ than 8 GB can compile.)
    /* verilator tracing_off */
    logic [23:0] fb [614400];            // 2 x 480 x 640
    /* verilator tracing_on */
    bit          fill = 0;               // the buffer being filled
    function automatic int fb_at(input bit buf_i, input int yy, input int xx);
        return (buf_i ? 307200 : 0) + yy * 640 + xx;
    endfunction

    task automatic word(input logic [9:0] wb, input logic [9:0] wg, input logic [9:0] wr, input logic [9:0] wc);
        logic [2:0] cb = tmds_ctl(wb), cg = tmds_ctl(wg), cr = tmds_ctl(wr);
        bit de = !cb[2];
        bit hs = cb[2] ? cb[0] : p_hs;
        bit vs = cb[2] ? cb[1] : p_vs;
        if (wc !== 10'b00000_11111) clk_bad++;
        if (!de) disp = '{0, 0, 0};                      // the encoder restarts its count in blanking
        else for (int ch = 0; ch < 3; ch++) begin
            logic [9:0] w = (ch == 0) ? wb : (ch == 1) ? wg : wr;
            disp[ch] += 2 * $countones(w) - 10;
            if (disp[ch] > disp_max) disp_max = disp[ch];
            if (-disp[ch] > disp_max) disp_max = -disp[ch];
        end
        if (!de && (cg !== 3'b100 || cr !== 3'b100)) ctl_bad++;
        hcnt++;
        if (!hs) hs_low++;
        if (!vs) vs_low++;
        if (p_hs && !hs) begin
            if (nframes > 1 && hcnt != 800) line_bad++;
            hcnt = 0; lines++;
        end
        if (!p_hs && hs) begin if (nframes > 1 && hs_low != 96) hs_bad++; hs_low = 0; end
        if (de) begin
            if (y >= 0 && y < 480 && x < 640) fb[fb_at(fill, y, x)] = {tmds_data(wr), tmds_data(wg), tmds_data(wb)};
            x++; de_len++;
        end
        if (p_de && !de) begin
            if (nframes > 1 && de_len != 640) de_bad++;
            de_len = 0; x = 0; y++; de_lines++;
        end
        if (p_vs && !vs) begin                            // frame boundary
            if (nframes > 1 && (lines != 525 || de_lines != 480)) frame_bad++;
            fill = ~fill;
            lines = 0; de_lines = 0; y = 0; x = 0;
            nframes++;
        end
        if (!p_vs && vs) begin if (nframes > 1 && vs_low != 1600) vs_bad++; vs_low = 0; end
        p_hs = hs; p_vs = vs; p_de = de;
    endtask

    // Word boundary: the same control token 12 times in a row on green (no pixel data does that)
    logic [119:0] hist = '0;
    task automatic take_bit(input logic [3:0] b);
        for (int k = 0; k < 4; k++) win[k] = {b[k], win[k][9:1]};
        hist = {b[1], hist[119:1]};
        if (!locked_rx) begin
            if (tmds_ctl(win[1]) != 0 && hist === {12{win[1]}}) begin locked_rx = 1; bitn = 0; end
        end else begin
            bitn++;
            if (bitn == 10) begin bitn = 0; word(win[0], win[1], win[2], win[3]); end
        end
    endtask

    always @(posedge dut.w_clk_5x or negedge dut.w_clk_5x) if (dut.w_rst_n) begin
        #2;
        if (d_n !== ~d_p || ck_n !== ~ck_p) pn_bad++;
        take_bit({ck_p, d_p[2], d_p[1], d_p[0]});
    end

    // New set-up: forget the old alignment, frame and counts
    task automatic restart_rx();
        locked_rx = 0; hist = '0; nframes = 0; hcnt = 0; hs_low = 0; vs_low = 0; lines = 0;
        de_len = 0; de_lines = 0; y = -1; x = 0; p_hs = 1; p_vs = 1; p_de = 0;
        pn_bad = 0; clk_bad = 0; disp_max = 0; line_bad = 0; hs_bad = 0; de_bad = 0;
        frame_bad = 0; vs_bad = 0; ctl_bad = 0;
    endtask

    task automatic next_frames(input int n);
        int n0 = nframes;
        wait (nframes >= n0 + n);
    endtask

    function automatic logic [23:0] px(input int xx, input int yy); return fb[fb_at(~fill, yy, xx)]; endfunction

    // ------------------------------------------------------------------ pattern checks
    function automatic logic [7:0] grey(input int xx);
        logic [4:0] r = 5'(xx / 20);
        return {r, r[4:2]};
    endfunction

    task automatic check_pat0();
        int bad = 0;
        for (int yy = 0; yy < 480; yy++)
            for (int xx = 0; xx < 640; xx++) begin
                logic [23:0] e;
                automatic logic [2:0]  bar = 3'(xx / 80);
                e = (yy >= 360) ? {3{grey(xx)}} : {{8{~bar[1]}}, {8{~bar[2]}}, {8{~bar[0]}}};
                if (px(xx, yy) !== e) begin
                    if (bad < 3) $display("  (%0d,%0d) %h expected %h", xx, yy, px(xx, yy), e);
                    bad++;
                end
            end
        check($sformatf("T3 pattern 0: bars over a grey ramp (%0d pixels wrong)", bad), bad == 0);
    endtask

    task automatic check_pat1();
        int bad = 0;
        logic [23:0] p00 = px(0, 0);
        for (int yy = 0; yy < 480; yy++)
            for (int xx = 0; xx < 640; xx++) begin
                logic [9:0] y10 = 10'(yy);
                if (px(xx, yy) !== {grey(xx), y10[8:1], p00[7:0]}) bad++;
            end
        check($sformatf("T4 pattern 1: R ramp, G = y/2, B constant (%0d wrong)", bad), bad == 0);
    endtask

    function automatic int square_offset();
        for (int o = 0; o < 1024; o += 2) begin
            int bad = 0;
            for (int yy = 0; yy < 480 && bad == 0; yy += 7)
                for (int xx = 0; xx < 640 && bad == 0; xx += 3) begin
                    logic [9:0] cx = 10'(xx - o), cy = 10'(yy - o);
                    bit w = cx[5] ^ cy[5];
                    if (px(xx, yy) !== (w ? 24'hFFFFFF : 24'h000060)) bad++;
                end
            if (bad == 0) begin
                for (int yy = 0; yy < 480; yy++)
                    for (int xx = 0; xx < 640; xx++) begin
                        logic [9:0] cx = 10'(xx - o), cy = 10'(yy - o);
                        bit w = cx[5] ^ cy[5];
                        if (px(xx, yy) !== (w ? 24'hFFFFFF : 24'h000060)) bad++;
                    end
                if (bad == 0) return o;
            end
        end
        return -1;
    endfunction

    task automatic measure_box(output int bx, output int by, output int cnt, output int bad, output logic [23:0] col);
        bx = 9999; by = 9999; cnt = 0; bad = 0; col = 0;
        for (int yy = 0; yy < 480; yy++)
            for (int xx = 0; xx < 640; xx++)
                if (px(xx, yy) !== 24'h0) begin
                    if (cnt == 0) col = px(xx, yy); else if (px(xx, yy) !== col) bad++;
                    cnt++;
                    if (xx < bx) bx = xx;
                    if (yy < by) by = yy;
                end
        for (int yy = by; yy < by + 64 && yy < 480; yy++)
            for (int xx = bx; xx < bx + 64 && xx < 640; xx++)
                if (px(xx, yy) === 24'h0) bad++;
    endtask

    task automatic check_link(input string who);
        check($sformatf("%sT1 p/n pairs complementary (%0d bad samples)", who, pn_bad), pn_bad == 0);
        check($sformatf("%sT1 clock channel 0000011111 (%0d bad words)", who, clk_bad), clk_bad == 0);
        check($sformatf("%sT1 running disparity within +/-20 inside DE runs (max %0d)", who, disp_max), disp_max <= 20);
        check($sformatf("%sT2 800 words per line (%0d bad)", who, line_bad), line_bad == 0);
        check($sformatf("%sT2 HS low 96 words (%0d bad)", who, hs_bad), hs_bad == 0);
        check($sformatf("%sT2 640 DE words per line (%0d bad)", who, de_bad), de_bad == 0);
        check($sformatf("%sT2 525 lines and 480 DE lines per frame (%0d bad)", who, frame_bad), frame_bad == 0);
        check($sformatf("%sT2 VS low 2 lines (%0d bad)", who, vs_bad), vs_bad == 0);
        check($sformatf("%sT2 red and green blank with the 00 token (%0d bad)", who, ctl_bad), ctl_bad == 0);
    endtask

    // ------------------------------------------------------------------ stimulus
    initial begin
        next_frames(2);
        check("T7 LD0 lock, LD4 DE seen, LD7 dark", led[0] === 1'b1 && led[4] === 1'b1 && led[7] === 1'b0);
        check_pat0();

        sw = 8'h01; next_frames(2);
        check_pat1();

        sw = 8'h02; next_frames(2);
        begin
            int o0, o1;
            o0 = square_offset();
            next_frames(1);
            o1 = square_offset();
            check($sformatf("T5 pattern 2: 32 x 32 squares (offsets %0d, %0d)", o0, o1), o0 >= 0 && o1 >= 0);
            check("T5 squares move 2 px per frame", o1 == ((o0 + 2) % 1024));
        end

        sw = 8'h03; next_frames(2);
        begin
            int x0, y0, n0, b0, x1, y1, n1, b1;
            logic [23:0] c0, c1;
            measure_box(x0, y0, n0, b0, c0);
            next_frames(1);
            measure_box(x1, y1, n1, b1, c1);
            check($sformatf("T6 one 64 x 64 box of one colour (%0d pixels, %0d bad, %h)", n0, b0, c0),
                  n0 == 64 * 64 && b0 == 0 && c0 !== 24'h0);
            check($sformatf("T6 box moves 2 px diagonally (%0d,%0d) -> (%0d,%0d)", x0, y0, x1, y1),
                  n1 == 64 * 64 && (x1 - x0 == 2 || x0 - x1 == 2) && (y1 - y0 == 2 || y0 - y1 == 2));
            sw = 8'h07; next_frames(2);
            measure_box(x0, y0, n0, b0, c0);
            next_frames(1);
            measure_box(x1, y1, n1, b1, c1);
            check($sformatf("T6 SW2 freezes the box (%0d,%0d) -> (%0d,%0d)", x0, y0, x1, y1),
                  n1 == 64 * 64 && x0 == x1 && y0 == y1);
        end

        check_link("");

        // The module's rows exchanged, SW7 still down: a negative picture
        sw = 8'h00; mirrored = 1; repeat (20) @(posedge dut.w_clk_pix); restart_rx(); next_frames(3);
        begin
            int bad = 0;
            for (int yy = 0; yy < 480; yy++)
                for (int xx = 0; xx < 640; xx++) begin
                    automatic logic [2:0]  bar = 3'(xx / 80);
                    automatic logic [23:0] e = (yy >= 360) ? {3{grey(xx)}} : {{8{~bar[1]}}, {8{~bar[2]}}, {8{~bar[0]}}};
                    if (px(xx, yy) !== (e ^ 24'hFEFEFE)) bad++;
                end
            check($sformatf("T8 mirrored rows, SW7 down: negative bars (%0d wrong)", bad), bad == 0);
            check("T8 mirrored rows, SW7 down: HS inverted, red and green not the 00 token", hs_bad > 0 && ctl_bad > 0);
        end

        // SW7 up puts it right
        sw = 8'h80; repeat (20) @(posedge dut.w_clk_pix); restart_rx(); next_frames(4);
        check("T9 LD7 follows SW7", led[7] === 1'b1);
        check_pat0();
        check_link("T9 mirrored, SW7 up: ");

        $display("hdmi_pmod_zedboard_tb: %0d checks, %0d errors, %0d frames", checks, errors, nframes);
        if (errors == 0) $display("[hdmi_pmod_zedboard_tb] SIMULATION PASS");
        else begin
            $display("[hdmi_pmod_zedboard_tb] SIMULATION FAIL");
            $fatal(1, "hdmi_pmod_zedboard_tb: %0d checks failed", errors);
        end
        $finish;
    end

    initial begin
        #2_000_000_000;
        $display("[hdmi_pmod_zedboard_tb] SIMULATION FAIL: timeout (%0d frames, rx locked %0d)", nframes, locked_rx);
        $fatal(1, "hdmi_pmod_zedboard_tb: timeout");
    end

endmodule : hdmi_pmod_zedboard_tb

`default_nettype wire
