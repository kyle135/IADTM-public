// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Bench for s32x_sys (with s32x_pwm) and s32x_raster. Named checks:
//    raster    two frames of md's sync: H blank 2,560 clocks after a line starts and 860
//              long, V blank 224 clocks into the H blanks of lines 223 and 261; then the
//              counters alone, without i_de, keep the same times
//    hcount    the manual's two examples (3.2.2), and the number of H interrupts in a frame
//              for H counts 0, 1, 7 and 255 with HEN 0 and 1
//    cmd       masking hides CMD, unmasking shows it again; V, H, PWM and VRES stay
//    pwm       cycle 1047 gives one interrupt every 1,046 x TM SH-2 clocks (the manual's
//              22 kHz), 16 for TM = 0; none with both channels off
//    random    400,000 clocks of reads and writes of both sides, in words and bytes, with
//              events at random: every read and both levels, every clock, against a model
//              written from the manual
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_sys_tb;

    logic clk = 1'b0, rst_n = 1'b0, ce = 1'b0;
    always #9.312 clk = ~clk;
    int   div = 0;
    always @(posedge clk) begin : ENABLE
        div <= (div == 6) ? 0 : div + 1;
        ce  <= (div == 0) || (div == 2) || (div == 4);
    end : ENABLE

    logic        de = 0, vs_n = 1, r_hblk, r_vblk;
    logic [11:0] rh;
    logic [ 8:0] rv;
    s32x_raster u_raster ( .i_clk ( clk ), .i_rst_n ( rst_n ), .i_de ( de ), .i_vsync_n ( vs_n ),
                           .o_h ( rh ), .o_v ( rv ), .o_hblk ( r_hblk ), .o_vblk ( r_vblk ) );

    logic        fake = 0, f_hblk = 0, f_vblk = 0, vres = 0, cart_n = 0;
    logic        m_wr = 0, s_wr = 0, s_end = 0, s_cpu = 0;
    logic [ 6:1] m_adr = 0;
    logic [ 7:1] s_adr = 0;
    logic [ 1:0] m_be = 0, s_be = 0;
    logic [15:0] m_dat = 0, s_dat = 0, m_rd, s_rd;
    logic        aden, res_n, fm, rv_o, dreq0;
    logic [ 1:0] bank;
    logic [ 3:0] irl [2];
    wire         hblk = fake ? f_hblk : r_hblk;
    wire         vblk = fake ? f_vblk : r_vblk;

    logic dreq1;
    /* verilator lint_off PINCONNECTEMPTY */
    s32x_sys dut (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
        .i_m_wr ( m_wr ), .i_m_adr ( m_adr ), .i_m_be ( m_be ), .i_m_dat ( m_dat ), .o_m_dat ( m_rd ),
        .i_s_cpu ( s_cpu ), .i_s_wr ( s_wr ), .i_s_rd ( s_end ), .i_fb_full ( 1'b0 ), .i_fb_empty ( 1'b1 ), .o_dreq0 ( dreq0 ), .o_dreq1 ( dreq1 ), .o_pwm_l ( ), .o_pwm_r ( ), .i_s_adr ( s_adr ), .i_s_be ( s_be ), .i_s_dat ( s_dat ), .o_s_dat ( s_rd ),
        .i_hblk ( hblk ), .i_vblk ( vblk ), .i_vres ( vres ), .i_cart_n ( cart_n ),
        .o_aden ( aden ), .o_res_n ( res_n ), .o_fm ( fm ), .o_rv ( rv_o ), .o_bank ( bank ), .o_irl ( irl ) );
    /* verilator lint_on PINCONNECTEMPTY */

    int failures = 0;
    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 30) $display("[s32x_sys_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The model: all the state as plain numbers, a step a clock
    //-----------------------------------------------------------------------------------
    bit       q_fm, q_res, q_aden, q_rv, q_68s, q_cm, q_hen;
    bit [1:0] q_int, q_bank;
    bit [3:0] q_mask [2];
    bit [7:0] q_hreg;
    int       q_hleft;                          // H blanks still to pass without an interrupt
    bit       q_hload;                          // The counter takes the register at the end
    bit [7:0] q_dreq [8];                       // $08-$0F by byte
    int       q_left;                           // Words of the transfer
    bit [15:0] q_fifo [$];                      // Words written and not read, oldest first
    int       q_np, q_nr;                       // Words written and read since it was emptied
    bit [15:0] q_last;                          // The word read last
    bit       q_low;                            // A word was read, no SH-2 clock since
    int       n_push = 0, n_pop = 0, n_full = 0, n_ends = 0;
    bit [7:0] q_comm [16];
    bit [7:0] q_pwm [4];                        // $30-$33 by byte
    int       q_wide [2];                       // Widths in the left and the right FIFO
    bit       q_dreq1;
    int       n_wide [4], n_dreq1 = 0;
    bit       k_vres [2], k_v [2], k_h [2], k_p [2];
    bit       p_hblk, p_vblk, p_irq;            // a clock ago; a PWM interrupt due
    longint   q_pclk, q_ptm;                    // SH-2 clocks, cycles

    function automatic bit [15:0] cut(input int off, input bit [15:0] v);   // Bits that exist
        case (off)
            'h08, 'h0C: return v & 16'h00FF;
            'h0A:       return v & 16'hFFFE;
            default:    return v;
        endcase
    endfunction

    // The FIFO by counting: words come out by whole blocks of four, and there are two
    function automatic bit f_word();            // A word is there for the SH-2
        return (q_np / 4) * 4 > q_nr;
    endfunction
    function automatic bit f_full();
        return (q_np / 4) - (q_nr / 4) == 2;
    endfunction

    function automatic bit [15:0] want_rd(input bit sh2, input int cpu, input int off);
        bit [15:0] v;
        v = 0;
        if (off >= 'h20 && off < 'h30) v = {q_comm[off - 'h20], q_comm[off - 'h1F]};
        else if (off == 'h30 || off == 'h32) v = {q_pwm[off - 'h30], q_pwm[off - 'h2F]};
        else if (off == 'h34) v = (q_wide[0] == 3 ? 16'h8000 : 0) | (q_wide[0] == 0 ? 16'h4000 : 0);
        else if (off == 'h36) v = (q_wide[1] == 3 ? 16'h8000 : 0) | (q_wide[1] == 0 ? 16'h4000 : 0);
        else if (off == 'h38) v = (q_wide[0] + q_wide[1] == 6 ? 16'h8000 : 0) | (q_wide[0] + q_wide[1] == 0 ? 16'h4000 : 0);
        else if (off == 'h10) v = 16'(q_left);
        else if (off >= 'h08 && off < 'h10) v = cut(off, {q_dreq[off - 8], q_dreq[off - 7]});
        else if (!sh2) case (off)
            'h00: v = 16'h0080 | (q_fm ? 16'h8000 : 0) | (q_res ? 2 : 0) | (q_aden ? 1 : 0);
            'h02: v = 16'(q_int);
            'h04: v = 16'(q_bank);
            'h06: v = (f_full() ? 16'h0080 : 0) | (q_68s ? 4 : 0) | (q_rv ? 1 : 0);
            'h1A: v = q_cm ? 1 : 0;
            default: ;
        endcase
        else case (off)
            'h00: v = (q_fm ? 16'h8000 : 0) | (q_aden ? 16'h0200 : 0) | (cart_n ? 16'h0100 : 0) |
                      (q_hen ? 16'h0080 : 0) | 16'(q_mask[cpu]);
            'h04: v = 16'(q_hreg);
            'h12: v = f_word() ? q_fifo[0] : q_last;
            'h06: v = 16'h4000 | (q_68s ? 4 : 0) | (q_rv ? 1 : 0);
            default: ;
        endcase
        return v;
    endfunction

    function automatic int want_irl(input int c);
        if (k_vres[c]) return 14;
        if (k_v[c]) return 12;
        if (k_h[c]) return 10;
        if (q_int[c] && q_mask[c][1]) return 8;
        if (k_p[c]) return 6;
        return 0;
    endfunction

    task automatic model_byte(input bit sh2, input int cpu, input int a, input bit [7:0] d);
        if (a >= 'h20 && a < 'h30) q_comm[a - 'h20] = d;
        else if (a == 'h31) q_pwm[1] = sh2 ? (d & 8'h8F) : ((q_pwm[1] & 8'h80) | (d & 8'h0F));
        else if (a == 'h30) begin if (sh2) q_pwm[0] = d & 8'h0F; end
        else if (a == 'h32) q_pwm[2] = d & 8'h0F;
        else if (a == 'h33) q_pwm[3] = d;
        else if (a == 'h35 || a == 'h37 || a == 'h39) begin
            if (a != 'h37 && q_wide[0] < 3) q_wide[0]++;
            if (a != 'h35 && q_wide[1] < 3) q_wide[1]++;
        end
        else if (!sh2) case (a)
            'h00: q_fm = d[7];
            'h01: {q_res, q_aden} = d[1:0];
            'h03: q_int = d[1:0];
            'h05: q_bank = d[1:0];
            'h07: begin
                q_68s = d[2]; q_rv = d[0];
                if (!d[2]) begin q_fifo.delete(); q_np = 0; q_nr = 0; q_low = 0; end
            end
            'h08, 'h09, 'h0A, 'h0B, 'h0C, 'h0D, 'h0E, 'h0F: q_dreq[a - 8] = d;
            'h10: q_left = (q_left & 'h00FF) | (int'(d) << 8);
            'h11: q_left = (q_left & 'hFF00) | (int'(d) & 'hFC);
            'h1B: q_cm = d[0];
            default: ;
        endcase
        else case (a)
            'h00: q_fm = d[7];
            'h01: begin q_hen = d[7]; q_mask[cpu] = d[3:0]; end
            'h05: q_hreg = d;
            default: ;
        endcase
    endtask

    task automatic model_reset;
        q_fm = 0; q_res = 0; q_aden = 0; q_rv = 0; q_68s = 0; q_cm = 0; q_hen = 0; q_int = 0; q_bank = 0;
        q_hreg = 0; q_hleft = 0; q_hload = 0; p_hblk = 0; p_vblk = 0; p_irq = 0; q_pclk = 0; q_ptm = 0;
        for (int c = 0; c < 2; c++) begin q_mask[c] = 0; k_vres[c] = 0; k_v[c] = 0; k_h[c] = 0; k_p[c] = 0; end
        for (int i = 0; i < 8; i++) q_dreq[i] = 0;
        q_fifo.delete(); q_np = 0; q_nr = 0; q_low = 0; q_last = 0; q_left = 0;
        for (int i = 0; i < 16; i++) q_comm[i] = 0;
        for (int i = 0; i < 4; i++) q_pwm[i] = 0;
        q_wide[0] = 0; q_wide[1] = 0; q_dreq1 = 0;
    endtask

    always @(posedge clk) begin : MODEL
        bit       e_v, e_h, e_p, e_pop, e_push, was_res, was_hen;
        bit [3:0] was_mask [2];
        int       period, tm;
        if (!rst_n) model_reset();
        else begin
            was_res = q_res;
            was_hen = q_hen;
            was_mask = q_mask;
            // Events of this clock
            e_v = vblk && !p_vblk;
            e_h = 0;
            if (hblk && !p_hblk && (!vblk || was_hen)) begin
                if (q_hleft == 0) begin e_h = 1; q_hload = 1; end
                else q_hleft--;
            end
            else if (q_hload && !hblk) begin q_hload = 0; q_hleft = int'(q_hreg); end
            p_hblk = hblk;
            p_vblk = vblk;
            e_p = p_irq;
            p_irq = 0;
            // The PWM timer runs on the registers as they were
            period = (int'({q_pwm[2][3:0], q_pwm[3]}) + 4095) % 4096;
            tm = (q_pwm[0] == 0) ? 16 : int'(q_pwm[0]);
            if (ce) q_dreq1 = 0;
            if (q_pwm[1][3:0] == 0 || period == 0) begin q_pclk = 0; q_ptm = 0; end
            else if (ce) begin
                q_pclk++;
                if (q_pclk >= longint'(period)) begin
                    q_pclk = 0;
                    q_ptm++;
                    for (int k = 0; k < 2; k++) if (q_wide[k] > 0) q_wide[k]--;
                    if (q_ptm >= longint'(tm)) begin
                        q_ptm = 0; p_irq = 1; q_dreq1 = q_pwm[1][7];
                        if (q_dreq1) n_dreq1++;
                    end
                end
            end
            // The FIFO: both ends on the state as it was
            e_pop  = s_end && s_adr == 7'h09 && f_word();
            e_push = m_wr && m_adr == 6'h09 && q_68s && !f_full();
            q_low  = e_pop || (q_low && !ce);
            if (e_push) begin
                q_fifo.push_back(m_dat); q_np++; n_push++;
                q_left = (q_left + 65535) % 65536;
                if (q_left == 0) begin q_68s = 0; n_ends++; end
            end
            if (e_pop) begin q_last = q_fifo.pop_front(); q_nr++; n_pop++; end
            if (f_full()) n_full++;
            // Writes: the clears first, so that an event in the same clock is kept
            if (s_wr && s_adr[7:6] == 0) case ({s_adr[5:1], 1'b0})
                6'h14: k_vres[s_cpu] = 0;
                6'h16: k_v[s_cpu] = 0;
                6'h18: k_h[s_cpu] = 0;
                6'h1A: q_int[s_cpu] = 0;
                6'h1C: k_p[s_cpu] = 0;
                default: ;
            endcase
            for (int c = 0; c < 2; c++) begin
                if (vres) k_vres[c] = 1;
                if (e_v && was_mask[c][3]) k_v[c] = 1;
                if (e_h && was_mask[c][2]) k_h[c] = 1;
                if (e_p && was_mask[c][0]) k_p[c] = 1;
            end
            if (m_wr && !m_adr[6]) for (int b = 0; b < 2; b++)
                if (m_be[1 - b]) model_byte(0, 0, int'({m_adr[5:1], 1'b0}) + b, b == 0 ? m_dat[15:8] : m_dat[7:0]);
            if (s_wr && s_adr[7:6] == 0) for (int b = 0; b < 2; b++)
                if (s_be[1 - b]) model_byte(1, int'(s_cpu), int'({s_adr[5:1], 1'b0}) + b, b == 0 ? s_dat[15:8] : s_dat[7:0]);
            if (!was_res) for (int c = 0; c < 2; c++) begin
                q_mask[c] = 0; k_vres[c] = 0; k_v[c] = 0; k_h[c] = 0; k_p[c] = 0;
            end
        end
    end : MODEL

    int n_lvl [2][16];
    always @(negedge clk) begin : COMPARE
        if (rst_n) begin
            for (int c = 0; c < 2; c++) begin
                check(int'(irl[c]) == want_irl(c), "random", $sformatf("level of SH-2 %0d is %0d, want %0d", c, irl[c], want_irl(c)));
                n_lvl[c][irl[c]]++;
            end
            check(m_rd === (m_adr[6] ? 16'h0 : want_rd(0, 0, int'({m_adr, 1'b0}))), "random",
                  $sformatf("Mega Drive reads %h at %02h, want %h", m_rd, {m_adr, 1'b0}, want_rd(0, 0, int'({m_adr, 1'b0}))));
            check(s_rd === (s_adr[7:6] != 0 ? 16'h0 : want_rd(1, int'(s_cpu), int'({s_adr, 1'b0}))), "random",
                  $sformatf("SH-2 %0d reads %h at %02h, want %h", s_cpu, s_rd, {s_adr, 1'b0}, want_rd(1, int'(s_cpu), int'({s_adr, 1'b0}))));
            check(dreq0 == (f_word() && !q_low), "random", $sformatf("DREQ0 is %0d (%0d words in, %0d read)", dreq0, q_np, q_nr));
            check(dreq1 == q_dreq1, "random", $sformatf("DREQ1 is %0d", dreq1));
            n_wide[q_wide[0]]++;
            check({aden, res_n, fm, rv_o, bank} === {q_aden, q_res, q_fm, q_rv, q_bank}, "random", "a setting");
        end
    end : COMPARE

    //-----------------------------------------------------------------------------------
    // Drivers for the directed tests
    //-----------------------------------------------------------------------------------
    task automatic wr_m(input int a, input logic [15:0] d);
        @(posedge clk); #1 m_wr = 1; m_adr = 6'(a >> 1); m_be = 2'b11; m_dat = d;
        @(posedge clk); #1 m_wr = 0;
    endtask
    task automatic wr_s(input int c, input int a, input logic [15:0] d);
        @(posedge clk); #1 s_wr = 1; s_cpu = c[0]; s_adr = 7'(a >> 1); s_be = 2'b11; s_dat = d;
        @(posedge clk); #1 s_wr = 0;
    endtask
    task automatic hb(input bit v, output bit hit);     // One H blank, the interrupt cleared after it
        @(posedge clk); #1 f_hblk = v;
        repeat (3) @(posedge clk);
        hit = (irl[0] == 4'd10);
    endtask

    // Interrupts of SH-2 0 at level l over n clocks, each cleared at once by writing a
    task automatic count_irq(input int n, input int l, input int a, output int got);
        got = 0;
        for (int i = 0; i < n; i++) begin
            @(posedge clk); #1;
            if (s_wr) s_wr = 0;
            else if (int'(irl[0]) == l) begin
                got++;
                s_wr = 1; s_cpu = 0; s_adr = 7'(a >> 1); s_be = 2'b11; s_dat = 0;
            end
        end
        s_wr = 0;
    endtask

    //-----------------------------------------------------------------------------------
    // md's picture area and vertical sync, from line v0 for n lines
    //-----------------------------------------------------------------------------------
    int  md_v = 0, md_h = 0;
    bit  md_on = 0;
    always @(posedge clk) if (md_on) begin : MD_SYNC
        md_h <= (md_h == 3419) ? 0 : md_h + 1;
        if (md_h == 3419) md_v <= (md_v == 261) ? 0 : md_v + 1;
        de   <= (md_v < 224) && (md_h < 2560);
        vs_n <= !(md_v >= 235 && md_v < 238);
    end : MD_SYNC

    initial begin : MAIN
        bit  hit;
        int  got, n, fr, hb0, hb1, vb0, vb1, want;
        longint t0;
        repeat (5) @(posedge clk);
        rst_n = 1;

        // raster: lock first, then measure from md's own position
        md_on = 1; md_v = 200; md_h = 777;
        while (!(md_v == 0 && md_h == 1)) @(posedge clk);
        for (int part = 0; part < 2; part++) begin
            for (int i = 0; i < 2 * 262 * 3420; i++) begin
                @(negedge clk);
                // de is md_h's flop: md_h = 1 here means de rose a clock ago
                n = (md_h + 3420 - 2) % 3420;
                if (n == 0 || n == 2559 || n == 2560 || n == 2783 || n == 2784 || n == 3419) begin
                    hb0 = (n >= 2560) ? 1 : 0;
                    got = (md_h < 2) ? (md_v + 261) % 262 : md_v;
                    vb0 = ((got == 223 && n >= 2784) || got > 223) && !(got == 261 && n >= 2784) ? 1 : 0;
                    check(int'(r_hblk) == hb0 && int'(rh) == n, "raster", $sformatf("line %0d clock %0d: h %0d, H blank %0d", got, n, rh, r_hblk));
                    check(int'(r_vblk) == vb0 && int'(rv) == got, "raster", $sformatf("line %0d clock %0d: v %0d, V blank %0d", got, n, rv, r_vblk));
                end
                if (part == 1) begin force de = 1'b0; end       // The counters run on alone
            end
        end
        release de;
        $display("[s32x_sys_tb] check raster: done");

        // hcount: the manual's examples
        wr_m('h00, 16'h0003);
        fake = 1; f_hblk = 0; f_vblk = 0;
        repeat (5) @(posedge clk);
        wr_s(0, 'h00, 16'h0004);
        hb(1, hit);
        check(hit, "hcount", "count 0: no interrupt");
        wr_s(0, 'h04, 16'h0001);                // Example 1: set to 1 during an H blank
        wr_s(0, 'h18, 0);
        hb(0, hit); hb(1, hit); check(!hit, "hcount", "example 1: in the first H blank");
        hb(0, hit); hb(1, hit); check(hit, "hcount", "example 1: not in the second");
        wr_s(0, 'h04, 16'h0000);
        wr_s(0, 'h18, 0);
        hb(0, hit); wr_s(0, 'h04, 16'h0001);    // Example 2: from 0 to 1 outside an H blank
        hb(1, hit); check(hit, "hcount", "example 2: not in the next H blank");
        wr_s(0, 'h18, 0);
        hb(0, hit); hb(1, hit); check(!hit, "hcount", "example 2: in the one after it");
        hb(0, hit); hb(1, hit); check(hit, "hcount", "example 2: not in the second after it");
        wr_s(0, 'h18, 0); hb(0, hit);
        fake = 0;
        for (int hen = 0; hen < 2; hen++)
            for (int k = 0; k < 4; k++) begin
                n = (k == 0) ? 0 : (k == 1) ? 1 : (k == 2) ? 7 : 255;
                wr_s(0, 'h04, 16'(n));
                wr_s(0, 'h00, hen ? 16'h0084 : 16'h0004);
                // Until the new count is in; at first also until the raster, let go in the
                // middle of a line above, has seen the top of a picture
                count_irq((k + hen == 0 ? 2 : 1) * 262 * 3420 + 1000, 10, 'h18, got);
                // Frames in which the H blanks that count are a multiple of n + 1; for 255
                // with HEN that would be 128, so 8 frames: 2,096 H blanks, 8 or 9 interrupts
                fr   = (n == 255) ? 8 : (n == 7 && hen != 0) ? 4 : 1;
                want = fr * (hen != 0 ? 262 : 224) / (n + 1);
                count_irq(fr * 262 * 3420, 10, 'h18, got);
                if (n == 255 && hen != 0 && got == want + 1) want++;
                check(got == want, "hcount", $sformatf("HEN %0d, H count %0d: %0d interrupts, want %0d", hen, n, got, want));
            end
        $display("[s32x_sys_tb] check hcount: done");

        // cmd
        wr_s(0, 'h00, 0); wr_s(0, 'h04, 0);
        wr_m('h02, 16'h0001);
        repeat (3) @(posedge clk);
        check(irl[0] == 0, "cmd", "CMD while masked");
        wr_s(0, 'h00, 16'h0002); repeat (3) @(posedge clk); check(irl[0] == 8 && irl[1] == 0, "cmd", "not shown when unmasked");
        wr_s(0, 'h00, 16'h0000); repeat (3) @(posedge clk); check(irl[0] == 0, "cmd", "not hidden by the mask");
        wr_s(0, 'h00, 16'h0002); repeat (3) @(posedge clk); check(irl[0] == 8, "cmd", "not shown again");
        wr_s(1, 'h1A, 0);        repeat (3) @(posedge clk); check(irl[0] == 8, "cmd", "cleared by the other SH-2");
        wr_s(0, 'h1A, 0);        repeat (3) @(posedge clk); check(irl[0] == 0, "cmd", "not cleared");
        m_adr = 1; @(negedge clk); check(m_rd == 0, "cmd", "INTM still set");
        fake = 1; f_hblk = 0; f_vblk = 0; repeat (3) @(posedge clk);
        wr_s(0, 'h00, 16'h0008); #1 f_vblk = 1; repeat (3) @(posedge clk); f_vblk = 0;
        wr_s(0, 'h00, 16'h0000); repeat (3) @(posedge clk); check(irl[0] == 12, "cmd", "the mask took V away");
        wr_s(0, 'h16, 0);        repeat (3) @(posedge clk); check(irl[0] == 0, "cmd", "V not cleared");
        #1 f_vblk = 1; repeat (3) @(posedge clk); f_vblk = 0;
        wr_s(0, 'h00, 16'h0008); repeat (3) @(posedge clk); check(irl[0] == 0, "cmd", "a V from before the unmasking");
        $display("[s32x_sys_tb] check cmd: done");

        // pwm
        wr_s(0, 'h00, 16'h0001);
        wr_s(0, 'h32, 16'd1047);
        for (int k = 0; k < 3; k++) begin
            n = (k == 0) ? 1 : (k == 1) ? 3 : 0;
            wr_s(0, 'h30, 16'(n << 8 | 5));
            while (irl[0] != 6) @(posedge clk);
            wr_s(0, 'h1C, 0);
            got = 0;
            while (irl[0] != 6) begin @(posedge clk); if (ce) got++; end
            want = 1046 * (n == 0 ? 16 : n);
            check(got >= want - 3 && got <= want + 3, "pwm", $sformatf("TM %0d: %0d SH-2 clocks, want %0d", n, got, want));
            wr_s(0, 'h1C, 0);
        end
        wr_s(0, 'h30, 16'h0100);
        count_irq(20000, 6, 'h1C, got); check(got == 0, "pwm", "an interrupt with both channels off");
        wr_s(0, 'h32, 16'd1); wr_s(0, 'h30, 16'h0105);
        count_irq(20000, 6, 'h1C, got); check(got == 0, "pwm", "an interrupt with cycle 1");
        $display("[s32x_sys_tb] check pwm: done");

        // random
        for (int c = 0; c < 2; c++) for (int l = 0; l < 16; l++) n_lvl[c][l] = 0;
        for (int i = 0; i < 400000; i++) begin
            @(posedge clk); #1;
            vres = ($urandom_range(0, 1500) == 0);
            if ($urandom_range(0, 12) == 0) f_hblk = !f_hblk;
            if ($urandom_range(0, 150) == 0) f_vblk = !f_vblk;
            if ($urandom_range(0, 3000) == 0) cart_n = !cart_n;
            m_adr = 6'($urandom_range(0, 63)); m_be = 2'($urandom_range(1, 3)); m_dat = 16'($urandom());
            s_adr = 7'($urandom_range(0, 63)); s_be = 2'($urandom_range(1, 3)); s_dat = 16'($urandom());
            if ($urandom_range(0, 40) == 0) s_adr[7:6] = 2'($urandom_range(0, 3));
            s_cpu = 1'($urandom());
            m_wr = ($urandom_range(0, 3) == 0);
            s_wr = ($urandom_range(0, 3) == 0);
            if (m_adr == 0 && $urandom_range(0, 50) != 0) m_dat[1] = 1;     // Mostly running
            if (s_adr == 'h19) s_dat[11:5] = 0;                             // Short PWM cycles
            if (m_adr == 'h19) m_dat[11:5] = 0;
            if (s_adr == 2) s_dat[7:3] = 0;
            if (s_adr >= 'h0A && s_adr <= 'h0E && $urandom_range(0, 3) != 0) s_wr = 0;
            // Half of the time, in turns: the FIFO in use, short lengths, 68S mostly left on
            if (i[11]) begin
                if ($urandom_range(0, i[12] ? 3 : 9) == 0) m_adr = 6'h09;
                if ($urandom_range(0, i[12] ? 9 : 3) == 0) begin s_adr = 7'h09; s_wr = 0; end
                if ($urandom_range(0, 60) == 0) begin m_adr = 6'h08; m_dat[15:6] = 0; end
                else if (m_adr == 8) m_wr = 0;
                if (m_adr == 3 && $urandom_range(0, 30) != 0) m_dat[2] = 1;
            end
            // Both sides' pulse widths in one clock: s32x_pwm_tb
            if (s_wr && s_adr >= 'h1A && s_adr <= 'h1C && m_adr >= 'h1A && m_adr <= 'h1C) m_wr = 0;
            s_end = !s_wr && ($urandom_range(0, 1) == 0);
        end
        for (int c = 0; c < 2; c++)
            for (int l = 0; l <= 14; l += 2)
                if (l == 0 || l >= 6)
                    check(n_lvl[c][l] > 500, "random", $sformatf("SH-2 %0d had level %0d for %0d clocks only", c, l, n_lvl[c][l]));
        check(n_push > 5000 && n_pop > 5000 && n_full > 1000 && n_ends > 40, "random",
              $sformatf("FIFO: %0d words written, %0d read, full for %0d clocks, %0d transfers ended", n_push, n_pop, n_full, n_ends));
        check(n_wide[0] > 500 && n_wide[1] > 500 && n_wide[2] > 500 && n_wide[3] > 500 && n_dreq1 > 100, "random",
              $sformatf("PWM: %0d, %0d, %0d, %0d clocks with 0 to 3 widths, %0d DREQ1", n_wide[0], n_wide[1], n_wide[2], n_wide[3], n_dreq1));
        $display("[s32x_sys_tb] check random: done (FIFO: %0d words in, %0d out, full %0d clocks, %0d ends)", n_push, n_pop, n_full, n_ends);
        if (failures != 0) $fatal(1, "[s32x_sys_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_sys_tb] PASS: raster, hcount, cmd, pwm, random");
        $finish;
    end : MAIN

    initial begin #900ms; $fatal(1, "[s32x_sys_tb] FAIL: no end (%0d checks failed)", failures); end

endmodule : s32x_sys_tb
`default_nettype wire
