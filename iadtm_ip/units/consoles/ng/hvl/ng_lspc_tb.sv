// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_lspc (Gate 4). Two instances run side by side, one
//  per mode pin: dut_n in the 264-line mode, dut_p in the 312-line mode. The bench
//  drives the pixel enable every fourth master clock, as ng_clkgen does, and checks the
//  raster against its own count of enables. The register tests run on dut_n (the timer
//  stop test on dut_p), against a VRAM model indexed by the address rule. Named checks:
//    lspc_reset     registers clear, raster at the first pixel of the first line
//    lspc_raster    every line 384 pixels; lines in order from $F8 (or $C8) to $1FF;
//                   frames of 264 x 384 and 312 x 384 pixels, measured over 3 frames
//    lspc_vblank    one V-blank pulse per frame, at the first pixel of line $1F0
//    lspc_mode_read REG_LSPCMODE reads the line counter, the mode bit and the
//                   auto-animation counter, at random times in both modes
//    lspc_vram      2,000 random writes over slow and fast VRAM through REG_VRAMADDR,
//                   REG_VRAMRW and REG_VRAMMOD (modulo 0, 1, $20, -1 and random), every
//                   word read back; A15 never changes; fast VRAM mirrors every 2 Ki words;
//                   reads never move the address; offsets 4-7 read as 0-3
//    lspc_timer     reload at 0 (period value + 1 pixels for 1, 15, 383 and 1000), one
//                   shot without D7, reload on REG_TIMERLOW with D5, reload after
//                   pixel 286 of line $1F0 with D6 (both modes), interrupt only with D4
//    lspc_timer_stop REG_TIMERSTOP in the 312-line mode: no timer event in the first
//                   16 and last 16 lines; the counter holds there
//    lspc_auto_anim the counter advances every speed + 1 frames (speeds 0 and 2),
//                   at line $100 and no earlier, also while D3 is set
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_lspc_tb;

    localparam int LINE_PIX = 384;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_pix = 1'b0;
    logic        sel = 1'b0, wr = 1'b0;
    logic [ 3:1] adr = 3'd0;
    logic [15:0] wdat = 16'd0;
    logic [15:0] rdat_n, rdat_p;
    logic        vb_n, vb_p, ti_n, ti_p, te_n, te_p, fs_n, fs_p, pm_n, pm_p, ao_n, ao_p;
    logic [ 8:0] line_n, line_p, h_n, h_p;
    logic [ 2:0] aa_n, aa_p;
    bit          use_p = 0;                     // Register cycles go to dut_p

    always #20.69 clk = ~clk;

    ng_lspc dut_n (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce_pix ( ce_pix ), .i_pal ( 1'b0 ),
        .i_sel ( sel && !use_p ), .i_wr ( wr ), .i_adr ( adr ), .i_dat ( wdat ), .o_dat ( rdat_n ),
        .o_irq_vblank ( vb_n ), .o_irq_timer ( ti_n ), .o_timer_event ( te_n ),
        .o_line ( line_n ), .o_hcnt ( h_n ), .o_frame_start ( fs_n ), .o_pal_mode ( pm_n ),
        .o_auto_anim ( aa_n ), .o_auto_anim_off ( ao_n ), .i_vr_adr ( 16'd0 ), .o_vr_dat ( ),
        .i_vf_adr ( 11'd0 ), .o_vf_dat ( ));

    ng_lspc dut_p (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce_pix ( ce_pix ), .i_pal ( 1'b1 ),
        .i_sel ( sel && use_p ), .i_wr ( wr ), .i_adr ( adr ), .i_dat ( wdat ), .o_dat ( rdat_p ),
        .o_irq_vblank ( vb_p ), .o_irq_timer ( ti_p ), .o_timer_event ( te_p ),
        .o_line ( line_p ), .o_hcnt ( h_p ), .o_frame_start ( fs_p ), .o_pal_mode ( pm_p ),
        .o_auto_anim ( aa_p ), .o_auto_anim_off ( ao_p ), .i_vr_adr ( 16'd0 ), .o_vr_dat ( ),
        .i_vf_adr ( 11'd0 ), .o_vf_dat ( ));

    //-----------------------------------------------------------------------------------
    // Pixel enable and the bench's own raster count
    //-----------------------------------------------------------------------------------
    int     failures = 0;
    int     ph = 0;
    longint n_pix = 0;                          // Pixel enables since reset
    string  phase = "lspc_reset";

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_lspc_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    always @(negedge clk) begin : CE_GEN
        ce_pix = rst_n && (ph == 0);
        ph = (ph == 3) ? 0 : ph + 1;
    end : CE_GEN

    // Expected raster of mode p after n pixel enables since reset.
    function automatic int lines_of(input bit p);
        return p ? 312 : 264;
    endfunction
    function automatic int exp_line(input bit p, input longint n);
        return ('h200 - lines_of(p)) + int'((n / LINE_PIX) % lines_of(p));
    endfunction

    // Per-mode event logs: pixel count at each pulse.
    longint vb_at [2][$], fs_at [2][$], te_at [2][$], ti_at [2][$];

    always @(posedge clk) begin : RASTER_CHECK
        if (rst_n) begin
            #1;
            if (ce_pix) n_pix++;
        end else n_pix = 0;
    end : RASTER_CHECK

    always @(negedge clk) begin : WATCH
        #2;
        if (rst_n) begin
            check(int'(h_n) == int'(n_pix % LINE_PIX) && int'(h_p) == int'(n_pix % LINE_PIX),
                  "lspc_raster", $sformatf("pixel %0d/%0d, want %0d", h_n, h_p, n_pix % LINE_PIX));
            check(int'(line_n) == exp_line(0, n_pix), "lspc_raster",
                  $sformatf("264-line mode: line $%03h, want $%03h", line_n, exp_line(0, n_pix)));
            check(int'(line_p) == exp_line(1, n_pix), "lspc_raster",
                  $sformatf("312-line mode: line $%03h, want $%03h", line_p, exp_line(1, n_pix)));
            check(!pm_n && pm_p, "lspc_mode_read", "latched mode");
            if (vb_n) vb_at[0].push_back(n_pix);
            if (vb_p) vb_at[1].push_back(n_pix);
            if (fs_n) fs_at[0].push_back(n_pix);
            if (fs_p) fs_at[1].push_back(n_pix);
            if (te_n) te_at[0].push_back(n_pix);
            if (te_p) te_at[1].push_back(n_pix);
            if (ti_n) ti_at[0].push_back(n_pix);
            if (ti_p) ti_at[1].push_back(n_pix);
            if (vb_n) check(line_n == 9'h1F0 && h_n == 0, "lspc_vblank", "V-blank off line $1F0 pixel 0");
            if (vb_p) check(line_p == 9'h1F0 && h_p == 0, "lspc_vblank", "V-blank off line $1F0 pixel 0");
            if (fs_n) check(line_n == 9'h0F8 && h_n == 0, "lspc_raster", "frame start off $F8");
            if (fs_p) check(line_p == 9'h0C8 && h_p == 0, "lspc_raster", "frame start off $C8");
        end
    end : WATCH

    //-----------------------------------------------------------------------------------
    // Register cycles
    //-----------------------------------------------------------------------------------
    task automatic reg_wr(input logic [2:0] r, input logic [15:0] d);
        @(negedge clk) #5;
        sel = 1; adr = r; wdat = d; wr = 1;
        @(negedge clk) #5;
        sel = 0; wr = 0;
    endtask

    logic [15:0] rv;
    task automatic reg_rd(input logic [2:0] r);
        @(negedge clk) #5;
        sel = 1; adr = r; wr = 0;
        @(negedge clk) #5;                       // registered VRAM read: one clock
        rv = use_p ? rdat_p : rdat_n;
        sel = 0;
    endtask

    task automatic wait_pix(input longint n);
        longint t_end;
        t_end = n_pix + n;
        while (n_pix < t_end) @(posedge clk);
    endtask

    task automatic wait_frame_start(input int p);
        int k;
        k = fs_at[p].size();
        while (fs_at[p].size() == k) @(negedge clk);
    endtask

    // To dut_n's line $100, where the auto-animation counter may step; it must not before.
    task automatic wait_anim();
        logic [2:0] aa;
        wait_frame_start(0);
        aa = aa_n;
        while (line_n != 9'h0FF) @(negedge clk);
        while (line_n == 9'h0FF) begin
            check(aa_n == aa, "lspc_auto_anim", "stepped before line $100");
            @(negedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // VRAM model
    //-----------------------------------------------------------------------------------
    logic [15:0] vram [0:65535];
    bit          vram_ok [0:65535];
    logic [15:0] m_adr = 0, m_mod = 0;
    int          n_vrd = 0;

    function automatic int phys(input logic [15:0] a);
        return a[15] ? ('h8000 + int'(a[10:0])) : int'(a[14:0]);
    endfunction

    task automatic v_setadr(input logic [15:0] a);
        reg_wr(3'd0, a); m_adr = a;
    endtask
    task automatic v_setmod(input logic [15:0] m);
        reg_wr(3'd2, m); m_mod = m;
    endtask
    task automatic v_write(input logic [15:0] d);
        reg_wr(3'd1, d);
        vram[phys(m_adr)] = d; vram_ok[phys(m_adr)] = 1;
        m_adr = {m_adr[15], 15'(m_adr[14:0] + m_mod[14:0])};
    endtask
    task automatic v_check(input logic [2:0] r, input string name);
        reg_rd(r);
        if (vram_ok[phys(m_adr)])
            check(rv == vram[phys(m_adr)], name, $sformatf("VRAM $%04h (offset %0d) reads %h, want %h",
                  m_adr, r, rv, vram[phys(m_adr)]));
        n_vrd++;
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        logic [15:0] a, d;
        int          tv [4] = '{1, 15, 383, 1000};
        longint      t0;
        int          aa0;
        void'($urandom(32'h4E47_0005));
        repeat (5) @(negedge clk);
        check(line_n == 9'h0F8 && line_p == 9'h0C8 && h_n == 0, "lspc_reset", "raster after reset");
        rst_n = 1'b1;
        reg_rd(3'd2); check(rv == 0, "lspc_reset", "modulo after reset");
        reg_rd(3'd3); check(rv[6:0] == 7'd0, "lspc_reset", $sformatf("REG_LSPCMODE %h after reset", rv));
        $display("[ng_lspc_tb] check lspc_reset done");

        // lspc_vram
        phase = "lspc_vram";
        for (int k = 0; k < 2000; k++) begin
            if (k % 50 == 0) begin
                case ((k / 50) % 5)
                    0: v_setmod(16'h0000);
                    1: v_setmod(16'h0001);
                    2: v_setmod(16'h0020);
                    3: v_setmod(16'hFFFF);
                    default: v_setmod(16'(urand()));
                endcase
                a = 16'(urand());
                if ((k / 50) % 2) a[15] = 1'b1;
                v_setadr(a);
                v_check(3'd0, "lspc_vram");
            end
            d = 16'(urand());
            v_write(d);
            if (k % 3 == 0) begin
                v_check(3'd1, "lspc_vram");
                v_check(3'd1, "lspc_vram");      // a read does not move the address
            end
        end
        for (int k = 0; k < 4000; k++) begin       // read back everything written
            a = 16'(urand());
            if (k % 2) a[15] = 1'b1;
            v_setadr(a);
            v_check($urandom_range(0, 1), "lspc_vram");
        end
        v_setadr(16'h8123); v_setmod(16'h0000); v_write(16'hA5A5);
        v_setadr(16'h8923); v_check(3'd0, "lspc_vram");       // fast VRAM mirror
        v_setadr(16'hF923); v_check(3'd0, "lspc_vram");
        v_setadr(16'h7FFF); v_setmod(16'h0001); v_write(16'h1111);
        check(m_adr == 16'h0000, "lspc_vram", "model wrap");
        v_check(3'd0, "lspc_vram");
        reg_rd(3'd4); check(rv == vram[phys(m_adr)] || !vram_ok[phys(m_adr)], "lspc_vram", "offset 4");
        reg_rd(3'd6); check(rv == m_mod, "lspc_vram", "offset 6 reads the modulo");
        $display("[ng_lspc_tb] check lspc_vram: %0d reads", n_vrd);

        // lspc_raster and lspc_vblank: three frames of the 312-line mode.
        phase = "lspc_raster";
        while (fs_at[1].size() < 4) @(negedge clk);
        for (int p = 0; p < 2; p++) begin
            for (int i = 1; i < fs_at[p].size(); i++)
                check(fs_at[p][i] - fs_at[p][i-1] == lines_of(p) * LINE_PIX, "lspc_raster",
                      $sformatf("%0d-line mode: frame of %0d pixels", lines_of(p),
                                fs_at[p][i] - fs_at[p][i-1]));
            check(vb_at[p].size() == fs_at[p].size() || vb_at[p].size() == fs_at[p].size() - 1,
                  "lspc_vblank", $sformatf("%0d V-blanks for %0d frames", vb_at[p].size(),
                                           fs_at[p].size()));
            for (int i = 1; i < vb_at[p].size(); i++)
                check(vb_at[p][i] - vb_at[p][i-1] == lines_of(p) * LINE_PIX, "lspc_vblank",
                      "V-blank spacing");
            $display("[ng_lspc_tb] check lspc_raster: %0d-line mode, %0d frames of %0d x %0d pixels",
                     lines_of(p), fs_at[p].size() - 1, lines_of(p), LINE_PIX);
        end

        // lspc_mode_read: random times, both modes.
        phase = "lspc_mode_read";
        for (int k = 0; k < 200; k++) begin
            use_p = k % 2;
            reg_rd($urandom_range(0, 1) ? 3'd3 : 3'd7);
            begin
                logic [8:0] ln; logic [2:0] an;
                ln = use_p ? line_p : line_n; an = use_p ? aa_p : aa_n;
                check(rv == {ln, 3'd0, use_p, an}, "lspc_mode_read",
                      $sformatf("REG_LSPCMODE %h, want %h", rv, {ln, 3'd0, use_p, an}));
            end
            wait_pix($urandom_range(1, 3000));
        end
        use_p = 0;
        $display("[ng_lspc_tb] check lspc_mode_read: 200 reads");

        // lspc_timer: reload at 0.
        phase = "lspc_timer";
        foreach (tv[i]) begin
            te_at[0].delete(); ti_at[0].delete();
            reg_wr(3'd4, 16'(tv[i] >> 16));
            reg_wr(3'd3, 16'h00B0);                  // D7 repeat, D5 load on low, D4 enable
            reg_wr(3'd5, 16'(tv[i]));
            t0 = n_pix;
            wait_pix(4 * (tv[i] + 1) + 4);
            check(te_at[0].size() >= 4, "lspc_timer", $sformatf("value %0d: %0d events", tv[i], te_at[0].size()));
            for (int e = 1; e < te_at[0].size(); e++)
                check(te_at[0][e] - te_at[0][e-1] == tv[i] + 1, "lspc_timer",
                      $sformatf("value %0d: events %0d pixels apart", tv[i], te_at[0][e] - te_at[0][e-1]));
            if (te_at[0].size() > 0)
                check(te_at[0][0] - t0 >= tv[i] && te_at[0][0] - t0 <= tv[i] + 2, "lspc_timer",
                      $sformatf("value %0d: first event %0d pixels after the load", tv[i], te_at[0][0] - t0));
            check(ti_at[0].size() == te_at[0].size(), "lspc_timer", "interrupt pulses with D4");
            $display("[ng_lspc_tb] check lspc_timer: value %0d, %0d events %0d pixels apart",
                     tv[i], te_at[0].size(), tv[i] + 1);
        end
        // One shot, and D4 clear: events without interrupts.
        te_at[0].delete(); ti_at[0].delete();
        reg_wr(3'd3, 16'h0020);                      // D5 only
        reg_wr(3'd4, 16'h0000);
        reg_wr(3'd5, 16'd99);
        wait_pix(1000);
        check(te_at[0].size() == 1 && ti_at[0].size() == 0, "lspc_timer",
              $sformatf("one shot: %0d events, %0d interrupts", te_at[0].size(), ti_at[0].size()));
        // A REG_TIMERLOW write without D5 does not load.
        te_at[0].delete();
        reg_wr(3'd3, 16'h0000);
        reg_wr(3'd5, 16'd10);
        wait_pix(200);
        check(te_at[0].size() == 0, "lspc_timer", "loaded without D5");
        // Reload once a frame (D6), after pixel 286 of line $1F0: the event comes value + 1
        // pixels later, so 287 + 501 pixels after the V-blank pulse at pixel 0.
        for (int p = 0; p < 2; p++) begin
            use_p = p[0];
            reg_wr(3'd4, 16'h0000); reg_wr(3'd5, 16'd500);
            reg_wr(3'd3, 16'h0050);                  // D6, D4
            wait_frame_start(p);
            te_at[p].delete(); ti_at[p].delete(); vb_at[p].delete();
            wait_frame_start(p); wait_frame_start(p);
            check(te_at[p].size() == 2 && ti_at[p].size() == 2 && vb_at[p].size() == 2, "lspc_timer",
                  $sformatf("frame reload, mode %0d: %0d events, %0d interrupts in 2 frames", p,
                            te_at[p].size(), ti_at[p].size()));
            for (int e = 0; e < te_at[p].size() && e < vb_at[p].size(); e++)
                check(te_at[p][e] - vb_at[p][e] == 287 + 501, "lspc_timer",
                      $sformatf("frame reload, mode %0d: event %0d pixels after V-blank", p,
                                te_at[p][e] - vb_at[p][e]));
            reg_wr(3'd3, 16'h0000);
        end
        use_p = 0;
        reg_wr(3'd3, 16'h0000);
        $display("[ng_lspc_tb] check lspc_timer: one shot, D5, D6 and D4 done");

        // lspc_timer_stop: dut_p, repeat every 101 pixels, stop bit set.
        phase = "lspc_timer_stop";
        use_p = 1;
        te_at[1].delete();
        reg_wr(3'd7, 16'h0001);
        reg_wr(3'd4, 16'h0000);
        reg_wr(3'd3, 16'h00A0);                      // D7, D5
        reg_wr(3'd5, 16'd100);
        wait_frame_start(1); wait_frame_start(1);
        begin
            int n_in = 0, n_long = 0;
            for (int e = 0; e < te_at[1].size(); e++) begin
                int ln;
                ln = exp_line(1, te_at[1][e] - 1);  // the line of the enable that hit 0
                if (ln < 'hC8 + 16 || ln >= 'h1F0) n_in++;
                if (e > 0 && te_at[1][e] - te_at[1][e-1] != 101) n_long++;
            end
            check(n_in == 0, "lspc_timer_stop", $sformatf("%0d events in the stopped lines", n_in));
            // The last 16 lines and the next frame's first 16 are one run of 32 lines.
            check(n_long >= 1 && n_long <= 3, "lspc_timer_stop",
                  $sformatf("%0d long periods around the stopped lines", n_long));
            $display("[ng_lspc_tb] check lspc_timer_stop: %0d events, none in the 32 stopped lines",
                     te_at[1].size());
        end
        reg_wr(3'd3, 16'h0000); reg_wr(3'd7, 16'h0000);
        use_p = 0;

        // lspc_auto_anim on dut_n.
        phase = "lspc_auto_anim";
        reg_wr(3'd3, 16'h0000);                      // speed 0: every frame
        wait_anim();
        aa0 = aa_n;
        for (int f = 1; f <= 3; f++) begin
            wait_anim(); #10;
            check(aa_n == 3'(aa0 + f), "lspc_auto_anim", $sformatf("speed 0, frame %0d: %0d", f, aa_n));
        end
        reg_wr(3'd3, 16'h0200);                      // speed 2: every 3 frames, from the next reload
        wait_anim(); #10;                    // this reload takes the new speed
        aa0 = aa_n;
        for (int f = 1; f <= 6; f++) begin
            wait_anim(); #10;
            check(aa_n == 3'(aa0 + f / 3), "lspc_auto_anim", $sformatf("speed 2, frame %0d: %0d", f, aa_n));
        end
        reg_wr(3'd3, 16'h0208);                      // off for the tiles; the counter goes on
        aa0 = aa_n;
        for (int f = 1; f <= 6; f++) begin
            wait_anim(); #10;
            check(aa_n == 3'(aa0 + f / 3) && ao_n, "lspc_auto_anim", $sformatf("D3 set, frame %0d: %0d", f, aa_n));
        end
        $display("[ng_lspc_tb] check lspc_auto_anim done");

        if (failures != 0) $fatal(1, "[ng_lspc_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_lspc_tb] PASS: lspc_reset, lspc_raster, lspc_vblank, lspc_mode_read, lspc_vram, lspc_timer, lspc_timer_stop, lspc_auto_anim");
        $finish;
    end : RUN

endmodule : ng_lspc_tb
`default_nettype wire
