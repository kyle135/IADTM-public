// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_clkgen. Named checks:
//    clk_reset      every enable is low while reset is held, and both phases are 0
//    clk_rates      over 2100 MCLK (20 x 105): 68000 600, FM 300, Z80 140, PSG 140
//    clk_spacing    68000 enables alternate 3 and 4 MCLK apart (3 first); FM every 7,
//                   Z80 and PSG every 15
//    clk_alignment  the first MCLK out of reset has every enable; every FM enable is
//                   also a 68000 enable; PSG is the Z80 pulse
//    clk_rereset    a reset mid-run restarts both phases at 0
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_clkgen_tb;

    logic       clk = 1'b0;                     // Master clock
    logic       rst_n = 1'b0;                   // Active-low reset
    logic       ce_68k, ce_fm, ce_z80, ce_psg;  // Enables under test
    logic [2:0] phase7;
    logic [3:0] phase15;

    int failures = 0;

    always #9.312 clk = ~clk;                   // 53.693175 MHz

    md_clkgen #(.MASTER_HZ(53693175)) dut (
        .i_clk     ( clk     ), .i_rst_n   ( rst_n   ),
        .o_ce_68k  ( ce_68k  ), .o_ce_fm   ( ce_fm   ),
        .o_ce_z80  ( ce_z80  ), .o_ce_psg  ( ce_psg  ),
        .o_phase7  ( phase7  ), .o_phase15 ( phase15 )
    );

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_clkgen_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Run n MCLK from now (called just after a falling edge; samples mid-MCLK, before
    // each rising edge) and check rates, spacing and alignment. The first sample is
    // the MCLK now running, the first out of reset.
    task automatic run(input int n, input bit fresh);
        int n68k, nfm, nz80, npsg, last68k, lastfm, lastz80, gap, want68k;
        n68k = 0; nfm = 0; nz80 = 0; npsg = 0;
        last68k = -1; lastfm = -1; lastz80 = -1; want68k = 3;
        for (int t = 0; t < n; t++) begin
            if (t != 0) @(negedge clk);
            #1;
            if (fresh && t == 0)
                check(ce_68k && ce_fm && ce_z80 && ce_psg, "clk_alignment",
                      "not every enable in the first MCLK out of reset");
            check(ce_psg == ce_z80, "clk_alignment", "PSG enable is not the Z80 enable");
            if (ce_fm) check(ce_68k, "clk_alignment", "FM enable without a 68000 enable");
            if (ce_68k) begin
                n68k++;
                if (last68k >= 0) begin
                    gap = t - last68k;
                    check(gap == want68k, "clk_spacing",
                          $sformatf("68000 enable %0d MCLK after the last, want %0d", gap, want68k));
                    want68k = 7 - want68k;
                end
                last68k = t;
            end
            if (ce_fm) begin
                nfm++;
                if (lastfm >= 0) check(t - lastfm == 7, "clk_spacing",
                                       $sformatf("FM enable %0d MCLK after the last", t - lastfm));
                lastfm = t;
            end
            if (ce_z80) begin
                nz80++;
                if (lastz80 >= 0) check(t - lastz80 == 15, "clk_spacing",
                                        $sformatf("Z80 enable %0d MCLK after the last", t - lastz80));
                lastz80 = t;
            end
            npsg += ce_psg;
        end
        check(n68k == n * 2 / 7 && nfm == n / 7 && nz80 == n / 15 && npsg == n / 15,
              "clk_rates", $sformatf("in %0d MCLK: 68000 %0d FM %0d Z80 %0d PSG %0d", n, n68k,
                                     nfm, nz80, npsg));
    endtask

    initial begin
        repeat (5) @(negedge clk);
        check(!ce_68k && !ce_fm && !ce_z80 && !ce_psg, "clk_reset", "an enable is high in reset");
        @(posedge clk); #1;
        check(phase7 == 0 && phase15 == 0, "clk_reset", "phases not 0 in reset");
        $display("[md_clkgen_tb] check clk_reset done");

        @(negedge clk) rst_n = 1'b1;
        run(2100, 1);
        $display("[md_clkgen_tb] check clk_rates, clk_spacing, clk_alignment done");

        // Reset mid-cycle: both phases restart.
        repeat (11) @(negedge clk);
        rst_n = 1'b0;
        repeat (3) @(negedge clk);
        check(!ce_68k && !ce_fm && !ce_z80, "clk_rereset", "an enable is high in reset");
        rst_n = 1'b1;
        run(1050, 1);
        $display("[md_clkgen_tb] check clk_rereset done");

        if (failures != 0) $fatal(1, "[md_clkgen_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_clkgen_tb] PASS: clk_reset, clk_rates, clk_spacing, clk_alignment, clk_rereset");
        $finish;
    end

endmodule : md_clkgen_tb
`default_nettype wire
