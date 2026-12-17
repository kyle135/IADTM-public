// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_snd_mix. sw/ng_snd_mix_gen.py writes a list of source
//  events, one per master clock that has one, and from its own model the left and right
//  outputs of every FM sample; this bench drives the events and compares every sample.
//  Named checks:
//    mix_samples  every left and right output equals the reference: silence, each
//                 source alone, ng's timing with the FM tick after and in the same
//                 clock as an SSG tick, the blocks' full ranges, both clamps on both
//                 sides, windows of 0 to 80 SSG ticks at random gaps, and a window that
//                 saturates the SSG sum
//    mix_tick     o_tick one clock after each FM tick and at no other time; the
//                 outputs hold between ticks
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_snd_mix_tb;

    localparam int MAX_EVENTS  = 1 << 19;
    localparam int MAX_SAMPLES = 1 << 14;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ssg_tick = 1'b0, fm_tick = 1'b0;
    logic [15:0] ssg = '0;
    logic signed [18:0] al = '0, ar = '0;
    logic signed [15:0] bl = '0, br = '0;
    logic signed [17:0] fl = '0, fr = '0;
    logic        tick;
    logic signed [15:0] l, r;

    always #20.69 clk = ~clk;

    ng_snd_mix dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_ssg_tick ( ssg_tick ), .i_ssg ( ssg ),
        .i_adpcma_l ( al ), .i_adpcma_r ( ar ), .i_adpcmb_l ( bl ), .i_adpcmb_r ( br ),
        .i_fm_tick ( fm_tick ), .i_fm_l ( fl ), .i_fm_r ( fr ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    logic [147:0] stim [0:MAX_EVENTS-1];        // DDDD F SSSS AAAAA aaaaa BBBB bbbb FFFFF fffff
    logic [31:0]  expect_s [0:MAX_SAMPLES-1];   // left, right
    int           n_events, n_samples;
    int           failures = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_snd_mix_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // o_tick must follow each FM tick by one clock, and the outputs hold otherwise.
    logic signed [15:0] l_d = '0, r_d = '0;
    int          bad_tick = 0, n_tick = 0;
    always @(posedge clk) begin : TICK_CHECK
        logic f;
        f = fm_tick;                            // What the DUT samples at this edge
        #1;
        if (rst_n) begin
            if (tick !== f) begin
                bad_tick++;
                if (bad_tick <= 10) check(0, "mix_tick", $sformatf("o_tick %b, FM tick at the edge %b", tick, f));
            end
            if (!tick && (l !== l_d || r !== r_d)) begin
                bad_tick++;
                if (bad_tick <= 10) check(0, "mix_tick", "outputs changed without o_tick");
            end
            if (tick) n_tick++;
        end
        l_d = l;
        r_d = r;
    end : TICK_CHECK

    initial begin : RUN
        static int t = 0, bad_s = 0, n_ext = 0;
        logic [147:0] e;
        logic signed [15:0] wl, wrr;
        for (int i = 0; i < MAX_EVENTS; i++) stim[i] = '1;
        for (int i = 0; i < MAX_SAMPLES; i++) expect_s[i] = '1;
        $readmemh("sw/out/ng_snd_mix_stim.hex", stim);
        $readmemh("sw/out/ng_snd_mix_expect.hex", expect_s);
        n_events = 0;
        while (n_events < MAX_EVENTS && stim[n_events] !== '1) n_events++;
        n_samples = 0;
        while (n_samples < MAX_SAMPLES && expect_s[n_samples] !== '1) n_samples++;
        $display("[ng_snd_mix_tb] %0d events, %0d samples", n_events, n_samples);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < n_events; i++) begin
            e = stim[i];
            // Idle until the event's clock, then drive it for that one clock.
            ssg_tick = 1'b0;
            fm_tick  = 1'b0;
            repeat (int'(e[147:132]) - 1) @(negedge clk);
            ssg_tick = e[128];
            fm_tick  = e[129];
            ssg = e[127:112];
            al  = e[110:92];
            ar  = e[90:72];
            bl  = e[71:56];
            br  = e[55:40];
            fl  = e[37:20];
            fr  = e[17:0];
            @(negedge clk);
            if (e[129]) begin
                // The sample was registered at the posedge just passed.
                wl  = expect_s[t][31:16];
                wrr = expect_s[t][15:0];
                if (l !== wl || r !== wrr) begin
                    bad_s++;
                    if (bad_s <= 10) check(0, "mix_samples",
                        $sformatf("sample %0d: %0d / %0d, want %0d / %0d", t, l, r, wl, wrr));
                end
                if (wl == 16'sh7FFF || wl == 16'sh8000 || wrr == 16'sh7FFF || wrr == 16'sh8000) n_ext++;
                t++;
            end
        end
        ssg_tick = 1'b0;
        fm_tick  = 1'b0;
        repeat (4) @(negedge clk);
        check(t == n_samples, "mix_samples", $sformatf("%0d FM ticks for %0d samples", t, n_samples));
        check(n_tick == n_samples, "mix_tick", $sformatf("%0d o_tick pulses for %0d samples", n_tick, n_samples));
        $display("[ng_snd_mix_tb] check mix_samples: %0d samples, %0d at a limit, %0d differ", t, n_ext, bad_s);
        $display("[ng_snd_mix_tb] check mix_tick: %0d ticks, %0d wrong", n_tick, bad_tick);
        if (failures != 0) $fatal(1, "[ng_snd_mix_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_snd_mix_tb] PASS: mix_samples, mix_tick");
        $finish;
    end : RUN

endmodule : ng_snd_mix_tb
`default_nettype wire
