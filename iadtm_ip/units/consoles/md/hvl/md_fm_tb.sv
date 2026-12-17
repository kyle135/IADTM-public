// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_ym2612's sound (md_fm inside it). sw/md_fm_gen.py
//  writes a script of port writes and, from its own model, every sample's left and right
//  output and the timer flags; this bench plays the script at the chip's port and compares
//  every sample. The clock enable comes every 3 master clocks (the board's 7 is +DIV=7),
//  which leaves md_fm's 236 clocks a sample and time for the writes. Named checks:
//    fm_samples  every left and right output equals the reference: six channels, every
//                algorithm and feedback level, envelopes, SSG-EG, the LFO, channel 3's
//                modes with CSM from the real timer A, the DAC with its ninth bit, the
//                9-bit limits, the address register, and random port traffic
//    fm_flags    both timer flags equal the reference at every sample
//    fm_tick     one sample every 144 clock enables
//    fm_writes   every write for a sample lands before that sample starts
//    fm_levels   the run reached both limits of the output and the silence level
//  +WRITES=<hex> and +EXPECT=<hex> run another script and reference (make fm_ref_check
//  gives ymfm's output). Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_fm_tb;

    localparam int MAX_WRITES  = 1 << 16;
    localparam int MAX_SAMPLES = 1 << 18;
    localparam int SAMPLE_CE   = 144;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce = 1'b0;
    logic        wr = 1'b0;
    logic [ 1:0] a = 2'd0;
    logic [ 7:0] wdat = 8'd0;
    logic [ 1:0] flags;
    logic        tick;
    logic signed [16:0] l, r;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md_ym2612 dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr ( wr ), .i_a ( a ), .i_dat ( wdat ), .o_dat ( ), .o_flags ( flags ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));
    /* verilator lint_on PINCONNECTEMPTY */

    logic [35:0] writes [0:MAX_WRITES-1];       // TTTTTTADD
    logic [43:0] expect_s [0:MAX_SAMPLES-1];    // left, right, flags
    int          n_writes, n_samples;
    int          failures = 0;
    int          div = 3, ph = 0;
    int          ce_n = 0;                      // Clock enables since reset
    int          wi = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_fm_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    always @(negedge clk) begin : ENABLE
        ce = rst_n && (ph == 0);
        ph = (ph >= div - 1) ? 0 : ph + 1;
        if (ce) begin
            // This enable is a sample's start: its writes must all be in.
            if (ce_n % SAMPLE_CE == SAMPLE_CE - 1)
                check(wi >= n_writes || int'(writes[wi][35:12]) > ce_n / SAMPLE_CE, "fm_writes",
                      $sformatf("sample %0d starts with its writes pending", ce_n / SAMPLE_CE));
            ce_n++;
        end
    end : ENABLE

    // Every port write for sample t, one per master clock, before that sample starts.
    task automatic apply_writes(input int t);
        while (wi < n_writes && int'(writes[wi][35:12]) == t) begin
            @(posedge clk); #1;
            wr = 1'b1; a = writes[wi][9:8]; wdat = writes[wi][7:0];
            wi++;
        end
        @(posedge clk); #1;
        wr = 1'b0;
    endtask

    initial begin : RUN
        automatic int t, last_ce, bad = 0, bad_f = 0, n_max = 0, n_min = 0, n_quiet = 0;
        logic signed [16:0] wl, wrr;
        automatic string f_writes = "sw/out/md_fm_writes.hex";
        automatic string f_expect = "sw/out/md_fm_expect.hex";
        void'($value$plusargs("WRITES=%s", f_writes));
        void'($value$plusargs("EXPECT=%s", f_expect));
        void'($value$plusargs("DIV=%d", div));
        for (int i = 0; i < MAX_WRITES; i++) writes[i] = '1;
        for (int i = 0; i < MAX_SAMPLES; i++) expect_s[i] = '1;
        $readmemh(f_writes, writes);
        $readmemh(f_expect, expect_s);
        n_writes = 0;
        while (n_writes < MAX_WRITES && writes[n_writes] !== '1) n_writes++;
        n_samples = 0;
        while (n_samples < MAX_SAMPLES && expect_s[n_samples] !== '1) n_samples++;
        $display("[md_fm_tb] %0d port writes, %0d samples, a clock enable every %0d", n_writes,
                 n_samples, div);
        check(n_samples > 1000 && n_writes > 1000, "fm_samples", "no script");
        repeat (4) @(negedge clk);
        #1 rst_n = 1'b1;
        apply_writes(0);
        last_ce = -1;
        t = 0;
        while (t < n_samples) begin
            @(posedge clk);
            #1;
            if (tick) begin
                if (last_ce >= 0)
                    check(ce_n - last_ce == SAMPLE_CE, "fm_tick",
                          $sformatf("samples %0d clock enables apart", ce_n - last_ce));
                last_ce = ce_n;
                wl  = expect_s[t][40:24];
                wrr = expect_s[t][20:4];
                if (l !== wl || r !== wrr) begin
                    bad++;
                    if (bad <= 10) check(0, "fm_samples",
                        $sformatf("sample %0d: %0d / %0d, want %0d / %0d", t, l, r, wl, wrr));
                end
                if (flags !== expect_s[t][1:0]) begin
                    bad_f++;
                    if (bad_f <= 10) check(0, "fm_flags",
                        $sformatf("sample %0d: %b, want %b", t, flags, expect_s[t][1:0]));
                end
                if (l == 17'sd32768) n_max++;
                if (l == -17'sd32768) n_min++;
                if (l == 17'sd504 && r == 17'sd504) n_quiet++;
                t++;
                apply_writes(t);
            end
        end
        check(n_max > 0 && n_min > 0 && n_quiet > 0, "fm_levels",
              $sformatf("%0d samples at 32768, %0d at -32768, %0d silent", n_max, n_min, n_quiet));
        $display("[md_fm_tb] check fm_samples: %0d samples, %0d differ", n_samples, bad);
        $display("[md_fm_tb] check fm_flags: %0d differ", bad_f);
        $display("[md_fm_tb] check fm_writes: %0d of %0d applied", wi, n_writes);
        $display("[md_fm_tb] check fm_levels: %0d samples at 32768, %0d at -32768, %0d silent",
                 n_max, n_min, n_quiet);
        if (failures != 0) $fatal(1, "[md_fm_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_fm_tb] PASS: fm_samples, fm_flags, fm_tick, fm_writes, fm_levels");
        $finish;
    end : RUN

endmodule : md_fm_tb
`default_nettype wire
