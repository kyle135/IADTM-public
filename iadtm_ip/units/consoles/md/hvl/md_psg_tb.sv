// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_psg, with i_ce every 15 master clocks as on the board.
//  The bench measures the output in generator steps (240 master clocks), and runs its own
//  model of the noise register. Named checks:
//    psg_reset    silent out of reset, and a data byte then sets tone 2's attenuation
//    psg_volume   each channel at all 16 attenuations: 2,800 down by 2 dB a step, 15 off
//    psg_tone     each tone toggles every N steps for N = 1, 2, 3, 100, 1023, and for 0
//                 as for 1; the two bytes of a period; a new N waits for the next toggle
//    psg_latch    a data byte goes to the register selected last, attenuations and the
//                 noise control included
//    psg_noise    periodic and white noise match the bench's shift register, bit by bit,
//                 at the three fixed rates (a shift every 32, 64 and 128 steps)
//    psg_noise3   at rate 3 the register shifts at tone 3's rising edges only
//    psg_restart  a noise control write, by either kind of byte, starts the same sequence
//                 over, with the output low
//    psg_sum      four channels at once add up
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_psg_tb;

    localparam int STEP = 240;                  // Master clocks per generator step

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce;
    logic        wr = 1'b0;
    logic [ 7:0] wdat = 8'd0;
    logic [13:0] level;
    int          div15 = 0;
    int          failures = 0;

    always #9.312 clk = ~clk;
    always @(posedge clk) div15 <= (div15 == 14) ? 0 : div15 + 1;
    assign ce = (div15 == 0);

    md_psg dut (.i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ), .i_wr ( wr ),
                .i_dat ( wdat ), .o_level ( level ));

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_psg_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    task automatic w(input logic [7:0] d);
        @(negedge clk);
        wdat = d; wr = 1'b1;
        @(negedge clk);
        wr = 1'b0;
    endtask

    task automatic att(input int ch, input int v);
        w({1'b1, 2'(ch), 1'b1, 4'(v)});
    endtask

    task automatic period(input int ch, input int n);
        w({1'b1, 2'(ch), 1'b0, 4'(n)});
        w({2'b00, 6'(n >> 4)});
    endtask

    task automatic mute();
        for (int c = 0; c < 4; c++) att(c, 15);
        repeat (2) @(negedge clk);
    endtask

    // Clocks until the level changes, at most limit (-1: it did not).
    task automatic edge_after(input int limit, output int n);
        automatic logic [13:0] v = level;
        n = 0;
        while (level == v && n <= limit) begin
            @(negedge clk);
            n++;
        end
        if (n > limit) n = -1;
    endtask

    function automatic int vol(input int a);
        return (a == 15) ? 0 : int'($floor(2800.0 * $pow(10.0, -real'(a) / 10.0)));
    endfunction

    // Compare the output with a noise register of the bench's own for n shifts, from just
    // after a noise control write.
    task automatic follow_noise(input bit white, input int shift_mclk, input int n, input string name);
        automatic logic [15:0] m = 16'h8000;
        automatic int t, bad = 0;
        // The shift that first brings a 1 out is the 15th; find it, then sample mid-shift.
        for (int i = 0; i < 15; i++) m = {m[0] ^ (white & m[3]), m[15:1]};
        repeat (2) @(negedge clk);              // The write reaches the output
        t = 2;
        while (level == 0 && t < 17 * shift_mclk) begin @(negedge clk); t++; end
        check(level != 0, name, "no noise");
        check(t > 14 * shift_mclk - 4 && t <= 16 * shift_mclk, name,
              $sformatf("first 1 after %0d clocks, a shift is %0d", t, shift_mclk));
        repeat (shift_mclk / 2) @(negedge clk);
        for (int i = 0; i < n; i++) begin
            if ((level != 0) != m[0]) bad++;
            m = {m[0] ^ (white & m[3]), m[15:1]};
            repeat (shift_mclk) @(negedge clk);
        end
        check(bad == 0, name, $sformatf("%0d of %0d bits differ", bad, n));
    endtask

    initial begin : RUN
        automatic int n, n2, lo, hi;
        automatic int np [5] = '{1, 2, 3, 100, 1023};
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // psg_reset
        n = 0;
        repeat (40 * STEP) begin @(negedge clk); if (level != 0) n++; end
        check(n == 0, "psg_reset", "not silent after reset");
        w(8'h00);                               // Tone 2's attenuation to 0: period 0, so it
        edge_after(3 * STEP, n);                //   toggles every step
        check(level == 14'd2800 || n > 0, "psg_reset", "no tone 2 after a data byte");
        lo = 0;
        repeat (8 * STEP) begin @(negedge clk); if (level == 14'd2800) lo++; end
        check(lo == 4 * STEP, "psg_reset", $sformatf("tone 2 high for %0d clocks of %0d", lo, 8 * STEP));
        period(1, 50);                          // It is tone 2: its period slows it
        edge_after(60 * STEP, n);
        edge_after(60 * STEP, n);
        check(n == 50 * STEP, "psg_reset", $sformatf("not tone 2: %0d clocks", n));
        $display("[md_psg_tb] check psg_reset done");

        // psg_volume, psg_tone's period 3
        for (int c = 0; c < 4; c++) begin
            mute();
            if (c < 3) period(c, 3); else w(8'hE4);
            for (int a = 0; a < 16; a++) begin
                att(c, a);
                hi = 0; n2 = 0;
                repeat ((c < 3) ? 8 * STEP : 40 * 32 * STEP) begin
                    @(negedge clk);
                    if (int'(level) > hi) hi = int'(level);
                    if (level != 0 && int'(level) != vol(a)) n2++;
                end
                check(hi == vol(a) && n2 == 0, "psg_volume",
                      $sformatf("channel %0d attenuation %0d: %0d, want %0d", c, a, hi, vol(a)));
            end
        end
        $display("[md_psg_tb] check psg_volume done");

        // psg_tone
        for (int c = 0; c < 3; c++) begin
            mute();
            att(c, 0);
            foreach (np[i]) begin
                period(c, np[i]);
                edge_after(1100 * STEP, n);     // The running period ends
                edge_after(1100 * STEP, n);
                edge_after(1100 * STEP, n2);
                check(n == np[i] * STEP && n2 == np[i] * STEP, "psg_tone",
                      $sformatf("tone %0d N=%0d: half periods %0d, %0d clocks", c + 1, np[i], n, n2));
            end
            // From 1023 to 5 part way: the running half period is not cut.
            edge_after(1100 * STEP, n);
            repeat (200 * STEP) @(negedge clk);
            period(c, 5);
            edge_after(1100 * STEP, n);
            check(n > 800 * STEP && n <= 823 * STEP, "psg_tone",
                  $sformatf("tone %0d: a new period cut the old (%0d clocks left)", c + 1, n));
            edge_after(1100 * STEP, n);
            check(n == 5 * STEP, "psg_tone", $sformatf("tone %0d: then %0d clocks", c + 1, n));
            period(c, 0);
            edge_after(1100 * STEP, n);
            edge_after(1100 * STEP, n);
            check(n == STEP, "psg_tone", $sformatf("tone %0d N=0: %0d clocks", c + 1, n));
        end
        // The first byte alone changes bits 3-0 only, the second bits 9-4 only.
        mute();
        att(0, 0);
        period(0, 'h12F);
        w(8'h81);
        edge_after(1100 * STEP, n); edge_after(1100 * STEP, n);
        check(n == 'h121 * STEP, "psg_tone", $sformatf("low nibble: N = %0d", n / STEP));
        w(8'h02);
        edge_after(1100 * STEP, n); edge_after(1100 * STEP, n);
        check(n == 'h021 * STEP, "psg_tone", $sformatf("high bits: N = %0d", n / STEP));
        $display("[md_psg_tb] check psg_tone done");

        // psg_latch
        mute();
        period(1, 1);
        att(1, 3);
        w(8'h07);                               // Attenuation 7 by a data byte
        hi = 0;
        repeat (4 * STEP) begin @(negedge clk); if (int'(level) > hi) hi = int'(level); end
        check(hi == vol(7), "psg_latch", $sformatf("attenuation by data byte: level %0d", hi));
        edge_after(3 * STEP, n); edge_after(3 * STEP, n);
        check(n == STEP, "psg_latch", "the data byte changed the period");
        $display("[md_psg_tb] check psg_latch done");

        // psg_noise
        for (int wh = 0; wh < 2; wh++)
            for (int rt = 0; rt < 3; rt++) begin
                mute();
                att(3, 0);
                w({5'b11100, 1'(wh), 2'(rt)});
                follow_noise(1'(wh), (32 << rt) * STEP, 300, "psg_noise");
            end
        $display("[md_psg_tb] check psg_noise done");

        // psg_restart: by a data byte (the noise control is still selected).
        w(8'hE4);
        repeat (2000 * STEP) @(negedge clk);
        w(8'h04);
        repeat (2) @(negedge clk);
        check(level == 0, "psg_restart", "output not low after the write");
        follow_noise(1'b1, 32 * STEP, 60, "psg_restart");
        $display("[md_psg_tb] check psg_restart done");

        // psg_noise3: tone 3 at N = 7, silent; then stretched to 70.
        mute();
        att(3, 0);
        period(2, 7);
        repeat (1100 * STEP) @(negedge clk);
        w(8'hE7);
        follow_noise(1'b1, 14 * STEP, 300, "psg_noise3");
        period(2, 70);
        repeat (20 * STEP) @(negedge clk);
        w(8'hE3);
        follow_noise(1'b0, 140 * STEP, 40, "psg_noise3");
        // Every change of the output comes with a rising edge of tone 3 (its period is now
        // long enough to see): tone 3 audible at another level.
        att(2, 2);
        begin : EDGES
            automatic bit t3, nz, nz_q = 1'b1;
            automatic int seen = 0;
            for (int i = 0; i < 140 * STEP * 20; i++) begin
                @(negedge clk);
                nz = (int'(level) >= vol(0));
                t3 = (int'(level) - (nz ? vol(0) : 0)) != 0;
                if (i > 0 && nz != nz_q) begin
                    seen++;
                    // The tone rises one step before the register sees the edge.
                    check(t3, "psg_noise3", "the noise moved with tone 3 low");
                end
                nz_q = nz;
            end
            check(seen >= 2, "psg_noise3", $sformatf("%0d noise edges", seen));
        end : EDGES
        $display("[md_psg_tb] check psg_noise3 done");

        // psg_sum: distinct levels, and periods 3, 5 and 7, which have no common factor, so
        // every combination comes up whatever the phases.
        mute();
        w(8'hE4);
        for (int c = 0; c < 3; c++) begin period(c, 3 + 2 * c); att(c, c + 1); end
        att(3, 5);
        hi = 0; n2 = 0;
        repeat (8000 * STEP) begin
            automatic bit ok = 0;
            @(negedge clk);
            for (int m = 0; m < 16; m++)
                if (int'(level) == (m[0] ? vol(1) : 0) + (m[1] ? vol(2) : 0) + (m[2] ? vol(3) : 0)
                                 + (m[3] ? vol(5) : 0)) ok = 1;
            if (!ok) n2++;
            if (int'(level) > hi) hi = int'(level);
        end
        check(n2 == 0, "psg_sum", $sformatf("%0d levels that are no sum of the channels", n2));
        check(hi == vol(1) + vol(2) + vol(3) + vol(5), "psg_sum", $sformatf("highest %0d", hi));
        $display("[md_psg_tb] check psg_sum done");

        if (failures != 0) $fatal(1, "[md_psg_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_psg_tb] PASS: psg_reset, psg_volume, psg_tone, psg_latch, psg_noise, psg_restart, psg_noise3, psg_sum");
        $finish;
    end : RUN

endmodule : md_psg_tb
`default_nettype wire
