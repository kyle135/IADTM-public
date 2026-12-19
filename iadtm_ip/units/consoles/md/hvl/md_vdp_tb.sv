// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_vdp (Gate 4), driven through md_cpu_map's device
//  handshake (select level, one-MCLK read or write pulse, ready level). Named checks:
//    vdp_reset     status $3608 (V-blank: display off) out of reset, enables 0, Z80
//                  /INT high, unused ports read $FFFF
//    vdp_regs      each of the 24 registers takes its value; writes to 24-31 change
//                  none; a register write loads CD1-CD0 = 10 and A13-A0; the enables
//                  follow registers 0, 1 and 11
//    vdp_ctrl      the two-word protocol: the pending flag, cleared by a status read
//                  and by data-port reads and writes; a second word starting 10 is a
//                  second word, not a register write
//    vdp_vram      VRAM writes and reads against a bench model: increments 2, 1, $80
//                  and 0, odd addresses (swapped bytes), the wrap at $FFFF, byte
//                  writes, the 8-bit read; the whole VRAM against the model at the end
//    vdp_cram      64 colours written and read back in the 9-bit format
//    vdp_vsram     40 entries, and writes beyond 39 dropped
//    vdp_fifo      every pop at an external slot; with the FIFO kept full, pops a line
//                  of CRAM words (one slot each) and VRAM words (two) in H32 and H40,
//                  active and blanked; FULL and EMPTY status; the 68000 waits only
//                  while the FIFO is full
//    vdp_read_wait a data read after queued writes waits for the FIFO to drain and the
//                  prefetch, and returns the last write
//    vdp_h_timing  for H32 and H40: the H sequence of a line, MCLK per pixel, 3,420
//                  MCLK a line, the H-blank flag's edges and the V step's H position
//    vdp_v_timing  the V sequence of a frame (262 lines), 896,040 MCLK a frame, the
//                  V-blank flag's edges, VSYNC lines
//    vdp_slots     slots a line: 171 / 210, external 16 / 18 on active lines and
//                  166 / 204 blanked; each external slot of an active line, and each
//                  refresh slot of a blanked one, at its master clock from the V step
//    vdp_vint      one V-interrupt a frame at V = $0E0, H = $002; the Z80's /INT low
//                  for exactly one line from the same point
//    vdp_hint      register 10 = 0, 3, 150 and 255: H-interrupts at the end of lines
//                  k <= 224 with (k + 1) mod (N + 1) = 0, and none elsewhere
//    vdp_hv        the HV port against the counters; the latch (register 0 bit 1) on
//                  the HL strobe; interlace modes 1 and 2 and the odd flag
//    vdp_mode      a change of H32/H40 takes effect when H wraps to $000
//    vdp_live      the display bit and the backdrop register act at the pixel being shown,
//                  in mid-line and in the horizontal blank before a line
//    vdp_psg       a byte write to $11 (and a word write to $10) reaches the PSG port
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_vdp_tb;

    localparam int LINE_MCLK  = 3420;
    localparam int FRAME_MCLK = 262 * LINE_MCLK;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        sel = 1'b0, rw = 1'b1, rd = 1'b0, wr = 1'b0;
    logic [4:1]  adr = 4'd0;
    logic [1:0]  be = 2'b11;
    logic [15:0] wdat = 16'h0000;
    logic [15:0] rdat;
    logic        ready;
    logic        vint, hint, z_int_n, psg_wr, pix_ce, hsync_n, vsync_n, de, h40;
    logic [2:0]  ie;
    logic        vint_pend = 1'b0;
    logic        hl = 1'b0;
    logic [7:0]  psg_dat;
    logic [8:0]  hcnt, vcnt;
    logic [3:0]  r;
    logic        slot, slot_ext;

    int     failures = 0;
    longint mclk = 0;

    always #9.312 clk = ~clk;
    always @(posedge clk) mclk <= mclk + 1;

    md_vdp dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_rd_wr_n ( rw ), .i_rd ( rd ), .i_wr ( wr ), .i_adr ( adr ),
        .i_be ( be ), .i_dat ( wdat ), .o_dat ( rdat ), .o_ready ( ready ),
        .i_ce_68k ( 1'b0 ), .o_br_n ( ), .i_hold_ok ( 1'b0 ), .i_granted ( 1'b0 ),
        .o_bgack_n ( ), .o_dma_own ( ), .o_dma_rd ( ), .o_dma_adr ( ), .i_dma_ready ( 1'b0 ),
        .i_dma_dat ( 16'h0000 ),
        .o_vint ( vint ), .o_hint ( hint ), .o_ie ( ie ), .i_vint_pend ( vint_pend ),
        .i_hl ( hl ), .o_z80_int_n ( z_int_n ), .o_psg_wr ( psg_wr ), .o_psg_dat ( psg_dat ),
        .o_pix_ce ( pix_ce ), .o_hsync_n ( hsync_n ), .o_vsync_n ( vsync_n ), .o_de ( de ),
        .o_h40 ( h40 ), .o_r ( r ), .o_g ( ), .o_b ( ), .o_bd ( ), .o_hcnt ( hcnt ), .o_vcnt ( vcnt ), .o_slot ( slot ),
        .o_slot_ext ( slot_ext )
    );

    // Watchdog: the whole run takes about 25 frames.
    string phase = "start";
    always @(posedge clk)
        if (mclk > 64'd60_000_000)
            $fatal(1, "[md_vdp_tb] timeout in %s: V %h H %h, FIFO %0d, sel %0d rw %0d ready %0d",
                   phase, vcnt, hcnt, dut.r_fcnt, sel, rw, ready);

    // md_irq's V flag, for the status F bit: set by o_vint, cleared by the bench.
    always @(posedge clk) if (vint) vint_pend <= 1'b1;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_vdp_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // 68000 port: md_cpu_map's handshake
    //-----------------------------------------------------------------------------------
    longint last_wait;                          // MCLK the last access waited for ready

    task automatic cpu_wr(input int a, input logic [15:0] d, input logic [1:0] b = 2'b11);
        longint t0;
        @(negedge clk);
        sel = 1'b1; rw = 1'b0; adr = 4'(a >> 1); be = b; wdat = d;
        @(negedge clk);
        @(negedge clk);
        wr = 1'b1;
        t0 = mclk;
        if (!ready) begin
            @(negedge clk); wr = 1'b0;
            while (!ready) @(negedge clk);
        end
        else begin
            @(negedge clk); wr = 1'b0;
        end
        last_wait = mclk - t0 - 1;
        @(negedge clk);
        sel = 1'b0;
    endtask

    task automatic cpu_rd(input int a, output logic [15:0] d, input logic [1:0] b = 2'b11);
        longint t0;
        @(negedge clk);
        sel = 1'b1; rw = 1'b1; adr = 4'(a >> 1); be = b;
        @(negedge clk);
        rd = 1'b1;
        t0 = mclk;
        @(negedge clk);
        rd = 1'b0;
        while (!ready) @(negedge clk);
        last_wait = mclk - t0 - 1;
        d = rdat;
        @(negedge clk);
        sel = 1'b0;
    endtask

    task automatic set_reg(input int r, input int v);
        cpu_wr(4, 16'h8000 | 16'((r & 31) << 8) | 16'(v & 255));
    endtask

    // Command words for code CD5-CD0 and address A16-A0.
    task automatic set_cmd(input logic [5:0] code, input logic [16:0] a);
        cpu_wr(4, {code[1:0], a[13:0]});
        cpu_wr(4, {8'h00, code[5:2], 1'b0, a[16:14]});
    endtask

    task automatic status(output logic [15:0] s);
        cpu_rd(4, s);
    endtask

    task automatic wait_hv(input int v, input int h);
        while (!(vcnt == 9'(v) && hcnt == 9'(h))) @(negedge clk);
    endtask

    task automatic wait_frames(input int n);
        repeat (n) begin
            while (!(vcnt == 9'h0E0)) @(negedge clk);
            while (vcnt == 9'h0E0) @(negedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Memory models
    //-----------------------------------------------------------------------------------
    logic [15:0] vm [0:32767];
    logic [8:0]  cm [0:63];
    logic [10:0] sm [0:39];
    initial begin
        foreach (vm[i]) vm[i] = 16'h0000;
        foreach (cm[i]) cm[i] = 9'd0;
        foreach (sm[i]) sm[i] = 11'd0;
    end

    function automatic logic [15:0] vram_wr_word(input logic [16:0] a, input logic [15:0] d);
        return a[0] ? {d[7:0], d[15:8]} : d;
    endfunction

    //-----------------------------------------------------------------------------------
    // Monitors
    //-----------------------------------------------------------------------------------
    // Per-line counts, indexed by the V counter of the line (V step to V step).
    int     pops_line [0:511];
    bit     starved   [0:511];
    int     slots_line[0:511];
    int     ext_line  [0:511];
    bit     mon_on = 0;
    int     n_pop_bad = 0;
    // Slot positions, in MCLK from the V step: the external slots of an active line as
    // Genesis Plus GX tabulates them (its 352 is 358 here), and the refresh slots.
    int     act32 [16] = '{230, 510, 810, 970, 1130, 1450, 1610, 1770, 2090, 2250, 2410,
                           2730, 2890, 3050, 3350, 3370};
    int     act40 [18] = '{358, 820, 948, 1076, 1332, 1460, 1588, 1844, 1972, 2100, 2356,
                           2484, 2612, 2868, 2996, 3124, 3364, 3380};
    int     ref32 [5]  = '{430, 1290, 1930, 2570, 3210};
    int     ref40 [6]  = '{358, 1204, 1716, 2228, 2740, 3252};
    longint t_vs = 0;
    bit     mon_disp = 0, pos_on = 0;
    int     slot_bad = 0;

    function automatic bit special_slot(input int off, input bit act);
        if (act && h40)  foreach (act40[i]) if (act40[i] == off) return 1;
        if (act && !h40) foreach (act32[i]) if (act32[i] == off) return 1;
        if (!act && h40)  foreach (ref40[i]) if (ref40[i] == off) return 1;
        if (!act && !h40) foreach (ref32[i]) if (ref32[i] == off) return 1;
        return 0;
    endfunction

    always @(posedge clk) begin : SLOT_MON
        if (dut.c_pop && !slot_ext) n_pop_bad++;
        if (mon_on) begin
            if (dut.c_pop) pops_line[vcnt]++;
            if (slot_ext && dut.r_fcnt == 0) starved[vcnt] = 1;
            if (slot) slots_line[vcnt]++;
            if (slot_ext) ext_line[vcnt]++;
            // An active line's external slots are the special ones; a blanked line's
            // are the others.
            if (slot && pos_on) begin
                bit act;
                act = mon_disp && (vcnt < 9'h0E0);
                if (slot_ext != (special_slot(int'(mclk - t_vs), act) == act)) begin
                    slot_bad++;
                    if (slot_bad < 4)
                        $display("[md_vdp_tb] slot at %0d MCLK, line %h, external %0d", mclk - t_vs, vcnt, slot_ext);
                end
            end
        end
        if (dut.c_vstep) t_vs = mclk;
    end : SLOT_MON

    task automatic clear_mon();
        foreach (pops_line[i]) begin
            pops_line[i] = 0; starved[i] = 0; slots_line[i] = 0; ext_line[i] = 0;
        end
    endtask

    // FULL and EMPTY against the FIFO count, on every status read.
    task automatic check_fifo_bits(input logic [15:0] s, input int cnt_before);
        // The count may move by one between the read pulse and here; accept either.
        bit ok_e, ok_f;
        ok_e = (s[9] == (cnt_before == 0)) || (s[9] == (dut.r_fcnt == 0));
        ok_f = (s[8] == (cnt_before == 4)) || (s[8] == (dut.r_fcnt == 4));
        check(ok_e && ok_f, "vdp_fifo", $sformatf("status %h with %0d/%0d entries", s, cnt_before, dut.r_fcnt));
    endtask

    // Write CRAM (code 3) or VRAM (code 1) words as fast as the port takes them from
    // the line before line v until line v + 1 is half done, then count line v.
    task automatic fill_line(input logic [5:0] code, input int v, output int pops,
                             output bit starve, output longint max_wait);
        int pv;
        logic [16:0] a;
        pv = (v == 0) ? 9'h1FF : ((v == 9'h1E5) ? 9'h0EA : v - 1);
        set_reg(15, 2);
        set_cmd(code, 17'h00000);
        while (vcnt != 9'(pv)) @(negedge clk);
        clear_mon();
        mon_on = 1;
        max_wait = 0;
        a = 0;
        while (!(vcnt != 9'(pv) && vcnt != 9'(v))) begin
            cpu_wr(0, 16'(a) ^ 16'h5A5A);
            if (last_wait > max_wait) max_wait = last_wait;
            a += 2;
        end
        mon_on = 0;
        pops   = pops_line[v];
        starve = starved[v];
        // Let the FIFO drain before the next test.
        while (dut.r_fcnt != 0) @(negedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Timing monitors
    //-----------------------------------------------------------------------------------
    // Pixel widths, H sequence, line lengths, flag edges.
    longint t_pix_last = 0, t_vstep_last = 0, t_vint_last = 0, t_zint_fall = 0;
    int     pix_bad = 0, line_bad = 0, vstep_h_bad = 0, hb_bad = 0, vb_bad = 0;
    int     n_vint = 0, vint_bad = 0, zint_bad = 0, n_lines = 0, vsync_bad = 0;
    bit     tmon_on = 0;
    logic   hb_q, vb_q, zint_q;
    int     hint_lines [$];

    always @(posedge clk) begin : TIMING_MON
        if (tmon_on) begin
            if (pix_ce) begin
                int want;
                want = (!h40 || hcnt < 9'h1CA || hcnt > 9'h1E7) ? (h40 ? 8 : 10) : 10;
                if (t_pix_last != 0 && (mclk - t_pix_last) != want) pix_bad++;
                t_pix_last = mclk;
            end
            if (dut.c_vstep) begin
                if (t_vstep_last != 0 && (mclk - t_vstep_last) != LINE_MCLK) line_bad++;
                t_vstep_last = mclk;
                n_lines++;
                if (dut.c_h_next != (h40 ? 9'h14A : 9'h10A)) vstep_h_bad++;
            end
            if (dut.r_hb != hb_q) begin
                if (dut.r_hb && hcnt != (h40 ? 9'h166 : 9'h126)) hb_bad++;
                if (!dut.r_hb && hcnt != (h40 ? 9'h00C : 9'h00A)) hb_bad++;
            end
            if (dut.r_vb != vb_q) begin
                if (dut.r_vb && vcnt != 9'h0E0) vb_bad++;
                if (!dut.r_vb && vcnt != 9'h1FF) vb_bad++;
            end
            if (vint) begin
                n_vint++;
                if (!(vcnt == 9'h0E0 && dut.c_h_next == 9'h002)) vint_bad++;
                if (t_vint_last != 0 && (mclk - t_vint_last) != FRAME_MCLK) vint_bad++;
                t_vint_last = mclk;
            end
            if (zint_q && !z_int_n) t_zint_fall = mclk;
            if (!zint_q && z_int_n && t_zint_fall != 0 && (mclk - t_zint_fall) != LINE_MCLK) zint_bad++;
            if (!vsync_n != (vcnt >= 9'h1E5 && vcnt <= 9'h1E7)) vsync_bad++;
            if (hint) hint_lines.push_back(int'(vcnt));
        end
        hb_q   = dut.r_hb;
        vb_q   = dut.r_vb;
        zint_q = z_int_n;
    end : TIMING_MON

    // The H sequence of one line from H = 0, against a hand-built table.
    task automatic check_h_sequence(input bit mode40);
        int want [$];
        int got  [$];
        for (int h = 0; h <= (mode40 ? 'h16C : 'h127); h++) want.push_back(h);
        for (int h = (mode40 ? 'h1C9 : 'h1D2); h <= 'h1FF; h++) want.push_back(h);
        while (hcnt != 0) @(negedge clk);
        do begin
            got.push_back(int'(hcnt));
            @(posedge clk iff pix_ce);
            @(negedge clk);
        end while (hcnt != 0);
        check(got.size() == want.size(), "vdp_h_timing",
              $sformatf("%0d pixels a line, want %0d", got.size(), want.size()));
        for (int i = 0; i < want.size() && i < got.size(); i++)
            if (got[i] != want[i]) begin
                check(0, "vdp_h_timing", $sformatf("pixel %0d: H %h, want %h", i, got[i], want[i]));
                break;
            end
    endtask

    // The V sequence of one frame from V = 0.
    task automatic check_v_sequence();
        int want [$];
        int got  [$];
        for (int v = 0; v <= 'h0EA; v++) want.push_back(v);
        for (int v = 'h1E5; v <= 'h1FF; v++) want.push_back(v);
        while (vcnt != 0) @(negedge clk);
        do begin
            got.push_back(int'(vcnt));
            @(posedge clk iff dut.c_vstep);
            @(negedge clk);
        end while (vcnt != 0);
        check(got.size() == 262, "vdp_v_timing", $sformatf("%0d lines a frame", got.size()));
        for (int i = 0; i < want.size() && i < got.size(); i++)
            if (got[i] != want[i]) begin
                check(0, "vdp_v_timing", $sformatf("line %0d: V %h, want %h", i, got[i], want[i]));
                break;
            end
    endtask

    // Slots and external slots for every line of one frame.
    task automatic check_slots(input bit mode40, input bit disp);
        int tot, act, blk;
        tot = mode40 ? 210 : 171;
        act = mode40 ? 18 : 16;
        blk = mode40 ? 204 : 166;
        while (vcnt != 9'h1FF) @(negedge clk);
        while (vcnt == 9'h1FF) @(negedge clk);
        clear_mon();
        mon_disp = disp;
        slot_bad = 0;
        pos_on = 1;
        mon_on = 1;
        while (vcnt != 9'h1FF) @(negedge clk);
        mon_on = 0;
        pos_on = 0;
        check(slot_bad == 0, "vdp_slots", $sformatf("H%0d disp %0d: %0d slots misplaced",
                                                    mode40 ? 40 : 32, disp, slot_bad));
        for (int v = 0; v < 512; v++) begin
            bit is_line;
            is_line = (v <= 'h0EA) || (v >= 'h1E5 && v < 'h1FF);
            if (!is_line) continue;
            check(slots_line[v] == tot, "vdp_slots",
                  $sformatf("H%0d line %h: %0d slots, want %0d", mode40 ? 40 : 32, v, slots_line[v], tot));
            check(ext_line[v] == ((disp && v < 'hE0) ? act : blk), "vdp_slots",
                  $sformatf("H%0d disp %0d line %h: %0d external slots, want %0d", mode40 ? 40 : 32,
                            disp, v, ext_line[v], (disp && v < 'hE0) ? act : blk));
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        logic [15:0] s, d;
        logic [16:0] a;
        int          pops;
        bit          starve;
        longint      mw;
        int          hint_n [4] = '{0, 3, 150, 255};

        repeat (10) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        //--- vdp_reset ---------------------------------------------------------------
        phase = "vdp_reset";
        status(s);
        check((s & 16'hFFFB) == 16'h3608, "vdp_reset", $sformatf("status %h, want 3608 (H-blank aside)", s));
        check(ie == 3'b000, "vdp_reset", "enables not 0");
        check(z_int_n, "vdp_reset", "Z80 /INT low");
        for (int p = 'h18; p < 'h20; p += 2) begin
            cpu_rd(p, d);
            check(d == 16'hFFFF, "vdp_reset", $sformatf("port %h reads %h", p, d));
        end
        cpu_rd('h10, d);
        check(d == 16'hFFFF, "vdp_reset", $sformatf("PSG port reads %h", d));
        $display("[md_vdp_tb] check vdp_reset done");

        //--- vdp_regs ----------------------------------------------------------------
        phase = "vdp_regs";
        for (int r = 0; r < 24; r++) begin
            set_reg(r, (r * 37 + 11) & 255);
            check(dut.r_code[1:0] == 2'b10, "vdp_regs", $sformatf("register %0d: CD1-CD0 %b", r, dut.r_code[1:0]));
            check(dut.r_addr[13:0] == 14'(16'h8000 | (r << 8) | ((r * 37 + 11) & 255)), "vdp_regs",
                  $sformatf("register %0d: A13-A0 %h", r, dut.r_addr[13:0]));
            check(!dut.r_pend, "vdp_regs", "a register write left a word pending");
        end
        for (int r = 0; r < 24; r++)
            check(dut.r_reg[r] == 8'((r * 37 + 11) & 255), "vdp_regs",
                  $sformatf("register %0d holds %h", r, dut.r_reg[r]));
        for (int r = 24; r < 32; r++) set_reg(r, 8'hFF);
        for (int r = 0; r < 24; r++)
            check(dut.r_reg[r] == 8'((r * 37 + 11) & 255), "vdp_regs",
                  $sformatf("register %0d changed by a write to 24-31", r));
        for (int r = 0; r < 24; r++) set_reg(r, 0);
        set_reg(1, 8'h20); check(ie == 3'b001, "vdp_regs", $sformatf("IE0 from register 1: %b", ie));
        set_reg(0, 8'h10); check(ie == 3'b011, "vdp_regs", $sformatf("IE1 from register 0: %b", ie));
        set_reg(11, 8'h08); check(ie == 3'b111, "vdp_regs", $sformatf("IE2 from register 11: %b", ie));
        set_reg(0, 0); set_reg(1, 8'h04); set_reg(11, 0);
        check(ie == 3'b000, "vdp_regs", "enables not cleared");
        $display("[md_vdp_tb] check vdp_regs done");

        //--- vdp_ctrl ----------------------------------------------------------------
        phase = "vdp_ctrl";
        cpu_wr(4, 16'h4123);
        check(dut.r_pend && dut.r_addr[13:0] == 14'h0123 && dut.r_code[1:0] == 2'b01, "vdp_ctrl", "first word");
        status(s);
        check(!dut.r_pend, "vdp_ctrl", "a status read left the word pending");
        cpu_wr(4, 16'h4000);
        cpu_rd(6, s);                               // The mirror at $06
        check(!dut.r_pend, "vdp_ctrl", "a status read at $06 left the word pending");
        cpu_wr(4, 16'h7FFF);
        cpu_wr(4, 16'h80B3);                        // Second word, not a register write
        check(!dut.r_pend && dut.r_reg[0] == 8'h00, "vdp_ctrl", "a second word starting 10 wrote a register");
        check(dut.r_code == 6'b101101 && dut.r_addr == 17'h0FFFF, "vdp_ctrl",
              $sformatf("second word: code %b addr %h", dut.r_code, dut.r_addr));
        cpu_wr(4, 16'h4000);
        cpu_wr(0, 16'h0000);                        // Data write clears pending
        check(!dut.r_pend, "vdp_ctrl", "a data write left the word pending");
        while (dut.r_fcnt != 0) @(negedge clk);
        set_cmd(6'b000000, 17'h0);
        cpu_wr(4, 16'h4000);
        cpu_rd(0, d);                               // Data read clears pending
        check(!dut.r_pend, "vdp_ctrl", "a data read left the word pending");
        vm[0] = 16'h0000;                           // The data write above wrote 0 at $0000
        $display("[md_vdp_tb] check vdp_ctrl done");

        //--- vdp_vram ----------------------------------------------------------------
        phase = "vdp_vram";
        set_reg(1, 8'h04);                          // Display off: every slot free
        set_reg(15, 2);
        set_cmd(6'b000001, 17'h01000);
        for (int i = 0; i < 256; i++) begin
            cpu_wr(0, 16'(i * 16'h0101 ^ 16'hA55A));
            vm[('h1000 >> 1) + i] = 16'(i * 16'h0101 ^ 16'hA55A);
        end
        set_cmd(6'b000000, 17'h01000);
        for (int i = 0; i < 256; i++) begin
            cpu_rd(0, d);
            check(d == vm[('h1000 >> 1) + i], "vdp_vram", $sformatf("word %0d: %h, want %h", i, d, vm[('h1000 >> 1) + i]));
        end
        // Odd addresses: the word at the even address, bytes swapped; increment 1.
        set_reg(15, 1);
        set_cmd(6'b000001, 17'h02001);
        cpu_wr(0, 16'h1234); vm['h2000 >> 1] = 16'h3412;     // at $2001
        cpu_wr(0, 16'h5678); vm['h2002 >> 1] = 16'h5678;     // at $2002
        cpu_wr(0, 16'h9ABC); vm['h2002 >> 1] = 16'hBC9A;     // at $2003
        // Increment $80 (a column), and 0 (no step).
        set_reg(15, 8'h80);
        set_cmd(6'b000001, 17'h03000);
        for (int i = 0; i < 4; i++) begin cpu_wr(0, 16'hC000 + 16'(i)); vm[('h3000 + 'h80 * i) >> 1] = 16'hC000 + 16'(i); end
        set_reg(15, 0);
        set_cmd(6'b000001, 17'h04000);
        cpu_wr(0, 16'h1111); cpu_wr(0, 16'h2222); vm['h4000 >> 1] = 16'h2222;
        // The wrap at $FFFF.
        set_reg(15, 2);
        set_cmd(6'b000001, 17'h0FFFE);
        cpu_wr(0, 16'hEEEE); vm['h7FFF] = 16'hEEEE;
        cpu_wr(0, 16'hDDDD); vm[0] = 16'hDDDD;
        // Byte writes go on both halves.
        set_cmd(6'b000001, 17'h05000);
        cpu_wr(0, 16'hAB00, 2'b10); vm['h5000 >> 1] = 16'hABAB;
        cpu_wr(1, 16'h00CD, 2'b01); vm['h5002 >> 1] = 16'hCDCD;
        // Read back.
        set_reg(15, 1);
        set_cmd(6'b000000, 17'h02000);
        cpu_rd(0, d); check(d == 16'h3412, "vdp_vram", $sformatf("odd write: %h", d));
        cpu_rd(0, d); check(d == 16'h3412, "vdp_vram", $sformatf("read at $2001 ignores A0: %h", d));
        cpu_rd(0, d); check(d == 16'hBC9A, "vdp_vram", $sformatf("$2002: %h", d));
        set_reg(15, 8'h80);
        set_cmd(6'b000000, 17'h03000);
        for (int i = 0; i < 4; i++) begin
            cpu_rd(0, d); check(d == 16'hC000 + 16'(i), "vdp_vram", $sformatf("column %0d: %h", i, d));
        end
        set_reg(15, 0);
        set_cmd(6'b000000, 17'h04000);
        cpu_rd(0, d); cpu_rd(0, d); check(d == 16'h2222, "vdp_vram", $sformatf("increment 0: %h", d));
        set_reg(15, 2);
        set_cmd(6'b000000, 17'h0FFFE);
        cpu_rd(0, d); check(d == 16'hEEEE, "vdp_vram", $sformatf("$FFFE: %h", d));
        cpu_rd(0, d); check(d == 16'hDDDD, "vdp_vram", $sformatf("wrap to $0000: %h", d));
        set_cmd(6'b000000, 17'h05000);
        cpu_rd(0, d); check(d == 16'hABAB, "vdp_vram", $sformatf("byte write, even: %h", d));
        cpu_rd(0, d); check(d == 16'hCDCD, "vdp_vram", $sformatf("byte write, odd: %h", d));
        // The 8-bit read (code 1100): the byte at A0 ^ 1 in D7-D0.
        set_reg(15, 1);
        set_cmd(6'b001100, 17'h01000);
        cpu_rd(0, d); check(d == {8'h00, vm['h800][7:0]}, "vdp_vram", $sformatf("8-bit read at $1000: %h", d));
        cpu_rd(0, d); check(d == {8'h00, vm['h800][15:8]}, "vdp_vram", $sformatf("8-bit read at $1001: %h", d));
        // A random pass with increment 2.
        for (int k = 0; k < 200; k++) begin
            a = 17'($urandom_range(0, 'hFFFF));
            set_cmd(6'b000001, a);
            d = 16'($urandom);
            cpu_wr(0, d);
            vm[a[15:1]] = vram_wr_word(a, d);
        end
        while (dut.r_fcnt != 0) @(negedge clk);
        repeat (4) @(negedge clk);
        begin
            int bad = 0;
            for (int i = 0; i < 32768; i++)
                if (dut.u_vram.mem[i] !== vm[i]) begin
                    bad++;
                    if (bad < 4) check(0, "vdp_vram", $sformatf("VRAM word %h: %h, model %h", i * 2, dut.u_vram.mem[i], vm[i]));
                end
            check(bad == 0, "vdp_vram", $sformatf("%0d VRAM words differ from the model", bad));
        end
        $display("[md_vdp_tb] check vdp_vram done");

        //--- vdp_cram ----------------------------------------------------------------
        phase = "vdp_cram";
        set_reg(15, 2);
        set_cmd(6'b000011, 17'h0);
        for (int i = 0; i < 64; i++) begin
            d = 16'($urandom);
            cpu_wr(0, d);
            cm[i] = {d[11:9], d[7:5], d[3:1]};
        end
        set_cmd(6'b001000, 17'h0);
        for (int i = 0; i < 64; i++) begin
            cpu_rd(0, d);
            check(d == {4'd0, cm[i][8:6], 1'b0, cm[i][5:3], 1'b0, cm[i][2:0], 1'b0}, "vdp_cram",
                  $sformatf("colour %0d: %h, stored %h", i, d, cm[i]));
            check(dut.r_cram[i] == cm[i], "vdp_cram", $sformatf("colour %0d holds %h", i, dut.r_cram[i]));
        end
        $display("[md_vdp_tb] check vdp_cram done");

        //--- vdp_vsram ---------------------------------------------------------------
        phase = "vdp_vsram";
        set_cmd(6'b000101, 17'h0);
        for (int i = 0; i < 64; i++) begin
            d = 16'($urandom);
            cpu_wr(0, d);
            if (i < 40) sm[i] = d[10:0];
        end
        set_cmd(6'b000100, 17'h0);
        for (int i = 0; i < 64; i++) begin
            cpu_rd(0, d);
            check(d == ((i < 40) ? {5'd0, sm[i]} : 16'h0000), "vdp_vsram", $sformatf("entry %0d: %h", i, d));
        end
        for (int i = 0; i < 40; i++)
            check(dut.r_vsram[i] == sm[i], "vdp_vsram", $sformatf("entry %0d holds %h", i, dut.r_vsram[i]));
        $display("[md_vdp_tb] check vdp_vsram done");

        //--- vdp_fifo ----------------------------------------------------------------
        phase = "vdp_fifo";
        // Kept full, the FIFO drains one CRAM word or half a VRAM word a slot.
        begin
            int want;
            for (int m = 0; m < 2; m++) begin
                set_reg(12, m ? 8'h81 : 8'h00);
                set_reg(1, 8'h44);                  // Display on
                wait_frames(1);
                fill_line(6'b000011, 'h20, pops, starve, mw);
                want = m ? 18 : 16;
                check(!starve && pops == want, "vdp_fifo",
                      $sformatf("H%0d active line, CRAM: %0d pops (starved %0d), want %0d", m ? 40 : 32, pops, starve, want));
                $display("[md_vdp_tb] H%0d active CRAM: %0d words a line; longest 68000 wait %0d MCLK", m ? 40 : 32, pops, mw);
                fill_line(6'b000001, 'h21, pops, starve, mw);
                check(!starve && pops == want / 2, "vdp_fifo",
                      $sformatf("H%0d active line, VRAM: %0d pops, want %0d", m ? 40 : 32, pops, want / 2));
                $display("[md_vdp_tb] H%0d active VRAM: %0d words a line; longest 68000 wait %0d MCLK", m ? 40 : 32, pops, mw);
                fill_line(6'b000011, 'hE4, pops, starve, mw);
                want = m ? 204 : 166;
                check(!starve && pops == want, "vdp_fifo",
                      $sformatf("H%0d blanked line, CRAM: %0d pops (starved %0d), want %0d", m ? 40 : 32, pops, starve, want));
                $display("[md_vdp_tb] H%0d blanked CRAM: %0d words a line", m ? 40 : 32, pops);
                fill_line(6'b000001, 'hE5, pops, starve, mw);
                check(!starve && (pops == want / 2 || pops == want / 2 + 1), "vdp_fifo",
                      $sformatf("H%0d blanked line, VRAM: %0d pops, want %0d or %0d", m ? 40 : 32, pops, want / 2, want / 2 + 1));
                $display("[md_vdp_tb] H%0d blanked VRAM: %0d words a line", m ? 40 : 32, pops);
            end
            check(n_pop_bad == 0, "vdp_fifo", $sformatf("%0d pops outside external slots", n_pop_bad));
            // FULL and EMPTY: four quick writes on an active line, status between.
            set_reg(15, 2);
            set_cmd(6'b000001, 17'h08000);
            wait_hv('h30, 0);
            for (int i = 0; i < 6; i++) begin
                int c;
                cpu_wr(0, 16'h1000 + 16'(i));
                vm[('h8000 >> 1) + i] = 16'h1000 + 16'(i);
                c = dut.r_fcnt;
                status(s);
                check_fifo_bits(s, c);
                if (i >= 4) check(s[8] || dut.r_fcnt < 4, "vdp_fifo", "FULL not seen with 4 entries");
            end
            while (dut.r_fcnt != 0) @(negedge clk);
            status(s);
            check(s[9] && !s[8], "vdp_fifo", $sformatf("drained: status %h", s));
            // The 68000 waits only while the FIFO is full.
            cpu_wr(0, 16'h7777);
            vm[('h8000 >> 1) + 6] = 16'h7777;
            check(last_wait == 0, "vdp_fifo", $sformatf("a write into an empty FIFO waited %0d MCLK", last_wait));
        end
        $display("[md_vdp_tb] check vdp_fifo done");

        //--- vdp_read_wait -----------------------------------------------------------
        phase = "vdp_read_wait";
        set_reg(12, 8'h81);
        wait_hv('h40, 0);
        set_cmd(6'b000001, 17'h09000);
        for (int i = 0; i < 4; i++) begin cpu_wr(0, 16'hB000 + 16'(i)); vm[('h9000 >> 1) + i] = 16'hB000 + 16'(i); end
        set_cmd(6'b000000, 17'h09006);
        cpu_rd(0, d);
        check(d == 16'hB003, "vdp_read_wait", $sformatf("read after queued writes: %h", d));
        check(last_wait > 100, "vdp_read_wait", $sformatf("the read waited only %0d MCLK on an active line", last_wait));
        $display("[md_vdp_tb] check vdp_read_wait: waited %0d MCLK for 4 VRAM writes and the prefetch", last_wait);

        //--- timing, H32 then H40 ----------------------------------------------------
        phase = "timing";
        for (int m = 0; m < 2; m++) begin
            set_reg(12, m ? 8'h81 : 8'h00);
            set_reg(1, 8'h44);
            wait_frames(1);
            t_pix_last = 0; t_vstep_last = 0; t_vint_last = 0; t_zint_fall = 0;
            pix_bad = 0; line_bad = 0; vstep_h_bad = 0; hb_bad = 0; vb_bad = 0;
            n_vint = 0; vint_bad = 0; zint_bad = 0; n_lines = 0; vsync_bad = 0;
            tmon_on = 1;
            check_h_sequence(m);
            check_v_sequence();
            check_slots(m, 1);
            wait_frames(1);
            tmon_on = 0;
            check(pix_bad == 0, "vdp_h_timing", $sformatf("H%0d: %0d pixels of the wrong width", m ? 40 : 32, pix_bad));
            check(line_bad == 0, "vdp_h_timing", $sformatf("H%0d: %0d lines not 3420 MCLK", m ? 40 : 32, line_bad));
            check(vstep_h_bad == 0, "vdp_h_timing", $sformatf("H%0d: %0d V steps at the wrong H", m ? 40 : 32, vstep_h_bad));
            check(hb_bad == 0, "vdp_h_timing", $sformatf("H%0d: %0d H-blank edges misplaced", m ? 40 : 32, hb_bad));
            check(vb_bad == 0, "vdp_v_timing", $sformatf("H%0d: %0d V-blank edges misplaced", m ? 40 : 32, vb_bad));
            check(vsync_bad == 0, "vdp_v_timing", $sformatf("H%0d: VSYNC wrong at %0d clocks", m ? 40 : 32, vsync_bad));
            check(n_vint >= 2 && vint_bad == 0, "vdp_vint",
                  $sformatf("H%0d: %0d V-interrupts, %0d misplaced or not a frame apart", m ? 40 : 32, n_vint, vint_bad));
            check(zint_bad == 0 && t_zint_fall != 0, "vdp_vint", $sformatf("H%0d: Z80 /INT not one line", m ? 40 : 32));
            $display("[md_vdp_tb] H%0d: %0d lines of 3420 MCLK, %0d pixels a line, %0d V-interrupts %0d MCLK apart",
                     m ? 40 : 32, n_lines, m ? 420 : 342, n_vint, FRAME_MCLK);
            // Display disabled: every line blanked.
            set_reg(1, 8'h04);
            check_slots(m, 0);
            status(s);
            check(s[3], "vdp_v_timing", "V-blank status clear with the display disabled");
        end
        $display("[md_vdp_tb] check vdp_h_timing done");
        $display("[md_vdp_tb] check vdp_v_timing done");
        $display("[md_vdp_tb] check vdp_slots done");
        $display("[md_vdp_tb] check vdp_vint done");

        //--- vdp_hint ----------------------------------------------------------------
        phase = "vdp_hint";
        set_reg(1, 8'h44);
        foreach (hint_n[k]) begin
            int want [$];
            want.delete();
            set_reg(10, hint_n[k]);
            wait_frames(1);
            while (vcnt != 9'h1FF) @(negedge clk);
            while (vcnt == 9'h1FF) @(negedge clk);   // Reloaded: line 0 starts
            hint_lines.delete();
            tmon_on = 1;
            while (vcnt != 9'h1FF) @(negedge clk);
            tmon_on = 0;
            for (int ln = 0; ln <= 224; ln++) if (((ln + 1) % (hint_n[k] + 1)) == 0) want.push_back(ln);
            check(hint_lines.size() == want.size(), "vdp_hint",
                  $sformatf("N=%0d: %0d H-interrupts a frame, want %0d", hint_n[k], hint_lines.size(), want.size()));
            for (int i = 0; i < want.size() && i < hint_lines.size(); i++)
                if (hint_lines[i] != want[i]) begin
                    check(0, "vdp_hint", $sformatf("N=%0d: interrupt %0d after line %0d, want %0d", hint_n[k], i, hint_lines[i], want[i]));
                    break;
                end
            $display("[md_vdp_tb] check vdp_hint: N=%0d: %0d H-interrupts a frame", hint_n[k], hint_lines.size());
        end

        //--- vdp_hv ------------------------------------------------------------------
        phase = "vdp_hv";
        set_reg(12, 8'h81);
        for (int i = 0; i < 50; i++) begin
            logic [15:0] want;
            repeat ($urandom_range(1, 5000)) @(negedge clk);
            @(negedge clk);
            sel = 1'b1; rw = 1'b1; adr = 4'(('h08 + 2 * (i % 4)) >> 1); be = 2'b11;
            #1 want = {vcnt[7:0], hcnt[8:1]};
            check(rdat == want, "vdp_hv", $sformatf("HV %h, counters say %h", rdat, want));
            @(negedge clk); sel = 1'b0;
        end
        // The latch.
        set_reg(0, 8'h02);
        wait_hv('h50, 'h40);
        @(negedge clk); hl = 1'b1;
        #1 begin logic [15:0] l; l = {vcnt[7:0], hcnt[8:1]};
        @(negedge clk); hl = 1'b0;
        repeat (3000) @(negedge clk);
        cpu_rd(8, d);
        check(d == l, "vdp_hv", $sformatf("latched HV %h, want %h", d, l)); end
        set_reg(0, 8'h00);
        cpu_rd(8, d);
        check(d[15:8] == vcnt[7:0], "vdp_hv", "HV still latched with the bit clear");
        // Interlace mode 1: {V7-V1, V8}; the odd flag toggles each frame.
        set_reg(12, 8'h83);
        begin
            bit o0;
            wait_frames(1);
            status(s); o0 = s[4];
            wait_frames(1);
            status(s); check(s[4] == !o0, "vdp_hv", "odd flag did not toggle (mode 1)");
            wait_hv('h1E6, 0);
            cpu_rd(8, d);
            check(d[15:8] == 8'hE7, "vdp_hv", $sformatf("mode 1 V at $1E6: %h, want E7", d[15:8]));
        end
        // Interlace mode 2: {V6-V0, odd}.
        set_reg(12, 8'h87);
        wait_hv('h10, 0);
        status(s);
        cpu_rd(8, d);
        check(d[15:8] == {7'h10, s[4]}, "vdp_hv", $sformatf("mode 2 V at $010: %h (odd %0d)", d[15:8], s[4]));
        set_reg(12, 8'h81);
        wait_frames(1);
        status(s);
        check(!s[4], "vdp_hv", "odd flag set without interlace");
        $display("[md_vdp_tb] check vdp_hv done");

        //--- vdp_mode ----------------------------------------------------------------
        phase = "vdp_mode";
        set_reg(12, 8'h00);
        while (h40) @(negedge clk);
        wait_hv('h20, 'h080);
        set_reg(12, 8'h81);
        check(!h40, "vdp_mode", "H40 took effect mid-line");
        while (hcnt != 0) @(negedge clk);
        check(h40, "vdp_mode", "H40 not in effect at H = 0");
        $display("[md_vdp_tb] check vdp_mode done");

        //--- vdp_live ----------------------------------------------------------------
        phase = "vdp_live";
        wait_hv('hE4, 0);
        // Every pattern nibble is 1 and every name entry $1111, so a plane pixel is
        // colour 1 wherever the display is on.
        for (int i = 0; i < 32768; i++) begin dut.u_vram.mem[i] = 16'h1111; vm[i] = 16'h1111; end
        set_reg(15, 2); set_reg(0, 8'h04); set_reg(12, 8'h81); set_reg(11, 0); set_reg(7, 2);
        set_cmd(6'b000011, 17'h2);
        cpu_wr(0, 16'h0222); cpu_wr(0, 16'h0444); cpu_wr(0, 16'h0666);
        set_reg(1, 8'h44);
        begin
            logic [3:0] seen [6][320];          // Red of lines $40-$45
            automatic int x = 0, bad = 0;
            wait_frames(1);
            fork
                begin
                    wait_hv('h40, 'h050); set_reg(1, 8'h04);
                    wait_hv('h41, 'h050); set_reg(7, 3);
                    wait_hv('h42, 'h050); set_reg(1, 8'h44);
                    wait_hv('h44, 'h168); set_reg(1, 8'h04);
                    wait_hv('h45, 'h168); set_reg(1, 8'h44);
                end
                begin
                    for (int l = 0; l < 6; l++) begin
                        while (!(vcnt == 9'h40 + 9'(l) && de && pix_ce)) @(negedge clk);
                        for (x = 0; x < 320; x++) begin
                            seen[l][x] = r;
                            do @(negedge clk); while (!pix_ce);
                        end
                    end
                end
            join
            for (int l = 0; l < 6; l++) begin
                automatic int from = (l == 0 || l == 3) ? 2 : (l == 1) ? 4 : (l == 2 || l == 4) ? 6 : 2;
                automatic int to   = (l == 0) ? 4 : (l == 1) ? 6 : (l == 2) ? 2 : from;
                automatic int at = 0;
                if (l == 4) begin from = 6; to = 6; end
                while (at < 320 && int'(seen[l][at]) == from) at++;
                for (x = at; x < 320; x++) if (int'(seen[l][x]) != to) bad++;
                if (from == to) check(at == 320, "vdp_live", $sformatf("line $%h: colour %0d at pixel %0d, want %0d", 'h40 + l, seen[l][at % 320], at, from));
                else            check(at > 'h50 && at < 'h60 && bad == 0, "vdp_live",
                                      $sformatf("line $%h: changes at pixel %0d, %0d wrong after", 'h40 + l, at, bad));
            end
        end
        $display("[md_vdp_tb] check vdp_live done");

        //--- vdp_psg -----------------------------------------------------------------
        phase = "vdp_psg";
        begin
            int n = 0;
            logic [7:0] got [$];
            fork
                begin
                    cpu_wr('h11, 16'h009F, 2'b01);
                    cpu_wr('h10, 16'h55BF);
                    cpu_wr('h10, 16'h2200, 2'b10);  // Even byte only: not the PSG
                end
                begin
                    repeat (40) begin @(posedge clk); if (psg_wr) got.push_back(psg_dat); end
                end
            join
            check(got.size() == 2 && got[0] == 8'h9F && got[1] == 8'hBF, "vdp_psg",
                  $sformatf("%0d PSG writes", got.size()));
        end
        $display("[md_vdp_tb] check vdp_psg done");

        if (failures != 0) $fatal(1, "[md_vdp_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_vdp_tb] PASS: vdp_reset, vdp_regs, vdp_ctrl, vdp_vram, vdp_cram, vdp_vsram, vdp_fifo, vdp_read_wait, vdp_h_timing, vdp_v_timing, vdp_slots, vdp_vint, vdp_hint, vdp_hv, vdp_mode, vdp_live, vdp_psg");
        $finish;
    end : RUN

endmodule : md_vdp_tb
`default_nettype wire
