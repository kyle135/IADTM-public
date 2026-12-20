// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for the 32X's VDP (s32x_vdp with s32x_line): its picture, dot by dot, against a
//  reference renderer, and everything a program can do to it against a model. Both are
//  written from Sega's manual (3.2.3, 3.3, 4.4), not from the RTL. Named checks:
//    picture   frames at random: every mode, changed between lines, PRI, the shift, line
//              addresses that cross the end of a page or of the buffer, or end in H'FF;
//              meanwhile one side uses the VDP and the other is ignored
//    access    every word and register read, by either side
//    memory    both frame buffers and the palette at the end: bytes of 0, the overwrite
//              image, fills, buffer swaps
//    fill      7 + 3 clocks a word, FEN, the address afterwards
//    swap      FS in the picture, in V blank and in blank mode
//    pen       PEN, HBLK and VBLK against the raster; no palette access without PEN
//    times     the write FIFO: 3 clocks a word, then 5; FULL and EMPTY; what waits for it
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_vdp_tb;
    localparam int FRAMES = 10;
    logic clk = 1'b0, rst_n = 1'b0, ce = 1'b0, fm = 1'b0;
    always #9.312 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Raster and SH-2 clock enable, as s32x_raster and s32x_sh2 give them
    //-----------------------------------------------------------------------------------
    logic [11:0] h = 0;
    logic [ 8:0] v = 9'd250;
    logic        hblk = 0, vblk = 1;
    int          div7 = 0;
    always @(posedge clk) begin : RASTER
        int nh, nv;
        nh = (h == 3419) ? 0 : int'(h) + 1;
        nv = (h == 3419) ? ((v == 261) ? 0 : int'(v) + 1) : int'(v);
        h    <= 12'(nh);
        v    <= 9'(nv);
        hblk <= nh >= 2560;
        if (nh == 2560 + 224) vblk <= (nv >= 223) && (nv != 261);
        div7 <= (div7 + 1) % 7;
        ce   <= (div7 == 0) || (div7 == 2) || (div7 == 4);
    end : RASTER

    logic [ 2:0] m_sel = 0, s_sel = 0;
    logic        m_over = 0, m_rd = 0, m_wr = 0, s_over = 0, s_rd = 0, s_wr = 0;
    logic [16:1] m_adr = 0, s_adr = 0;
    logic [ 1:0] m_be = 0, s_be = 0;
    logic [15:0] m_wdat = 0, s_wdat = 0, m_dat, s_dat, dot;
    logic        m_ready, s_ready, full, empty, on, pri;

    s32x_vdp dut (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ), .i_fm ( fm ),
        .i_h ( h ), .i_v ( v ), .i_hblk ( hblk ), .i_vblk ( vblk ),
        .i_m_sel ( m_sel ), .i_m_over ( m_over ), .i_m_rd ( m_rd ), .i_m_wr ( m_wr ), .i_m_adr ( m_adr ),
        .i_m_be ( m_be ), .i_m_dat ( m_wdat ), .o_m_dat ( m_dat ), .o_m_ready ( m_ready ),
        .i_s_sel ( s_sel ), .i_s_over ( s_over ), .i_s_rd ( s_rd ), .i_s_wr ( s_wr ), .i_s_adr ( s_adr ),
        .i_s_be ( s_be ), .i_s_dat ( s_wdat ), .o_s_dat ( s_dat ), .o_s_ready ( s_ready ),
        .o_s_full ( full ), .o_s_empty ( empty ),
        .o_on ( on ), .o_pri ( pri ), .o_dot ( dot ) );

    int failures = 0;
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 30) $display("[s32x_vdp_tb] FAIL %s: %s (line %0d clock %0d, t=%0t)", name, msg, v, h, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The model
    //-----------------------------------------------------------------------------------
    bit [15:0] q_fb [2][65536];
    bit [15:0] q_pal [256];
    bit [15:0] q_fadr, q_fdat;
    bit [ 7:0] q_flen;
    bit [ 1:0] q_mode;
    bit        q_pri, q_240, q_sft, q_fs, q_fs_next;
    int        q_fill;                          // SH-2 clocks of the fill so far, -1 none
    int        q_fill_n;                        // Its words

    // A write that the owner makes, at the clock of its pulse
    task automatic model_write(input logic [2:0] sel, input logic over, input logic [16:1] adr,
                               input logic [1:0] be, input logic [15:0] d);
        for (int b = 0; b < 2; b++) if (be[b]) begin
            if (sel[2]) begin
                bit skip;                       // A byte of 0: by a byte, or on the overwrite image
                skip = (d[8*b +: 8] == 0) && (over || be != 3);
                if (!skip) q_fb[!q_fs][adr][8*b +: 8] = d[8*b +: 8];
            end
            if (sel[1]) q_pal[adr[8:1]][8*b +: 8] = d[8*b +: 8];
            if (sel[0]) case (adr[3:1])
                3: q_fadr[8*b +: 8] = d[8*b +: 8];
                4: q_fdat[8*b +: 8] = d[8*b +: 8];
                0: if (b == 0) begin q_pri = d[7]; q_240 = d[6]; q_mode = d[1:0]; end
                1: if (b == 0) q_sft = d[0];
                2: if (b == 0) q_flen = d[7:0];
                5: if (b == 0) q_fs_next = d[0];
                default: ;
            endcase
        end
        if (sel[0] && adr[3:1] == 4) begin q_fill = 0; q_fill_n = int'(q_flen) + 1; end
    endtask

    // Line n of the buffer on show, in a mode: dot x
    bit [15:0] w_line [320];
    task automatic render(input int n, input bit [1:0] mode, input bit sft);
        int base, at, x, len;
        base = int'(q_fb[q_fs][n]);
        case (mode)
            1: begin                            // Two codes a word; the shift moves the line left
                if (sft && (base % 256) != 255) at = 1; else at = 0;
                for (int i = 0; i < 320; i++) begin
                    bit [15:0] w;
                    w = q_fb[q_fs][(base + (i + at) / 2) % 65536];
                    w_line[i] = q_pal[((i + at) % 2 == 0) ? w / 256 : w % 256];
                end
            end
            2: for (int i = 0; i < 320; i++) w_line[i] = q_fb[q_fs][(base + i) % 65536];
            3: begin                            // {length - 1, code}
                x = 0; at = base;
                while (x < 320) begin
                    len = int'(q_fb[q_fs][at % 65536]) / 256 + 1;
                    for (int i = 0; i < len && x < 320; i++) w_line[x++] = q_pal[q_fb[q_fs][at % 65536] % 256];
                    at++;
                end
            end
            default: ;
        endcase
    endtask

    bit [1:0] l_mode;                           // Taken at the latch, for the next line
    bit       l_pri, l_sft;
    int       l_line = 250, n_dots [4], n_ff = 0, n_wrap = 0;
    bit       drawn = 0;

    function automatic bit want_pen();          // Registered in the VDP: of the clock before
        return vblk || !(l_mode[0] && l_line < 224) || (h >= 2584 && h < 3412);
    endfunction
    bit       p_pen = 1, p_pen_q = 1, p_ref = 0;

    function automatic bit [15:0] want_reg(input logic [3:1] a);
        case (a)
            0: return 16'h8000 | (q_pri ? 16'h80 : 0) | (q_240 ? 16'h40 : 0) | q_mode;
            1: return q_sft;
            2: return q_flen;
            3: return q_fadr;
            4: return q_fdat;
            5: return (vblk ? 16'h8000 : 0) | (hblk ? 16'h4000 : 0) | (p_pen ? 16'h2000 : 0) |
                      ((q_fill >= 0 || p_ref) ? 2 : 0) | q_fs;
            default: return 0;
        endcase
    endfunction

    bit s_go = 0, m_go = 0;                     // The clock in which a side's access ends
    int n_rd = 0, n_wr = 0, n_fills = 0, n_swaps = 0;
    always @(posedge clk) begin : MODEL
        bit new_fs;
        if (rst_n) begin
            // The picture
            if (h == 0) begin
                drawn = (l_line < 224) && (l_mode != 0);
                if (drawn) begin
                    render(l_line, l_mode, l_sft);
                    if (l_mode == 1 && l_sft && q_fb[q_fs][l_line] % 256 == 255) n_ff++;
                    if (int'(q_fb[q_fs][l_line]) + 160 > 65535) n_wrap++;
                end
            end
            if (h < 2560 && h % 8 == 4) begin
                check(on === drawn, "picture", $sformatf("line %0d dot %0d: on = %0d", l_line, h / 8, on));
                if (drawn) begin
                    check(dot === w_line[h / 8] && pri === l_pri, "picture",
                          $sformatf("line %0d dot %0d, mode %0d, shift %0d, address %h: %h (PRI %0d), want %h (%0d)", l_line, h / 8,
                                    l_mode, l_sft, q_fb[q_fs][l_line], dot, pri, w_line[h / 8], l_pri));
                    n_dots[l_mode]++;
                end
            end
            if (h > 2561) check(!on, "picture", "a dot in H blank");
            // Reads and the side that has no rights
            if (s_rd && s_ready && s_go) begin
                n_rd++;
                if (!fm) check(s_dat === 16'hFFFF, "access", "the SH-2s read with FM = 0");
                else if (s_sel[0]) check(s_dat === want_reg(s_adr[3:1]), "access", $sformatf("SH-2: register %0h is %h, want %h", {s_adr[3:1], 1'b0}, s_dat, want_reg(s_adr[3:1])));
                else if (s_sel[1]) check(s_dat === q_pal[s_adr[8:1]], "access", $sformatf("SH-2: palette %0h is %h, want %h", s_adr[8:1], s_dat, q_pal[s_adr[8:1]]));
                else               check(s_dat === q_fb[!q_fs][s_adr], "access", $sformatf("SH-2: word %h is %h, want %h", s_adr, s_dat, q_fb[!q_fs][s_adr]));
                if (fm && s_sel[1]) check(p_pen || p_pen_q, "pen", "a palette read without PEN");
            end
            if (m_rd && m_ready && m_go) begin
                n_rd++;
                if (fm) check(m_dat === 16'hFFFF, "access", "the Mega Drive reads with FM = 1");
                else if (m_sel[0]) check(m_dat === want_reg(m_adr[3:1]), "access", $sformatf("68000: register %0h is %h, want %h", {m_adr[3:1], 1'b0}, m_dat, want_reg(m_adr[3:1])));
                else if (m_sel[1]) check((p_pen || p_pen_q) && m_dat === q_pal[m_adr[8:1]], "access", $sformatf("68000: palette %0h is %h, want %h", m_adr[8:1], m_dat, q_pal[m_adr[8:1]]));
                else               check(m_dat === q_fb[!q_fs][m_adr], "access", $sformatf("68000: word %h is %h, want %h", m_adr, m_dat, q_fb[!q_fs][m_adr]));
            end
            // The line's settings
            if (h == 2560 + 668) begin
                l_mode = q_mode; l_pri = q_pri; l_sft = q_sft;
                l_line = (v == 261) ? 0 : int'(v) + 1;
            end
            new_fs = (vblk || q_mode == 0) ? q_fs_next : q_fs;
            check(dut.r_fill === (q_fill >= 0), "fill", "it starts or ends at the wrong clock");
            // Fill: word i is in the buffer after 7 + 3 (i + 1) clocks
            if (q_fill >= 0 && ce) begin
                q_fill++;
                if (q_fill >= 10 && (q_fill - 7) % 3 == 0) begin
                    q_fb[!q_fs][q_fadr] = q_fdat;
                    q_fadr[7:0] = q_fadr[7:0] + 8'd1;
                end
                if (q_fill == 7 + 3 * q_fill_n) begin q_fill = -1; n_fills++; end
            end
            // Writes
            if (s_wr || m_wr) begin
                n_wr++;
                if (fm && s_wr && s_sel[1] || !fm && m_wr && m_sel[1]) check(p_pen, "pen", "a palette write without PEN");
            end
            if (s_wr && fm)  model_write(s_sel, s_over, s_adr, s_be, s_wdat);
            if (m_wr && !fm) model_write(m_sel, m_over, m_adr, m_be, m_wdat);
            if (new_fs != q_fs) n_swaps++;
            q_fs = new_fs;
        end
        p_pen_q = p_pen;                        // A word read in the last clock of PEN comes a clock later
        p_pen = want_pen();
        p_ref = hblk && (h < 2560 + 93);
    end : MODEL

    //-----------------------------------------------------------------------------------
    // The two sides
    //-----------------------------------------------------------------------------------
    int  s_carry = 0;                           // As r_age there: a word starts where the last ended
    time s_last = 0;
    // As s32x_sh2 does it: no sooner than len SH-2 clocks, then when ready; n = its clocks
    task automatic sh(input logic [2:0] sel, input bit w, input bit over, input int a, input logic [1:0] be,
                      input logic [15:0] d, output logic [15:0] q, output int n);
        int len;
        len = (w && sel[2]) ? 3 : 7;
        #1 s_sel = sel; s_rd = !w; s_over = over; s_adr = 16'(a); s_be = be; s_wdat = d;
        n = ($time == s_last + 1) ? s_carry : 0;
        do begin @(posedge clk); if (ce) n++; #1; end while (n < len || !s_ready);
        s_wr = w; s_go = 1;
        #1 q = s_dat;
        @(posedge clk); s_carry = ce ? 1 : 0;
        #1 s_wr = 0; s_go = 0; s_rd = 0; s_sel = 0; s_last = $time;
    endtask
    // As md: the word or the write no sooner than 8 clocks after the address
    task automatic mdrv(input logic [2:0] sel, input bit w, input bit over, input int a, input logic [1:0] be,
                        input logic [15:0] d, output logic [15:0] q, output int n);
        #1 m_sel = sel; m_rd = !w; m_over = over; m_adr = 16'(a); m_be = be; m_wdat = d;
        n = 0;
        do begin @(posedge clk); n++; #1; end while (n < 8 || !m_ready);
        m_wr = w; m_go = 1;
        #1 q = m_dat;
        @(posedge clk); #1 m_wr = 0; m_go = 0; m_rd = 0; m_sel = 0;
        repeat (4) @(posedge clk);
    endtask
    task automatic either(input logic [2:0] sel, input bit w, input bit over, input int a, input logic [1:0] be,
                          input logic [15:0] d, output logic [15:0] q);
        int n;
        if (fm) sh(sel, w, over, a, be, d, q, n); else mdrv(sel, w, over, a, be, d, q, n);
    endtask
    task automatic reg_wr(input int a, input logic [15:0] d);
        logic [15:0] q;
        either(3'b001, 1, 0, a / 2, 2'b11, d, q);
    endtask
    task automatic reg_rd(input int a, output logic [15:0] q);
        either(3'b001, 0, 0, a / 2, 2'b11, 0, q);
    endtask
    task automatic at(input int line, input int clock);
        while (!(v == line && h == clock)) @(posedge clk);
    endtask

    // Something at random by the owner; modes that show little are rarer
    task automatic anything;
        logic [15:0] q, d;
        logic [ 1:0] be;
        int          what;
        d  = 16'($urandom());
        if ($urandom_range(0, 3) == 0) d[15:8] = 0;
        if ($urandom_range(0, 3) == 0) d[ 7:0] = 0;
        be = ($urandom_range(0, 3) == 0) ? 2'($urandom_range(1, 2)) : 2'b11;
        what = $urandom_range(0, 99);
        if (what < 40)      either(3'b100, 1, $urandom_range(0, 1) == 1, $urandom_range(256, 65535), be, d, q);
        else if (what < 60) either(3'b100, 0, $urandom_range(0, 1) == 1, $urandom_range(0, 65535), 2'b11, 0, q);
        else if (what < 65) either(3'b010, 1, 0, $urandom_range(0, 255), be, d, q);
        else if (what < 70) either(3'b010, 0, 0, $urandom_range(0, 255), 2'b11, 0, q);
        else if (what < 84) either(3'b001, 0, 0, $urandom_range(0, 7), 2'b11, 0, q);
        else if (what < 90) either(3'b001, 1, 0, 0, 2'b11, {8'h00, d[7:6], 4'h0, 2'($urandom_range(1, 3))}, q);
        else if (what < 93) either(3'b001, 1, 0, 1, be, d, q);
        else if (what < 95) either(3'b001, 1, 0, 2, 2'b11, 16'($urandom_range(0, 40)), q);
        else if (what < 97) either(3'b001, 1, 0, 3, be, {d[15:8] | 8'h01, d[7:0]}, q);
        else if (what < 98) either(3'b001, 1, 0, 4, 2'b11, d, q);
        else if (what < 99) either(3'b001, 1, 0, 5, 2'b11, d, q);
        else repeat ($urandom_range(0, 400)) @(posedge clk);
    endtask

    // Contents with short and long runs, and line addresses that cross pages and the end
    task automatic contents;
        for (int k = 0; k < 2; k++) for (int i = 0; i < 65536; i++) begin
            bit [15:0] w;
            w = 16'($urandom());
            case ($urandom_range(0, 3))
                0, 1:    w[15:8] = 8'($urandom_range(0, 7));
                2:       w[15:8] = 8'($urandom_range(0, 63));
                default: ;
            endcase
            if (i < 256) case ($urandom_range(0, 7))
                0:       w = 16'($urandom_range(65536 - 400, 65535));
                1, 2:    w[7:0] = 8'hFF;
                3:       w[7:0] = 8'hFE;
                default: w = 16'($urandom());
            endcase
            q_fb[k][i] = w;
            if (k == 0) begin dut.g_fb[0].u_fb.m_even[i] = w[15:8]; dut.g_fb[0].u_fb.m_odd[i] = w[7:0]; end
            else        begin dut.g_fb[1].u_fb.m_even[i] = w[15:8]; dut.g_fb[1].u_fb.m_odd[i] = w[7:0]; end
        end
        for (int i = 0; i < 256; i++) begin q_pal[i] = 16'($urandom()); dut.m_pal[i] = q_pal[i]; end
    endtask

    initial begin : MAIN
        logic [15:0] q, d;
        int n;
        bit stop;
        q_fill = -1;
        contents();
        repeat (5) @(posedge clk);
        #1 rst_n = 1;
        repeat (5) @(posedge clk);

        // swap: in blank mode at once; in the picture at V blank
        fm = 1;
        at(20, 100);
        reg_wr('h0A, 1);
        reg_rd('h0A, q); check(q[0], "swap", "FS does not change in blank mode");
        reg_wr('h00, 1);
        reg_wr('h0A, 0);
        reg_rd('h0A, q); check(q[0], "swap", "FS changes in the picture");
        at(223, 2560 + 200);
        reg_rd('h0A, q);
        at(223, 2560 + 300);
        reg_rd('h0A, q); check(!q[0] && q[15], "swap", "FS does not change in V blank");
        reg_wr('h0A, 1);
        reg_rd('h0A, q); check(q[0], "swap", "FS does not change at once in V blank");

        // fill: the manual's example, and its time
        at(230, 0);
        reg_wr('h04, 2); reg_wr('h06, 16'h20FE);
        sh(3'b001, 1, 0, 4, 2'b11, 16'h1234, q, n);
        repeat (60) @(posedge clk);
        reg_rd('h06, q); check(q == 16'h2001, "fill", $sformatf("the address is %h afterwards", q));
        sh(3'b100, 0, 0, 'h2000, 2'b11, 0, q, n); check(q == 16'h1234, "fill", "the third word is not at the page's start");
        reg_wr('h04, 255); reg_wr('h08, 16'h5678);
        reg_rd('h0A, q); check(q[1], "fill", "FEN is low in a fill");
        sh(3'b100, 0, 0, 'h2077, 2'b11, 0, q, n);
        check(n > 700 && q == 16'h5678, "fill", $sformatf("a read in a fill took %0d clocks and gave %h", n, q));

        // times: twelve writes without a pause, then what waits for the FIFO
        repeat (200) @(posedge clk);
        check(empty && !full, "times", "the FIFO is not empty");
        for (int i = 0; i < 12; i++) begin
            sh(3'b100, 1, 0, 'h3000 + i, 2'b11, 16'(i + 1), q, n);
            // Two words more than leave: FULL comes after the eighth or so, then 5 each
            if (i < 7) check(n == 3, "times", $sformatf("write %0d took %0d clocks", i, n));
            if (i > 8) check(n == 5, "times", $sformatf("write %0d took %0d clocks", i, n));
            if (i == 11) check(!empty, "times", "the FIFO is empty after twelve writes");
        end
        sh(3'b100, 0, 0, 'h300B, 2'b11, 0, q, n);
        check(q == 12 && n >= 15 && n <= 24, "times", $sformatf("a read after them took %0d clocks and gave %h", n, q));
        sh(3'b100, 0, 0, 'h3000, 2'b11, 0, q, n); check(n == 7, "times", $sformatf("a read took %0d clocks", n));
        sh(3'b010, 0, 0, 5, 2'b11, 0, q, n);      check(n == 7, "times", $sformatf("a palette read took %0d clocks", n));
        fm = 0;
        repeat (10) @(posedge clk);
        mdrv(3'b100, 0, 0, 'h3001, 2'b11, 0, q, n); check(n > 15 && n <= 22, "times", $sformatf("the 68000's read: %0d clocks", n));
        mdrv(3'b001, 0, 0, 0, 2'b11, 0, q, n);      check(n > 15 && n <= 22, "times", $sformatf("the 68000's register read: %0d clocks", n));
        mdrv(3'b010, 0, 0, 7, 2'b11, 0, q, n);      check(n > 15 && n <= 22, "times", $sformatf("the 68000's palette read: %0d clocks", n));
        mdrv(3'b100, 1, 0, 'h3001, 2'b11, 1, q, n); check(n == 8, "times", $sformatf("the 68000's write: %0d clocks", n));

        // pen: an access in the picture waits for H blank; in direct colour it does not
        reg_wr('h00, 1);
        at(10, 500);
        mdrv(3'b010, 1, 0, 9, 2'b11, 16'hABCD, q, n);
        check(n > 2000 && n < 2200, "pen", $sformatf("a palette write in the picture waited %0d clocks", n));
        reg_wr('h00, 2);
        at(12, 500);
        mdrv(3'b010, 0, 0, 9, 2'b11, 0, q, n);
        check(n < 25 && q == 16'hABCD, "pen", $sformatf("in direct colour it took %0d clocks, %h", n, q));
        $display("[s32x_vdp_tb] checks swap, fill, times, pen: done");

        // picture, at random. The side without rights tries too; FM changes between accesses.
        for (int f = 0; f < FRAMES; f++) begin
            at(250, 0);
            stop = 0;
            fork
                begin
                    while (v != 249 || h < 3000) begin
                        anything();
                        if ($urandom_range(0, 400) == 0) begin
                            while (s_sel != 0 || m_sel != 0) @(posedge clk);
                            #2 fm = !fm;
                        end
                    end
                    stop = 1;
                end
                while (!stop) begin
                    automatic logic [15:0] oq;
                    automatic int on_n;
                    automatic logic [2:0] sel;
                    automatic bit was;
                    repeat ($urandom_range(50, 900)) @(posedge clk);
                    sel = 3'(1 << $urandom_range(0, 2)); was = fm;
                    // Not while FM changes under it: only the outsider's accesses are short
                    if (was) mdrv(sel, $urandom_range(0, 1) == 1, 0, $urandom_range(0, 65535), 2'b11, 16'($urandom()), oq, on_n);
                    else     sh  (sel, $urandom_range(0, 1) == 1, 0, $urandom_range(0, 65535), 2'b11, 16'($urandom()), oq, on_n);
                end
            join
        end
        check(n_dots[1] > 40000 && n_dots[2] > 40000 && n_dots[3] > 40000, "picture", "a mode was hardly shown");
        check(n_ff > 5 && n_wrap > 20 && n_swaps > 5 && n_fills > 50, "picture", "too few special cases");
        $display("[s32x_vdp_tb] check picture: %0d, %0d and %0d dots in modes 1 to 3; %0d shifted lines at H'FF, %0d past the end; %0d swaps, %0d fills",
                 n_dots[1], n_dots[2], n_dots[3], n_ff, n_wrap, n_swaps, n_fills);
        $display("[s32x_vdp_tb] check access: %0d reads, %0d writes", n_rd, n_wr);

        // memory
        while (q_fill >= 0) @(posedge clk);
        repeat (20) @(posedge clk);
        for (int i = 0; i < 65536; i++) begin
            d = {dut.g_fb[0].u_fb.m_even[i], dut.g_fb[0].u_fb.m_odd[i]};
            check(d === q_fb[0][i], "memory", $sformatf("buffer 0 word %h is %h, want %h", i, d, q_fb[0][i]));
            d = {dut.g_fb[1].u_fb.m_even[i], dut.g_fb[1].u_fb.m_odd[i]};
            check(d === q_fb[1][i], "memory", $sformatf("buffer 1 word %h is %h, want %h", i, d, q_fb[1][i]));
        end
        for (int i = 0; i < 256; i++) check(dut.m_pal[i] === q_pal[i], "memory", $sformatf("palette %0d", i));
        if (failures != 0) $fatal(1, "[s32x_vdp_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_vdp_tb] PASS: picture, access, memory, fill, swap, pen, times");
        $finish;
    end : MAIN
endmodule : s32x_vdp_tb
`default_nettype wire
