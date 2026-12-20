// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for the 32X's PWM (s32x_pwm) and the sound mix (s32x_snd), against a model with
//  queues and divisions written from the manual (3.2, 3.4). Named checks:
//    flags     FULL and EMPTY of the three registers, in every clock
//    height    each side's level: width / cycle of the width that this cycle plays; routes
//              by LMD and RMD, off, nothing written yet, the FIFO empty or full
//    request   the interrupt and DREQ1 every TM cycles, and DREQ1 only with RTP
//    mix       each sample: the average over 1,008 clocks, times 1.375, plus md's, clamped;
//              also after a pause of md's samples, as while the reset button is held
//    tone      a 440 Hz sine played at 22 kHz comes out as that sine
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_pwm_tb;
    logic clk = 1'b0, rst_n = 1'b0, ce = 1'b0;
    always #9.312 clk = ~clk;
    int   div7 = 0;
    always @(posedge clk) begin
        div7 <= (div7 + 1) % 7;
        ce   <= (div7 == 0) || (div7 == 2) || (div7 == 4);
    end

    logic        m_wr = 0, s_wr = 0, irq, dreq1, tick = 0, o_tick;
    logic [ 3:1] m_adr = 0, s_adr = 0;
    logic [ 1:0] m_be = 0, s_be = 0;
    logic [15:0] m_dat = 0, s_dat = 0, m_rd, s_rd;
    logic signed [15:0] l, r, md_l = 0, md_r = 0, snd_l, snd_r;
    s32x_pwm dut (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
        .i_m_wr ( m_wr ), .i_m_adr ( m_adr ), .i_m_be ( m_be ), .i_m_dat ( m_dat ),
        .i_s_wr ( s_wr ), .i_s_adr ( s_adr ), .i_s_be ( s_be ), .i_s_dat ( s_dat ),
        .o_m_dat ( m_rd ), .o_s_dat ( s_rd ), .o_irq ( irq ), .o_dreq1 ( dreq1 ), .o_l ( l ), .o_r ( r ) );
    s32x_snd u_snd (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_tick ( tick ), .i_md_l ( md_l ), .i_md_r ( md_r ),
        .i_pwm_l ( l ), .i_pwm_r ( r ), .o_tick ( o_tick ), .o_l ( snd_l ), .o_r ( snd_r ) );

    int failures = 0;
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 30) $display("[s32x_pwm_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The model
    //-----------------------------------------------------------------------------------
    int  q_f [2][$], q_w [2], q_clk = 0, q_tm = 0, q_set = 0;
    bit  q_got [2], q_gotp [2], q_short = 0;
    int  q_ctl = 0, q_cyc = 0, q_hi [3];
    int  q_h [2], q_old [2];                    // Heights, 0 to 32,768, and the ones before
    bit  p_end = 0, p_irq = 0, p_d1 = 0, q_hold = 0;
    int  q_hold_a, q_hold_v;
    bit  q_goto [2];
    int  n_lvl = 0, n_full = 0, n_empty = 0, n_both = 0, n_irq = 0, n_d1 = 0, n_long = 0, n_drop = 0;

    function automatic int side(input int s, input int h [2], input bit got [2]); // 0 left, 1 right
        int lmd, rmd;
        lmd = q_ctl % 4; rmd = (q_ctl / 4) % 4;
        if (rmd == 1 + (1 - s) && got[1]) return h[1] - 16384;
        if (lmd == 1 + s && got[0]) return h[0] - 16384;
        return 0;
    endfunction
    function automatic bit two();               // "Not allowed": both FIFOs to one side
        return (q_ctl % 16) == 9 || (q_ctl % 16) == 6;
    endfunction
    task automatic push(input int a, input int v);  // a: 2 left, 3 right, 4 both
        for (int k = 0; k < 2; k++) if (a == 4 || a == 2 + k) begin
            if (q_f[k].size() == 3) begin void'(q_f[k].pop_front()); n_drop++; end
            q_f[k].push_back(v);
        end
    endtask
    // A register write; gives the address for push, or 0
    task automatic regs(input bit sh2, input int a, input logic [1:0] be, input logic [15:0] d, output int pa, output int pv);
        pa = 0; pv = 0;
        if (a == 0) begin
            if (sh2 && be[1]) q_ctl = (q_ctl & 'h08F) | (int'(d[11:8]) << 8);
            if (be[0]) q_ctl = (q_ctl & 'hF00) | (sh2 ? int'(d[7]) << 7 : (q_ctl & 'h80)) | int'(d[3:0]);
        end
        if (a == 1) begin
            if (be[1]) q_cyc = (q_cyc & 'h0FF) | (int'(d[11:8]) << 8);
            if (be[0]) q_cyc = (q_cyc & 'hF00) | int'(d[7:0]);
        end
        if (a >= 2 && a <= 4) begin
            if (be == 2'b10) q_hi[a - 2] = int'(d[11:8]);
            else begin
                pa = a;
                pv = (be[1] ? int'(d[11:8]) : q_hi[a - 2]) * 256 + int'(d[7:0]);
                if (!be[1]) q_hi[a - 2] = 0;
            end
        end
    endtask

    function automatic bit [15:0] want_rd(input int a);
        bit [1:0] f, e;
        f = {q_f[1].size() == 3, q_f[0].size() == 3};
        e = {q_f[1].size() == 0, q_f[0].size() == 0};
        case (a)
            0: return 16'(q_ctl);
            1: return 16'(q_cyc);
            2: return {f[0], e[0], 14'd0};
            3: return {f[1], e[1], 14'd0};
            4: return {f == 2'b11, e == 2'b11, 14'd0};
            default: return 0;
        endcase
    endfunction

    always @(posedge clk) begin : MODEL
        int len, pa, pv, mpa, mpv, w;
        bit e_end;
        if (!rst_n) begin q_got = '{0, 0}; q_gotp = '{0, 0}; q_goto = '{0, 0}; end
        else begin
            // What the DUT shows before this edge
            check(m_rd === want_rd(int'(m_adr)) && s_rd === want_rd(int'(s_adr)), "flags",
                  $sformatf("register %0h: %h, want %h", 'h30 + 2 * m_adr, m_rd, want_rd(int'(m_adr))));
            if (q_f[0].size() == 3) n_full++;
            if (q_f[1].size() == 0) n_empty++;
            check(irq === p_irq && dreq1 === p_d1, "request", $sformatf("interrupt %0d DREQ1 %0d, want %0d %0d", irq, dreq1, p_irq, p_d1));
            if (!two()) begin
                if (q_set > 36) begin
                    n_lvl++;
                    check(int'(l) == side(0, q_h, q_gotp) && int'(r) == side(1, q_h, q_gotp), "height",
                          $sformatf("%0d %0d, want %0d %0d (control %h, widths %0d %0d)", l, r, side(0, q_h, q_gotp), side(1, q_h, q_gotp), 12'(q_ctl), q_w[0], q_w[1]));
                end
                else if (q_set > 0)
                    check((int'(l) == side(0, q_h, q_gotp)   && int'(r) == side(1, q_h, q_gotp)) ||
                          (int'(l) == side(0, q_old, q_goto) && int'(r) == side(1, q_old, q_goto)), "height", "neither this cycle's nor the last one's");
            end
            // The cycle
            len = (q_cyc + 4095) % 4096;
            if (p_end) begin                    // The heights of the new cycle
                q_old = q_h; q_goto = q_gotp;
                for (int k = 0; k < 2; k++) begin
                    w = (q_w[k] > len) ? len : q_w[k];
                    if (w < q_w[k]) n_long++;
                    q_h[k] = (len == 0) ? q_h[k] : (w * 32768) / len;
                end
                // After a cycle shorter than the divider: no check until two long ones ended
                q_set   = (len > 24 && !q_short) ? 1 : 0;
                q_short = (len <= 24);
                q_gotp  = q_got;
            end
            else if (q_set > 0) q_set++;
            p_end = 0; p_irq = 0; e_end = 0;
            if (ce) p_d1 = 0;
            if (q_ctl % 16 == 0 || len == 0) begin q_clk = 0; q_tm = 0; end
            else if (ce) begin
                q_clk++;
                if (q_clk >= len) begin
                    q_clk = 0; q_tm++; e_end = 1;
                    if (q_tm >= ((q_ctl / 256 == 0) ? 16 : q_ctl / 256)) begin
                        q_tm = 0; p_irq = 1; n_irq++;
                        if ((q_ctl & 'h80) != 0) begin p_d1 = 1; n_d1++; end
                    end
                end
            end
            if (e_end) begin
                for (int k = 0; k < 2; k++) if (q_f[k].size() > 0) begin
                    q_w[k] = (q_f[k].pop_front() + 4095) % 4096;
                    q_got[k] = 1;
                end
                p_end = 1;
            end
            // Writes; the Mega Drive's a clock late if both write a width
            pa = 0; mpa = 0;
            if (m_wr) regs(0, int'(m_adr), m_be, m_dat, mpa, mpv);
            if (s_wr) regs(1, int'(s_adr), s_be, s_dat, pa, pv);
            if (pa != 0) begin
                push(pa, pv);
                if (mpa != 0) begin q_hold = 1; q_hold_a = mpa; q_hold_v = mpv; n_both++; end
            end
            else if (q_hold) begin push(q_hold_a, q_hold_v); q_hold = 0; end
            else if (mpa != 0) push(mpa, mpv);
        end
    end : MODEL

    //-----------------------------------------------------------------------------------
    // The mix: the average of what the DUT gave, checked above
    //-----------------------------------------------------------------------------------
    bit     quiet = 0;                          // md silent
    bit     pause = 0;                          // No samples from md
    int     t_cnt = 0, n_mix = 0, n_clip = 0, s_n = 0;
    longint s_l = 0, s_r = 0, e_l, e_r;
    function automatic int add(input longint sum, input int md);
        longint v;
        v = sum * 5721;
        v = (v >= 0) ? v / 4194304 : -((-v + 4194303) / 4194304);  // Floor
        v += md;
        return (v > 32767) ? 32767 : (v < -32768) ? -32768 : int'(v);
    endfunction
    always @(posedge clk) begin : SAMPLES
        if (rst_n) begin
            if (o_tick) begin
                n_mix++;
                check(int'(snd_l) == add(e_l, int'(md_l)) && int'(snd_r) == add(e_r, int'(md_r)), "mix",
                      $sformatf("%0d %0d, want %0d %0d", snd_l, snd_r, add(e_l, int'(md_l)), add(e_r, int'(md_r))));
                if (snd_l == 16'sh7FFF || snd_l == 16'sh8000) n_clip++;
            end
            if (tick) begin e_l = s_l; e_r = s_r; s_l = 0; s_r = 0; s_n = 0; end
            if (s_n < 1008) begin s_l += longint'(l); s_r += longint'(r); s_n++; end
            if (!pause) t_cnt = (t_cnt + 1) % 1008;
        end
        tick <= rst_n && !pause && (t_cnt == 1007);
        if (rst_n && !pause && t_cnt == 1007) begin
            md_l <= quiet ? 16'sd0 : 16'($urandom());
            md_r <= quiet ? 16'sd0 : 16'($urandom());
        end
    end : SAMPLES

    task automatic wr_s(input int a, input logic [1:0] be, input int d);
        @(posedge clk); #1 s_wr = 1; s_adr = 3'(a); s_be = be; s_dat = 16'(d);
        @(posedge clk); #1 s_wr = 0;
    endtask

    task automatic wr_b(input int m, input logic [1:0] be, input int d);   // $34, from either side
        if (m == 1) wr_s(2, be, d);
        else begin
            @(posedge clk); #1 m_wr = 1; m_adr = 2; m_be = be; m_dat = 16'(d);
            @(posedge clk); #1 m_wr = 0;
        end
    endtask

    initial begin : MAIN
        int width, cyc, kind;
        repeat (4) @(posedge clk);
        #1 rst_n = 1;
        // A side is at zero until its FIFO has given a width: none, the left one, both
        wr_s(1, 2'b11, 100); wr_s(0, 2'b11, 'h0105);
        repeat (1000) @(posedge clk);
        check(l == 0 && r == 0, "height", "not zero before the first width");
        wr_s(2, 2'b11, 80);
        repeat (1000) @(posedge clk);
        check(int'(l) == (79 * 32768) / 99 - 16384 && r == 0, "height", "the left side alone");
        wr_s(3, 2'b11, 20);
        repeat (1000) @(posedge clk);
        check(int'(r) == (19 * 32768) / 99 - 16384, "height", "the right side after it");
        // Single bytes: the even one waits for the odd one, and serves once
        wr_s(1, 2'b11, 1001);
        for (int m = 0; m < 2; m++) begin
            wr_b(m, 2'b10, 'h200); wr_b(m, 2'b01, 'h010); wr_b(m, 2'b01, 'h020);
            repeat (3) @(posedge dut.c_pop);
            repeat (100) @(posedge clk);
            check(q_w[0] == 'h01F && int'(l) == ('h01F * 32768) / 1000 - 16384, "height", "an odd byte after a pair of bytes");
        end
        // Random: cycles of 26 to 300 clocks, and short ones; both sides write
        for (int i = 0; i < 1500000; i++) begin
            @(posedge clk); #1;
            m_wr = 0; s_wr = 0;
            if (i % 50000 == 30000) pause = 1;
            if (i % 50000 == 45000) pause = 0;
            if (i % 20000 == 0) begin
                cyc = (i % 100000 == 80000) ? $urandom_range(0, 24) : (i % 60000 == 0) ? $urandom_range(26, 60) : $urandom_range(60, 300);
                if (cyc == 0 && i % 3 != 0) cyc = 1;
                s_wr = 1; s_adr = 1; s_be = 3; s_dat = 16'(cyc);
            end
            else if (i % 4 == 0) begin
                m_adr = 3'($urandom_range(2, 5)); s_adr = 3'($urandom_range(2, 5));
                if ($urandom_range(0, 1500) == 0) begin s_adr = 0; end
                if ($urandom_range(0, 1500) == 0) begin m_adr = 0; end
                m_be = ($urandom_range(0, 2) == 0) ? 2'($urandom_range(1, 2)) : 2'b11;
                s_be = ($urandom_range(0, 2) == 0) ? 2'($urandom_range(1, 2)) : 2'b11;
                m_dat = 16'($urandom()); s_dat = 16'($urandom());
                if (m_adr > 1) m_dat[11:0] = 12'($urandom_range(0, cyc + cyc / 4 + 1));
                if (s_adr > 1) s_dat[11:0] = 12'($urandom_range(0, cyc + cyc / 4 + 1));
                if (s_adr == 0) s_dat[11:8] = 4'($urandom_range(0, 4));
                kind = $urandom_range(0, (i / 50000 % 2 == 0) ? 60 : 400);
                m_wr = (kind < 2) || (kind == 4) || (m_adr == 0);
                s_wr = (kind == 2) || (kind == 3) || (kind == 4) || (s_adr == 0);
            end
        end
        @(posedge clk); #1 m_wr = 0; s_wr = 0;
        check(n_full > 1000 && n_empty > 1000 && n_both > 100 && n_drop > 100 && n_irq > 500 && n_d1 > 100 && n_long > 100 && n_lvl > 200000,
              "height", $sformatf("too few cases: %0d %0d %0d %0d %0d %0d %0d %0d", n_full, n_empty, n_both, n_drop, n_irq, n_d1, n_long, n_lvl));
        check(n_mix > 1000 && n_clip > 10, "mix", "too few samples");
        $display("[s32x_pwm_tb] check random: %0d clocks of heights, %0d interrupts, %0d DREQ1, %0d samples (%0d clamped)", n_lvl, n_irq, n_d1, n_mix, n_clip);

        // tone: cycle 1047, a width each, kept ahead by FULL
        quiet = 1;
        wr_s(1, 2'b11, 1047); wr_s(0, 2'b11, 'h0105);
        repeat (20000) @(posedge clk);
        fork
            for (int k = 0; k < 260; k++) begin     // 12 ms
                width = 1 + int'(523.0 + 500.0 * $sin(6.28318530718 * 440.0 * real'(k) / 21997.4));
                s_adr = 4;
                #1 while (s_rd[15]) @(posedge clk);
                wr_s(4, 2'b11, width);
            end
            begin                               // Compare with a sine of its own, after a while
                real ph, best, a, e, v [$];
                repeat (200) begin @(posedge o_tick); end
                repeat (400) begin @(posedge o_tick); #1 v.push_back(real'(int'(snd_l))); end
                best = 1.0e9;
                for (int p = 0; p < 360; p++) begin
                    e = 0.0;
                    for (int n = 0; n < 400; n++) begin
                        ph = 6.28318530718 * (440.0 * real'(n) * 1008.0 / 53693175.0 + real'(p) / 360.0);
                        a = (500.0 / 1046.0) * 45056.0 * $sin(ph);
                        e += (v[n] - a) * (v[n] - a);
                    end
                    e = $sqrt(e / 400.0);
                    if (e < best) best = e;
                end
                $display("[s32x_pwm_tb] check tone: amplitude %0d, the difference is %0.1f RMS", int'((500.0 / 1046.0) * 45056.0), best);
                check(best < 900.0, "tone", "not the sine that was written");
            end
        join
        if (failures != 0) $fatal(1, "[s32x_pwm_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_pwm_tb] PASS: flags, height, request, mix, tone");
        $finish;
    end : MAIN
endmodule : s32x_pwm_tb
`default_nettype wire
