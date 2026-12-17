// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_ssg. sw/ng_ssg_gen.py writes a script of register
//  writes and, from its own model of the SSG, the output and envelope level at every SSG
//  clock; this bench plays the script and compares every SSG clock. The bench drives
//  i_ce every third master clock, as ng_clkgen does. Named checks:
//    ssg_samples    every output sample equals the reference: tones on each channel at
//                   periods 0-4095 and every fixed level, noise at periods 0-31 alone and
//                   mixed, all 16 envelope shapes at two periods, a long envelope and a
//                   restart mid-cycle, and random period and mixer changes while counting
//    ssg_envelope   the envelope level at every SSG clock equals the reference
//    ssg_tick       one SSG clock every 4 YM2610 clocks (12 master clocks)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_ssg_tb;

    localparam int MAX_WRITES = 4096;
    localparam int MAX_TICKS  = 1 << 20;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce = 1'b0;
    logic        wr = 1'b0;
    logic [ 3:0] adr = 4'd0;
    logic [ 7:0] wdat = 8'd0;
    logic        tick;
    logic [15:0] out;
    logic [ 4:0] env;

    always #20.69 clk = ~clk;

    ng_ssg dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr ( wr ), .i_adr ( adr ), .i_dat ( wdat ),
        .o_tick ( tick ), .o_out ( out ), .o_env ( env ));

    logic [39:0] writes [0:MAX_WRITES-1];      // TTTTTTRRDD
    logic [15:0] expect_out [0:MAX_TICKS-1];
    logic [ 7:0] expect_env [0:MAX_TICKS-1];
    int          n_writes, n_ticks;
    int          failures = 0;
    int          ph = 0;
    int          clk_n = 0;                     // Master clocks, free running
    always @(posedge clk) clk_n++;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_ssg_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    always @(negedge clk) begin : CE_GEN
        ce = rst_n && (ph == 0);
        ph = (ph == 2) ? 0 : ph + 1;
    end : CE_GEN

    // Apply every write for SSG clock t, one per master clock, before that clock (at
    // most 11 master clocks after the last SSG clock).
    int wi = 0;
    task automatic apply_writes(input int t);
        while (wi < n_writes && int'(writes[wi][39:16]) == t) begin
            @(negedge clk);
            wr = 1; adr = writes[wi][11:8]; wdat = writes[wi][7:0];
            wi++;
        end
        @(negedge clk);
        wr = 0;
    endtask

    initial begin : RUN
        int t, last_tick_clk, bad_out = 0, bad_env = 0;
        for (int i = 0; i < MAX_WRITES; i++) writes[i] = '1;
        for (int i = 0; i < MAX_TICKS; i++) expect_out[i] = 16'hFFFF;   // above any sum
        $readmemh("sw/out/ng_ssg_writes.hex", writes);
        $readmemh("sw/out/ng_ssg_expect.hex", expect_out);
        $readmemh("sw/out/ng_ssg_expect_env.hex", expect_env);
        n_writes = 0;
        while (n_writes < MAX_WRITES && writes[n_writes] !== '1) n_writes++;
        n_ticks = 0;
        while (n_ticks < MAX_TICKS && expect_out[n_ticks] != 16'hFFFF) n_ticks++;
        $display("[ng_ssg_tb] %0d writes, %0d SSG clocks", n_writes, n_ticks);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        apply_writes(0);
        last_tick_clk = -1;
        t = 0;
        while (t < n_ticks) begin
            @(posedge clk);
            #1;
            if (tick) begin
                if (last_tick_clk >= 0)
                    check(clk_n - last_tick_clk == 12, "ssg_tick",
                          $sformatf("SSG clocks %0d master clocks apart", clk_n - last_tick_clk));
                last_tick_clk = clk_n;
                if (out !== expect_out[t]) begin
                    bad_out++;
                    if (bad_out <= 10) check(0, "ssg_samples",
                        $sformatf("SSG clock %0d: output %0d, want %0d", t, out, expect_out[t]));
                end
                if (env !== expect_env[t][4:0]) begin
                    bad_env++;
                    if (bad_env <= 10) check(0, "ssg_envelope",
                        $sformatf("SSG clock %0d: envelope %0d, want %0d", t, env, expect_env[t]));
                end
                t++;
                apply_writes(t);
            end
        end
        $display("[ng_ssg_tb] check ssg_samples: %0d samples, %0d differ", n_ticks, bad_out);
        $display("[ng_ssg_tb] check ssg_envelope: %0d levels, %0d differ", n_ticks, bad_env);
        if (failures != 0) $fatal(1, "[ng_ssg_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_ssg_tb] PASS: ssg_samples, ssg_envelope, ssg_tick");
        $finish;
    end : RUN

endmodule : ng_ssg_tb
`default_nettype wire
