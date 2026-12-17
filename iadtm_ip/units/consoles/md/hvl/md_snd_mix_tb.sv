// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_snd_mix. The bench sums the PSG level itself over each
//  1,008 clocks and works out every output sample. Named checks:
//    mix_tick    a sample every 1,008 clocks
//    mix_sum     2,000 samples of random FM and a random, often changing PSG level: each
//                side is clamp16(fm + (S x 4161 >> 22))
//    mix_avg     a constant PSG level comes out within 1 of itself, 0 as exactly 0
//    mix_clamp   the ends of the FM range and the highest PSG level limit at 32767, and
//                the FM's lowest value passes as -32768
//    mix_sides   left and right stay apart
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_snd_mix_tb;

    localparam int SAMPLE = 1008;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic signed [16:0] fl = 0, fr = 0;
    logic [13:0] psg = 0;
    logic        tick;
    logic signed [15:0] l, r;
    int          failures = 0;
    int          cnt = 0;                       // Clocks since the last tick
    longint      acc = 0, sum = 0;              // PSG sums: running, and of the last window
    int          pos = 0;                       // Clock within the bench's window
    bit          random_psg = 0;

    always #9.312 clk = ~clk;

    md_snd_mix dut (.i_clk ( clk ), .i_rst_n ( rst_n ), .i_fm_l ( fl ), .i_fm_r ( fr ),
                    .i_psg ( psg ), .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_snd_mix_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // The windows start at the first clock out of reset.
    always @(posedge clk) begin : WINDOW
        if (rst_n) begin
            acc = acc + longint'(psg);
            pos++;
            if (pos == SAMPLE) begin sum = acc; acc = 0; pos = 0; end
        end
        #2;
        if (random_psg && $urandom_range(0, 99) < 3) psg = 14'($urandom_range(0, 11200));
    end : WINDOW

    function automatic int clamp16(input longint v);
        return (v > 32767) ? 32767 : (v < -32768) ? -32768 : int'(v);
    endfunction

    // Wait for a sample and check it against the FM values held over it.
    task automatic one(input string name);
        automatic longint p;
        automatic int n = 0;
        do begin @(posedge clk); #1; n++; end while (!tick && n < 3 * SAMPLE);
        p = (sum * 4161) >>> 22;
        check(int'(l) == clamp16(longint'(fl) + p) && int'(r) == clamp16(longint'(fr) + p), name,
              $sformatf("%0d / %0d, want %0d / %0d", l, r, clamp16(longint'(fl) + p),
                        clamp16(longint'(fr) + p)));
        if (cnt > 0) check(n == SAMPLE, "mix_tick", $sformatf("%0d clocks", n));
        cnt++;
    endtask

    initial begin : RUN
        repeat (4) @(negedge clk);
        #1 rst_n = 1'b1;
        // mix_avg
        for (int i = 0; i < 12; i++) begin
            automatic int v = (i == 0) ? 0 : (i == 11) ? 11200 : i * 1000 + 37 * i;
            psg = 14'(v); fl = 0; fr = 0;
            one("mix_avg"); one("mix_avg");
            check(int'(l) <= v && int'(l) >= v - 1 && (v != 0 || l == 0), "mix_avg",
                  $sformatf("level %0d gives %0d", v, l));
        end
        $display("[md_snd_mix_tb] check mix_avg done");
        // mix_clamp
        psg = 14'd11200; fl = 17'sd32768; fr = -17'sd32768;
        one("mix_clamp"); one("mix_clamp");
        check(l == 16'sd32767, "mix_clamp", $sformatf("high end %0d", l));
        psg = 14'd0; fl = 17'sd32768;
        one("mix_clamp"); one("mix_clamp");
        check(l == 16'sd32767 && r == -16'sd32768, "mix_clamp", $sformatf("ends %0d / %0d", l, r));
        $display("[md_snd_mix_tb] check mix_clamp done");
        // mix_sides
        fl = 17'sd1234; fr = -17'sd4321;
        one("mix_sides"); one("mix_sides");
        check(l == 16'sd1234 && r == -16'sd4321, "mix_sides", $sformatf("%0d / %0d", l, r));
        $display("[md_snd_mix_tb] check mix_sides done");
        // mix_sum
        random_psg = 1;
        for (int i = 0; i < 2000; i++) begin
            fl = 17'($urandom_range(0, 65536)) - 17'sd32768;
            fr = 17'($urandom_range(0, 65536)) - 17'sd32768;
            one("mix_sum");
        end
        $display("[md_snd_mix_tb] check mix_sum done");
        check(cnt > 2000, "mix_tick", "too few samples");
        if (failures != 0) $fatal(1, "[md_snd_mix_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_snd_mix_tb] PASS: mix_avg, mix_clamp, mix_sides, mix_sum, mix_tick");
        $finish;
    end : RUN

endmodule : md_snd_mix_tb
`default_nettype wire
