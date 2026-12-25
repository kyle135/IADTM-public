//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        hdmi_tb.sv
// Module:      hdmi_tb
// Description: Self-checking bench for the TMDS channel encoder and the hdmi transmitter.
//                A. tmds_encoder against published tokens and a reference model of the
//                   DVI 1.0 algorithm (control tokens, 131072 byte pairs, random stream).
//                B. Per-token properties: decode round trip, no collision with control
//                   tokens, at most four transitions in the data byte.
//                C. DC balance: bounded running disparity on adversarial and random data,
//                   and the encoder's counter agrees with the transmitted stream.
//                D. hdmi: every clock the three encoded channels are compared with the
//                   reference model (blue = {VSYNC, HSYNC} control tokens, green/red =
//                   CTL 0), the pixel data round-trips, video/sync timing totals match
//                   the programmed frame and the pseudo-serial outputs follow bit 0. The
//                   tokens come two clocks after their pixels.
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
module hdmi_tb;

    //-------------------------------------------------------------------------------
    // Scoreboard
    //-------------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic check(input string name, input logic ok);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            if (fail_cnt <= 20) $display("FAIL: %s  (t=%0t)", name, $time);
        end
    endtask

    //-------------------------------------------------------------------------------
    // Reference model of the DVI 1.0 section 3.2.2 encoder (integer arithmetic)
    //-------------------------------------------------------------------------------
    task automatic model_enc(input  logic [7:0] d, input logic c0, input logic c1,
                             input  logic de, inout integer cnt, output logic [9:0] tok);
        integer n1d, n1q, n0q, k;
        logic [8:0] qm;
        begin
            if (!de) begin
                cnt = 0;
                case ({c1, c0})
                    2'b00: tok = 10'b1101010100;
                    2'b01: tok = 10'b0010101011;
                    2'b10: tok = 10'b0101010100;
                    default: tok = 10'b1010101011;
                endcase
            end
            else begin
                n1d = 0;
                for (k = 0; k < 8; k = k + 1) if (d[k]) n1d = n1d + 1;
                qm[0] = d[0];
                if (n1d > 4 || (n1d == 4 && d[0] == 1'b0)) begin
                    for (k = 1; k < 8; k = k + 1) qm[k] = ~(qm[k-1] ^ d[k]);
                    qm[8] = 1'b0;
                end
                else begin
                    for (k = 1; k < 8; k = k + 1) qm[k] = qm[k-1] ^ d[k];
                    qm[8] = 1'b1;
                end
                n1q = 0;
                for (k = 0; k < 8; k = k + 1) if (qm[k]) n1q = n1q + 1;
                n0q = 8 - n1q;
                if (cnt == 0 || n1q == n0q) begin
                    tok[9]   = ~qm[8];
                    tok[8]   = qm[8];
                    tok[7:0] = qm[8] ? qm[7:0] : ~qm[7:0];
                    if (!qm[8]) cnt = cnt + (n0q - n1q);
                    else        cnt = cnt + (n1q - n0q);
                end
                else if ((cnt > 0 && n1q > n0q) || (cnt < 0 && n0q > n1q)) begin
                    tok[9]   = 1'b1;
                    tok[8]   = qm[8];
                    tok[7:0] = ~qm[7:0];
                    cnt = cnt + (qm[8] ? 2 : 0) + (n0q - n1q);
                end
                else begin
                    tok[9]   = 1'b0;
                    tok[8]   = qm[8];
                    tok[7:0] = qm[7:0];
                    cnt = cnt - (qm[8] ? 0 : 2) + (n1q - n0q);
                end
            end
        end
    endtask

    // Receiver-side decode of a data token
    function automatic logic [7:0] tmds_decode(input logic [9:0] t);
        logic [7:0] x;
        x = t[9] ? ~t[7:0] : t[7:0];
        tmds_decode[0] = x[0];
        for (int i = 1; i < 8; i++)
            tmds_decode[i] = t[8] ? (x[i] ^ x[i-1]) : ~(x[i] ^ x[i-1]);
    endfunction

    function automatic logic is_ctl(input logic [9:0] t);
        is_ctl = (t == 10'b1101010100) || (t == 10'b0010101011) ||
                 (t == 10'b0101010100) || (t == 10'b1010101011);
    endfunction

    function automatic integer disp10(input logic [9:0] t);
        integer n;
        n = 0;
        for (int i = 0; i < 10; i++) if (t[i]) n = n + 1;
        disp10 = 2 * n - 10;
    endfunction

    function automatic integer trans8(input logic [7:0] v);
        integer n;
        n = 0;
        for (int i = 1; i < 8; i++) if (v[i] != v[i-1]) n = n + 1;
        trans8 = n;
    endfunction

    //-------------------------------------------------------------------------------
    // Clock
    //-------------------------------------------------------------------------------
    logic clk_pixel = 1'b0;
    logic clk_5x    = 1'b0;
    always #20 clk_pixel = ~clk_pixel;
    always #4  clk_5x    = ~clk_5x;

    //-------------------------------------------------------------------------------
    // Standalone encoder (parts A-C)
    //-------------------------------------------------------------------------------
    logic       e_rst_n = 1'b0;
    logic [7:0] e_d     = 8'h00;
    logic       e_c0    = 1'b0;
    logic       e_c1    = 1'b0;
    logic       e_de    = 1'b0;
    wire  [9:0] e_tok;

    tmds_encoder u_enc
    (   .clk   ( clk_pixel ),
        .rst_n ( e_rst_n   ),
        .data  ( e_d       ),
        .c0    ( e_c0      ),
        .c1    ( e_c1      ),
        .de    ( e_de      ),
        .tmds  ( e_tok     ));

    integer     m_cnt;          // reference model running disparity
    logic [9:0] m_tok;
    integer     s_cum;          // transmitted-stream disparity of the current data run
    integer     s_max;          // largest |s_cum| seen since the last clear
    integer     s_abs;
    integer     step_cnt;
    integer     bad_rt, bad_ctl, bad_tr, bad_cnt, bad_model;

    // One input step: drive after the previous edge, advance one clock, then compare
    task automatic enc_step(input logic [7:0] d, input logic c0, input logic c1, input logic de);
        e_d = d; e_c0 = c0; e_c1 = c1; e_de = de;
        model_enc(d, c0, c1, de, m_cnt, m_tok);
        @(posedge clk_pixel);
        #1;
        step_cnt++;
        if (e_tok !== m_tok) begin
            bad_model++;
            if (bad_model <= 10) $display("FAIL: d=%h de=%b c=%b%b token %b expected %b", d, de, c1, c0, e_tok, m_tok);
        end
        if (de) begin
            if (tmds_decode(e_tok) !== d)       bad_rt++;
            if (is_ctl(e_tok))                  bad_ctl++;
            if (trans8(e_tok[7:0]) > 4)         bad_tr++;
            s_cum = s_cum + disp10(e_tok);
            if (u_enc.r_cnt !== s_cum[4:0])     bad_cnt++;
            s_abs = (s_cum < 0) ? -s_cum : s_cum;
            if (s_abs > s_max) s_max = s_abs;
        end
        else begin
            s_cum = 0;
        end
    endtask

    // Check that a literal token was produced
    task automatic expect_tok(input string name, input logic [7:0] d, input logic c0, input logic c1,
                              input logic de, input logic [9:0] exp);
        enc_step(d, c0, c1, de);
        check(name, e_tok === exp);
    endtask

    task automatic clear_stats();
        bad_rt = 0; bad_ctl = 0; bad_tr = 0; bad_cnt = 0; bad_model = 0; s_max = 0;
    endtask

    task automatic report_stats(input string what);
        check({what, ": matches reference model"},         bad_model == 0);
        check({what, ": decode round trip"},               bad_rt    == 0);
        check({what, ": never aliases a control token"},   bad_ctl   == 0);
        check({what, ": <= 4 transitions in the data byte"}, bad_tr  == 0);
        check({what, ": r_cnt equals stream disparity"},   bad_cnt   == 0);
    endtask

    //-------------------------------------------------------------------------------
    // hdmi DUT (part D) - small timing so a frame is 416 clocks
    //-------------------------------------------------------------------------------
    localparam int H_ACTIVE = 16;
    localparam int H_FP     = 4;
    localparam int H_SYNC   = 6;
    localparam int H_BP     = 6;
    localparam int V_ACTIVE = 6;
    localparam int V_FP     = 2;
    localparam int V_SYNC   = 2;
    localparam int V_BP     = 3;
    localparam int H_TOTAL  = H_ACTIVE + H_FP + H_SYNC + H_BP;
    localparam int V_TOTAL  = V_ACTIVE + V_FP + V_SYNC + V_BP;
    localparam int FRAME    = H_TOTAL * V_TOTAL;
    localparam int NFRAMES  = 4;

    logic       rst_n   = 1'b0;
    logic [7:0] red_i   = 8'h00;
    logic [7:0] green_i = 8'h00;
    logic [7:0] blue_i  = 8'h00;
    wire        tmds_clk_p, tmds_clk_n;
    wire  [2:0] tmds_data_p, tmds_data_n;

    hdmi #(
        .H_ACTIVE(H_ACTIVE), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_BP(H_BP),
        .V_ACTIVE(V_ACTIVE), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_BP(V_BP)
    ) u_hdmi (
        .clk_pixel   ( clk_pixel   ),
        .clk_5x      ( clk_5x      ),
        .rst_n       ( rst_n       ),
        .red_i       ( red_i       ),
        .green_i     ( green_i     ),
        .blue_i      ( blue_i      ),
        .tmds_clk_p  ( tmds_clk_p  ),
        .tmds_clk_n  ( tmds_clk_n  ),
        .tmds_data_p ( tmds_data_p ),
        .tmds_data_n ( tmds_data_n ));

    // Monitor state
    logic       chk_en = 1'b0;
    integer     mc_r, mc_g, mc_b;           // per-channel reference disparity
    logic [9:0] exp_r, exp_g, exp_b;        // expected tokens for the next edge
    logic [7:0] exp_dr, exp_dg, exp_db;     // pixel bytes behind those tokens
    logic       exp_de;
    logic [7:0] in_r, in_g, in_b;           // inputs and timing one clock ago (two-stage encoders)
    logic       in_hs, in_vs, in_de;
    integer     hd_bad_tok, hd_bad_rt, hd_bad_ser, hd_bad_bal, hd_bad_x, hd_chk;
    integer     cum_r, cum_g, cum_b;
    integer     warm, win, win_act, win_hsl, win_vsl, win_hs_edges;
    logic       prev_hs;

    always @(posedge clk_pixel) begin : MONITOR
        if (!rst_n) begin
            mc_r = 0; mc_g = 0; mc_b = 0;
            cum_r = 0; cum_g = 0; cum_b = 0;
            chk_en = 1'b0;
            warm = 0; win = 0;
            in_r = 8'h00; in_g = 8'h00; in_b = 8'h00;
            in_hs = 1'b0; in_vs = 1'b0; in_de = 1'b0;
        end
        else begin
            if (chk_en) begin
                hd_chk++;
                if (^{u_hdmi.tmds_red, u_hdmi.tmds_green, u_hdmi.tmds_blue} === 1'bx) hd_bad_x++;
                if (u_hdmi.tmds_red   !== exp_r) hd_bad_tok++;
                if (u_hdmi.tmds_green !== exp_g) hd_bad_tok++;
                if (u_hdmi.tmds_blue  !== exp_b) hd_bad_tok++;
                if (exp_de) begin
                    if (tmds_decode(u_hdmi.tmds_red)   !== exp_dr) hd_bad_rt++;
                    if (tmds_decode(u_hdmi.tmds_green) !== exp_dg) hd_bad_rt++;
                    if (tmds_decode(u_hdmi.tmds_blue)  !== exp_db) hd_bad_rt++;
                    cum_r = cum_r + disp10(u_hdmi.tmds_red);
                    cum_g = cum_g + disp10(u_hdmi.tmds_green);
                    cum_b = cum_b + disp10(u_hdmi.tmds_blue);
                    if (cum_r > 10 || cum_r < -10 || cum_g > 10 || cum_g < -10 ||
                        cum_b > 10 || cum_b < -10) hd_bad_bal++;
                end
                else begin
                    cum_r = 0; cum_g = 0; cum_b = 0;
                end
                if (tmds_data_p !== {u_hdmi.tmds_red[0], u_hdmi.tmds_green[0], u_hdmi.tmds_blue[0]} ||
                    tmds_data_n !== ~tmds_data_p)
                    hd_bad_ser++;
                // Timing totals over a whole number of frames (skip the 2-clock startup hold)
                if (warm >= 2 && win < NFRAMES * FRAME) begin
                    win++;
                    if (u_hdmi.active_video) win_act++;
                    if (!u_hdmi.h_sync)      win_hsl++;
                    if (!u_hdmi.v_sync)      win_vsl++;
                    if (prev_hs && !u_hdmi.h_sync) win_hs_edges++;
                end
                prev_hs = u_hdmi.h_sync;
                warm++;
            end
            // The tokens after this edge are of the inputs sampled one edge ago: two clocks of latency
            model_enc(in_r, 1'b0,  1'b0,  in_de, mc_r, exp_r);
            model_enc(in_g, 1'b0,  1'b0,  in_de, mc_g, exp_g);
            model_enc(in_b, in_hs, in_vs, in_de, mc_b, exp_b);
            exp_dr = in_r; exp_dg = in_g; exp_db = in_b;
            exp_de = in_de;
            in_r  = red_i; in_g = green_i; in_b = blue_i;
            in_hs = u_hdmi.h_sync; in_vs = u_hdmi.v_sync; in_de = u_hdmi.active_video;
            chk_en = 1'b1;
        end
    end : MONITOR

    // The TMDS clock pair is the pixel clock; sample just after each edge so the assigns settled
    integer hd_bad_clk = 0;
    always @(clk_pixel) begin : CLOCK_PAIR
        #1;
        if (tmds_clk_p !== clk_pixel || tmds_clk_n !== ~clk_pixel) hd_bad_clk++;
    end : CLOCK_PAIR

    //-------------------------------------------------------------------------------
    // Main
    //-------------------------------------------------------------------------------
    initial begin : MAIN
        m_cnt = 0; s_cum = 0; step_cnt = 0;
        hd_bad_tok = 0; hd_bad_rt = 0; hd_bad_ser = 0; hd_bad_bal = 0; hd_bad_x = 0; hd_chk = 0;
        win_act = 0; win_hsl = 0; win_vsl = 0; win_hs_edges = 0; prev_hs = 1'b1;
        clear_stats();
        $timeformat(-9, 0, " ns", 8);
        $display("---- hdmi / tmds_encoder bench ----");

        // Reset the standalone encoder
        e_rst_n = 1'b0;
        repeat (2) @(posedge clk_pixel);
        #1;
        check("reset: control token CTL 00", e_tok === 10'b1101010100);
        check("reset: running disparity clear", u_enc.r_cnt === 5'sd0);
        e_rst_n = 1'b1;
        m_cnt = 0;

        //===========================================================================
        // A. Published tokens
        //===========================================================================
        expect_tok("control 00",           8'h00, 1'b0, 1'b0, 1'b0, 10'b1101010100);
        expect_tok("control 01 (c0)",      8'h00, 1'b1, 1'b0, 1'b0, 10'b0010101011);
        expect_tok("control 10 (c1)",      8'h00, 1'b0, 1'b1, 1'b0, 10'b0101010100);
        expect_tok("control 11",           8'h00, 1'b1, 1'b1, 1'b0, 10'b1010101011);
        expect_tok("0x00 first",           8'h00, 1'b0, 1'b0, 1'b1, 10'h100);
        expect_tok("0x00 second",          8'h00, 1'b0, 1'b0, 1'b1, 10'h3FF);
        expect_tok("0x00 third",           8'h00, 1'b0, 1'b0, 1'b1, 10'h100);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);                                  // control period clears RD
        expect_tok("0xFF first",           8'hFF, 1'b0, 1'b0, 1'b1, 10'h200);
        expect_tok("0xFF second",          8'hFF, 1'b0, 1'b0, 1'b1, 10'h0FF);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        expect_tok("0x55 (balanced)",      8'h55, 1'b0, 1'b0, 1'b1, 10'b0100110011);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        expect_tok("0xAA (balanced)",      8'hAA, 1'b0, 1'b0, 1'b1, 10'b1000110011);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        expect_tok("control after data clears disparity", 8'hFF, 1'b0, 1'b0, 1'b0, 10'b1101010100);
        check("control period: r_cnt cleared", u_enc.r_cnt === 5'sd0);
        report_stats("tokens");

        //===========================================================================
        // C. DC balance on adversarial runs
        //===========================================================================
        clear_stats();
        repeat (200) enc_step(8'h00, 1'b0, 1'b0, 1'b1);
        check("0x00 run: disparity bounded (<= 10)", s_max <= 10);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        s_max = 0;
        repeat (200) enc_step(8'hFF, 1'b0, 1'b0, 1'b1);
        check("0xFF run: disparity bounded (<= 10)", s_max <= 10);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        s_max = 0;
        repeat (100) begin
            enc_step(8'h80, 1'b0, 1'b0, 1'b1);
            enc_step(8'h7F, 1'b0, 1'b0, 1'b1);
        end
        check("0x80/0x7F run: disparity bounded (<= 10)", s_max <= 10);
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        s_max = 0;
        for (int v = 0; v < 256; v++) begin
            repeat (4) enc_step(v[7:0], 1'b0, 1'b0, 1'b1);
        end
        check("ramp x4: disparity bounded (<= 10)", s_max <= 10);
        report_stats("adversarial runs");

        //===========================================================================
        // A/B. All byte pairs (65536 x 2 steps) with the history carried through r_cnt
        //===========================================================================
        clear_stats();
        enc_step(8'h00, 1'b0, 1'b0, 1'b0);
        for (int a = 0; a < 256; a++) begin
            for (int b = 0; b < 256; b++) begin
                enc_step(a[7:0], 1'b0, 1'b0, 1'b1);
                enc_step(b[7:0], 1'b0, 1'b0, 1'b1);
            end
        end
        check("all pairs: disparity bounded (<= 10)", s_max <= 10);
        report_stats("all byte pairs");

        //===========================================================================
        // Random stream with random blanking gaps and control bits
        //===========================================================================
        clear_stats();
        for (int i = 0; i < 60000; i++) begin
            enc_step($urandom_range(0, 255), $urandom_range(0, 1), $urandom_range(0, 1),
                     ($urandom_range(0, 15) != 0));
        end
        check("random: disparity bounded (<= 10)", s_max <= 10);
        report_stats("random stream");
        $display("INFO: %0d encoder steps, max |disparity| %0d", step_cnt, s_max);

        //===========================================================================
        // D. hdmi transmitter
        //===========================================================================
        rst_n = 1'b0;
        repeat (4) @(posedge clk_pixel);
        #1;
        rst_n = 1'b1;
        for (int c = 0; c < (NFRAMES + 1) * FRAME + 8; c++) begin
            case ((c / FRAME) % 4)
                0: begin red_i = $urandom(); green_i = $urandom(); blue_i = $urandom(); end
                1: begin red_i = 8'h00; green_i = 8'hFF; blue_i = 8'h55; end
                2: begin red_i = 8'hFF; green_i = 8'h00; blue_i = 8'hAA; end
                default: begin red_i = c[7:0]; green_i = ~c[7:0]; blue_i = c[8:1]; end
            endcase
            @(posedge clk_pixel);
            #1;
        end
        check("hdmi: no X on the encoded channels",        hd_bad_x   == 0);
        check("hdmi: encoded channels match the reference", hd_bad_tok == 0);
        check("hdmi: pixel data round-trips",              hd_bad_rt  == 0);
        check("hdmi: DC balance bounded on all channels",  hd_bad_bal == 0);
        check("hdmi: serial outputs follow bit 0",         hd_bad_ser == 0);
        check("hdmi: TMDS clock pair follows pixel clock", hd_bad_clk == 0);
        check("hdmi: compared enough clocks",              hd_chk > NFRAMES * FRAME);
        check("hdmi: active video clocks per frame",       win_act == NFRAMES * H_ACTIVE * V_ACTIVE);
        check("hdmi: HSYNC low clocks per frame",          win_hsl == NFRAMES * V_TOTAL * H_SYNC);
        check("hdmi: VSYNC low clocks per frame",          win_vsl == NFRAMES * V_SYNC * H_TOTAL);
        check("hdmi: one HSYNC pulse per line",            win_hs_edges == NFRAMES * V_TOTAL);
        $display("INFO: %0d hdmi clocks compared, %0d active, %0d hsync-low, %0d vsync-low",
                 hd_chk, win_act, win_hsl, win_vsl);

        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: hdmi_tb");
        else               $display("FAIL: hdmi_tb (%0d checks)", fail_cnt);
        $finish;
    end : MAIN

    initial begin : WATCHDOG
        #400_000_000;
        $display("FAIL: hdmi_tb timeout");
        $finish;
    end : WATCHDOG

endmodule : hdmi_tb
