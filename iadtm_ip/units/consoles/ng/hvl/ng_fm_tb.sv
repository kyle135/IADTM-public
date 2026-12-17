// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_fm. sw/ng_fm_gen.py writes a script of register
//  writes, mode changes and timer A overflows and, from its own model, the left and
//  right output of every sample; this bench plays the script and compares every sample.
//  The YM2610 clock enable runs every third master clock, as from ng_clkgen, and an FM
//  sample starts every 144 of them, as ng_ym2610's timer prescaler gives it. Named
//  checks:
//    fm_samples  every left and right output equals the reference: every algorithm and
//                feedback level, envelope rates with every key scale, SSG-EG in all
//                eight modes, the LFO at every rate, AMS and PMS, multi-frequency and
//                CSM, the shared frequency latches, detune and multiple at their ends,
//                and random register traffic
//    fm_tick     one sample every 144 YM2610 clocks (432 master clocks)
//    fm_writes   every write for a sample lands before that sample starts
//  +WRITES=<hex> and +EXPECT=<hex> run another script and reference (make fm_ref_check
//  gives ymfm's output). Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_fm_tb;

    localparam int MAX_WRITES  = 1 << 15;
    localparam int MAX_SAMPLES = 1 << 18;
    localparam int SAMPLE_CE   = 144;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        sample = 1'b0;
    logic        wr = 1'b0;
    logic        port = 1'b0;
    logic [ 7:0] adr = 8'd0, wdat = 8'd0;
    logic [ 1:0] mode = 2'd0;
    logic        csm = 1'b0;
    logic        tick;
    logic signed [17:0] l, r;

    always #20.69 clk = ~clk;

    ng_fm dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_sample ( sample ),
        .i_wr ( wr ), .i_port ( port ), .i_adr ( adr ), .i_dat ( wdat ),
        .i_mode ( mode ), .i_csm ( csm ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    logic [43:0] writes [0:MAX_WRITES-1];       // TTTTTTPRRDD
    logic [39:0] expect_s [0:MAX_SAMPLES-1];    // left, right
    int          n_writes, n_samples;
    int          failures = 0;
    int          ph = 0, pre = 0;
    int          clk_n = 0;
    int          n_strobe = 0;
    int          wi = 0;
    logic        csm_next = 1'b0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_fm_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // The clock enable and the sample strobe, with a CSM overflow when one is due.
    always @(negedge clk) begin : STROBES
        logic ce;
        ce = rst_n && (ph == 0);
        ph = (ph == 2) ? 0 : ph + 1;
        sample = ce && (pre == SAMPLE_CE - 1);
        csm = sample && csm_next;
        if (sample) begin
            check(wi >= n_writes || int'(writes[wi][43:20]) > n_strobe, "fm_writes",
                  $sformatf("sample %0d starts with its writes pending", n_strobe));
            csm_next = 1'b0;
            n_strobe++;
        end
        if (ce) pre = (pre == SAMPLE_CE - 1) ? 0 : pre + 1;
    end : STROBES

    always @(posedge clk) clk_n++;

    // Apply every event for sample t, a write per master clock, before that sample.
    task automatic apply_writes(input int t);
        while (wi < n_writes && int'(writes[wi][43:20]) == t) begin
            case (writes[wi][19:16])
                4'd2: mode = writes[wi][7:6];
                4'd3: csm_next = 1'b1;
                default: begin
                    @(negedge clk);
                    wr = 1; port = writes[wi][16]; adr = writes[wi][15:8]; wdat = writes[wi][7:0];
                    @(negedge clk);
                    wr = 0;
                end
            endcase
            wi++;
        end
    endtask

    initial begin : RUN
        int t, last_tick, bad = 0;
        logic signed [17:0] wl, wrr;
        string f_writes = "sw/out/ng_fm_writes.hex";
        string f_expect = "sw/out/ng_fm_expect.hex";
        void'($value$plusargs("WRITES=%s", f_writes));
        void'($value$plusargs("EXPECT=%s", f_expect));
        for (int i = 0; i < MAX_WRITES; i++) writes[i] = '1;
        for (int i = 0; i < MAX_SAMPLES; i++) expect_s[i] = '1;
        $readmemh(f_writes, writes);
        $readmemh(f_expect, expect_s);
        n_writes = 0;
        while (n_writes < MAX_WRITES && writes[n_writes] !== '1) n_writes++;
        n_samples = 0;
        while (n_samples < MAX_SAMPLES && expect_s[n_samples] !== '1) n_samples++;
        $display("[ng_fm_tb] %0d events, %0d samples", n_writes, n_samples);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        apply_writes(0);
        last_tick = -1;
        t = 0;
        while (t < n_samples) begin
            @(posedge clk);
            #1;
            if (tick) begin
                if (last_tick >= 0)
                    check(clk_n - last_tick == 3 * SAMPLE_CE, "fm_tick",
                          $sformatf("samples %0d master clocks apart", clk_n - last_tick));
                last_tick = clk_n;
                wl  = expect_s[t][37:20];
                wrr = expect_s[t][17:0];
                if (l !== wl || r !== wrr) begin
                    bad++;
                    if (bad <= 10) check(0, "fm_samples",
                        $sformatf("sample %0d: %0d / %0d, want %0d / %0d", t, l, r, wl, wrr));
                end
                t++;
                apply_writes(t);
            end
        end
        $display("[ng_fm_tb] check fm_samples: %0d samples, %0d differ", n_samples, bad);
        $display("[ng_fm_tb] check fm_writes: %0d events applied", wi);
        if (failures != 0) $fatal(1, "[ng_fm_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_fm_tb] PASS: fm_samples, fm_tick, fm_writes");
        $finish;
    end : RUN

endmodule : ng_fm_tb
`default_nettype wire
