// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md, Gate 8 (sound): the 68000 runs sw/md_gate8.s (+ROM=<hex> for
//  another image) and the Z80 the driver sw/md_gate8_z80.asm. The bench listens at md's
//  sound output. Named checks:
//    g8_pass_pc  the CPU fetches PASS_PC after test 7, tests 1-7 in order, no failure
//                reported
//    g8_silence  with everything off, every sample is the YM2612's +504 offset
//    g8_psg      PSG tone 1 at N = 254: 120.95 samples a period, from +504 to +504 and
//                2,800, the same on both sides
//    g8_dac      the DAC's 64 samples come out in order at their exact levels, each for 8
//                FM samples (7-9: the Z80 polls the timer; the last until the DAC goes
//                off, at most 12), on both sides
//    g8_fm       the FM tone repeats exactly every 128 samples between -5,020 and +5,860
//                on the left, with +504 on the right
//    g8_all      with all three on: the FM's left still repeats, its right is the DAC
//    g8_reset    with the YM2612 in reset the PSG tone goes on, from 0 to 2,800
//    g8_mix      every sample of the run is the YM2612's output plus the PSG's average
//                over the last 1,008 clocks, added up by the bench
//    g8_rate     a sample every 1,008 clocks, with one new FM sample in each except around
//                the YM2612's reset
//    g8_busy     the Z80 never writes YM2612 data while the chip is busy, and waits for
//                it at least 60 times
//  Failures accumulate; a nonzero count ends with $fatal. +RAW=<file> writes the
//  output as raw samples (16-bit little-endian stereo, 53,267 Hz).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate8_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC    = 'h000200;
    localparam int BENCH_TEST = 'hBFFFF0;
    localparam int BENCH_FAIL = 'hBFFFF4;
    localparam int BENCH_SHOT = 'hBFFFF8;
    localparam int LAST_TEST  = 8;
    localparam int MAX_CLOCKS = 30000000;
    localparam int SAMPLE     = 1008;           // Master clocks per sample
    localparam int REC        = 880;            // Samples recorded from each shot
    localparam int OFFSET     = 504;            // The YM2612's silence

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic [15:1] dev_adr;
    logic        as_n, rd_wr_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic        snd_tick;
    logic signed [15:0] snd_l, snd_r;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     (            ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( 1'b1       ),
        .o_dev_sel     (            ), .o_dev_rd      (           ), .o_dev_wr (        ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      (           ), .o_dev_dat (       ),
        .i_dev_ready   ( 1'b1       ),
        .i_time_dat    ( stub_dat(R_TIME, dev_adr) ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd (   ),
        .o_pix_ce      (            ), .o_hsync_n     (           ), .o_vsync_n (       ),
        .o_de          (            ), .o_h40         (           ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_psg_wr      (            ), .o_psg_dat     (           ),
        .o_snd_tick    ( snd_tick   ), .o_snd_l       ( snd_l     ), .o_snd_r ( snd_r   ),
        .i_pad1_type   ( 2'd0       ), .i_pad1        ( 12'h000   ),
        .i_pad2_type   ( 2'd0       ), .i_pad2        ( 12'h000   ), .i_th ( 3'b111 ),
        .o_mon_as_n    ( as_n       ), .o_mon_rd_wr_n ( rd_wr_n   ),
        .o_mon_uds_n   (            ), .o_mon_lds_n   (           ),
        .o_mon_adr     ( adr        ), .o_mon_fc      ( fc        ), .o_mon_dat ( dat ),
        .o_mon_dtack_n (            ), .o_mon_region  (           ),
        .o_mon_ipl_n   (            ),
        .o_halted      ( halted     )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate8.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    // Inside md
    wire signed [16:0] fm_l    = dut.w_fm_l;
    wire signed [16:0] fm_r    = dut.w_fm_r;
    wire        [13:0] psg     = dut.w_psg;
    wire               fm_tick = dut.u_md_ym2612.o_tick;
    wire               ym_rst_n = dut.w_z_rst_n;
    wire               ym_wr   = dut.w_ym_wr;
    wire        [ 1:0] ym_a    = dut.w_ym_a;
    wire        [ 7:0] ym_st   = dut.w_ym_rdat;
    wire               z_rd    = !dut.w_z_mreq_n && !dut.w_z_rd_n && (dut.w_z_adr[15:13] == 3'b010);

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int     failures = 0;
    int     test_id = 0;
    bit     passed = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_gate8_tb] FAIL %s: %s (t=%0t, test %0d)", name, msg,
                                        $time, test_id);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The mix and the sample rate, over the whole run
    //-----------------------------------------------------------------------------------
    longint acc = 0, sum = 0;
    int     pos = 0, since = -1, n_fm = 0, n_smp = 0;
    bit     in_rst = 1;                         // No FM sample since the YM2612's reset
    int     hold_l = 0, hold_r = 0;
    int     shot = 0, rec_n = REC;
    int     rec_l [REC], rec_r [REC], rec_fl [REC], rec_fr [REC];
    int     fd = 0;

    function automatic int clamp16(input longint v);
        return (v > 32767) ? 32767 : (v < -32768) ? -32768 : int'(v);
    endfunction

    always @(posedge clk) if (rst_n) begin : MIX
        if (since >= 0) since++;
        if (snd_tick) begin                     // Set by the last edge
            automatic longint p = (sum * 4161) >>> 22;
            n_smp++;
            check(int'(snd_l) == clamp16(longint'(hold_l) + p) && int'(snd_r) == clamp16(longint'(hold_r) + p), "g8_mix",
                  $sformatf("%0d / %0d, want %0d / %0d", snd_l, snd_r, clamp16(longint'(hold_l) + p), clamp16(longint'(hold_r) + p)));
            if (since >= 0) begin
                check(since == SAMPLE, "g8_rate", $sformatf("%0d clocks", since));
                check(in_rst || n_fm == 1, "g8_rate", $sformatf("%0d FM samples in a sample", n_fm));
            end
            since = 0;
            if (n_fm > 0) in_rst = 0;
            n_fm = 0;
            if (rec_n < REC) begin
                rec_l[rec_n] = int'(snd_l); rec_r[rec_n] = int'(snd_r);
                rec_fl[rec_n] = hold_l; rec_fr[rec_n] = hold_r;
                rec_n++;
                if (rec_n == REC) judge();
            end
            if (fd != 0) $fwrite(fd, "%c%c%c%c", snd_l[7:0], snd_l[15:8], snd_r[7:0], snd_r[15:8]);
        end
        if (fm_tick) n_fm++;
        if (!ym_rst_n) in_rst = 1;
        if (pos == 0) begin hold_l = int'(fm_l); hold_r = int'(fm_r); end
        acc = acc + longint'(psg);
        pos++;
        if (pos == SAMPLE) begin sum = acc; acc = 0; pos = 0; end
    end : MIX

    //-----------------------------------------------------------------------------------
    // The recorded sounds
    //-----------------------------------------------------------------------------------
    int     judged = 0;

    // Period of a square wave in hundredths of a sample, from the first to the last rise
    // through mid.
    function automatic int period100(input int mid);
        automatic int first = -1, last = -1, n = 0;
        for (int i = 1; i < REC; i++)
            if (rec_l[i-1] < mid && rec_l[i] >= mid) begin
                if (first < 0) first = i; else n++;
                last = i;
            end
        return (n == 0) ? 0 : (last - first) * 100 / n;
    endfunction

    function automatic int dac_level(input int d);
        automatic int v = 2 * (d - 128);
        v = 20 + ((v < 0) ? v - 3 : v + 4);     // Five silent channels at +4
        return (v < 0) ? -(-v * 4096 / 195) : v * 4096 / 195;
    endfunction

    task automatic judge;
        automatic int lo = 99999, hi = -99999, bad = 0, p, k, i, run;
        judged++;
        for (int j = 0; j < REC; j++) begin
            if (rec_l[j] < lo) lo = rec_l[j];
            if (rec_l[j] > hi) hi = rec_l[j];
        end
        case (shot)
            1: begin
                for (int j = 0; j < REC; j++) if (rec_l[j] != OFFSET || rec_r[j] != OFFSET) bad++;
                check(bad == 0, "g8_silence", $sformatf("%0d samples not silent (%0d to %0d)", bad, lo, hi));
                $display("[md_gate8_tb] check g8_silence: %0d samples at %0d", REC - bad, OFFSET);
            end
            2, 6: begin
                automatic int base = (shot == 2) ? OFFSET : 0;
                automatic string name = (shot == 2) ? "g8_psg" : "g8_reset";
                for (int j = 0; j < REC; j++) if (rec_l[j] != rec_r[j]) bad++;
                p = period100(base + 1400);
                check(bad == 0, name, $sformatf("%0d samples differ between the sides", bad));
                check(lo == base && hi >= base + 2799 && hi <= base + 2800, name,
                      $sformatf("from %0d to %0d", lo, hi));
                check(p >= 12075 && p <= 12115, name, $sformatf("a period of %0d / 100 samples", p));
                $display("[md_gate8_tb] check %s: %0d to %0d, %0d.%02d samples a period", name, lo,
                         hi, p / 100, p % 100);
            end
            3, 5: begin
                automatic string name = (shot == 3) ? "g8_dac" : "g8_all";
                // The FM's right side: the DAC's zero, then each value for about 8 samples.
                i = 0;
                while (i < REC && rec_fr[i] != dac_level(11)) i++;
                for (k = 0; k < 64 && i < REC; k++) begin
                    run = 0;
                    while (i < REC && rec_fr[i] == dac_level((37 * k + 11) & 255)) begin i++; run++; end
                    if (run < 7 || run > ((k == 63) ? 12 : 9)) begin
                        bad++;
                        if (bad < 4) check(0, name, $sformatf("DAC sample %0d: %0d samples at %0d, then %0d",
                                           k, run, dac_level((37 * k + 11) & 255), rec_fr[i < REC ? i : REC-1]));
                    end
                end
                check(k == 64 && bad == 0, name, $sformatf("%0d DAC samples, %0d wrong", k, bad));
                bad = 0;
                for (int j = 0; j < REC; j++) begin
                    if (shot == 3 && rec_l[j] != rec_r[j]) bad++;
                    if (shot == 5 && j >= 128 && rec_fl[j] != rec_fl[j-128]) bad++;
                end
                check(bad == 0, name, $sformatf("%0d samples wrong on the left", bad));
                $display("[md_gate8_tb] check %s: %0d DAC samples in order", name, k);
            end
            4: begin
                for (int j = 0; j < REC; j++) begin
                    if (j >= 128 && rec_l[j] != rec_l[j-128]) bad++;
                    if (rec_r[j] != OFFSET) bad++;
                end
                check(bad == 0, "g8_fm", $sformatf("%0d samples off the 128-sample period, or on the right", bad));
                check(lo == -5020 && hi == 5860, "g8_fm", $sformatf("from %0d to %0d", lo, hi));
                check(period100(OFFSET + 10) == 12800, "g8_fm", "not one wave in 128 samples");
                $display("[md_gate8_tb] check g8_fm: %0d to %0d, 128 samples a period", lo, hi);
            end
            default: check(0, "g8_pass_pc", $sformatf("shot %0d", shot));
        endcase
    endtask

    //-----------------------------------------------------------------------------------
    // The busy bit: the Z80 waits for it
    //-----------------------------------------------------------------------------------
    int     n_ym = 0, n_wait = 0;
    bit     z_rd_q = 0;

    always @(posedge clk) if (rst_n) begin : BUSY
        if (ym_wr && ym_a[0] && test_id < 7) begin
            n_ym++;
            check(!ym_st[7], "g8_busy", "YM2612 data written while busy");
        end
        if (z_rd && !z_rd_q && ym_st[7]) n_wait++;
        z_rd_q = z_rd;
    end : BUSY

    //-----------------------------------------------------------------------------------
    // 68000 bus: the bench port
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    bit          c_rd;
    logic [15:0] c_dat;

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_rd = rd_wr_n;
            end
            if (ce_68k) begin
                len++;
                c_dat = dat;
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        if (fc == 3'b111) return;
        if (!c_rd && c_adr == BENCH_TEST) begin
            check(int'(c_dat) == test_id + 1, "g8_pass_pc", $sformatf("test %0d after test %0d", c_dat, test_id));
            test_id = int'(c_dat);
        end
        if (!c_rd && c_adr == BENCH_SHOT) begin
            check(rec_n == REC, "g8_pass_pc", $sformatf("shot %0d before shot %0d ended", c_dat, shot));
            shot = int'(c_dat);
            rec_n = 0;
        end
        if (!c_rd && c_adr == BENCH_FAIL)
            check(0, "g8_pass_pc", $sformatf("the program failed test %0d", c_dat));
        if (c_rd && fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "g8_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        automatic int clocks = 0;
        automatic string raw;
        if ($value$plusargs("RAW=%s", raw)) begin
            fd = $fopen(raw, "wb");
            $display("[md_gate8_tb] writing 53,267 Hz 16-bit stereo samples to %s", raw);
        end
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (100) @(negedge clk);
        if (fd != 0) $fclose(fd);
        check(!halted, "g8_pass_pc", "the 68000 halted");
        check(passed, "g8_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d)", clocks, test_id));
        check(judged == 6, "g8_pass_pc", $sformatf("%0d of 6 sounds measured", judged));
        if (passed)
            $display("[md_gate8_tb] check g8_pass_pc: PASS_PC fetched after %0d MCLK", clocks);
        check(n_smp > 6 * REC, "g8_mix", $sformatf("only %0d samples", n_smp));
        $display("[md_gate8_tb] check g8_mix, g8_rate: %0d samples", n_smp);
        check(n_ym >= 270 && n_wait >= 60, "g8_busy", $sformatf("%0d data writes, %0d busy polls", n_ym, n_wait));
        $display("[md_gate8_tb] check g8_busy: %0d data writes, none while busy; %0d polls found it busy", n_ym, n_wait);

        if (failures != 0) $fatal(1, "[md_gate8_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate8_tb] PASS: g8_pass_pc, g8_silence, g8_psg, g8_dac, g8_fm, g8_all, g8_reset, g8_mix, g8_rate, g8_busy");
        $finish;
    end : RUN

endmodule : md_gate8_tb
`default_nettype wire
