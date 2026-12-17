// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_clkgen. Named checks:
//    clk_reset      every enable is low while reset is held, and phase is 0
//    clk_rates      over 1200 master clocks: YM 400, pixel 300, Z80 200 pulses
//    clk_spacing    every pulse is exactly 3, 4 or 6 master clocks after the last
//    clk_width      every enable is high for one master clock at a time
//    clk_alignment  all three fire together at phase 0 only, from the first clock out
//                   of reset; YM/Z80 coincide at phase 6, YM/pixel never elsewhere
//    clk_rereset    a reset mid-run restarts the phase at 0
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_clkgen_tb;

    logic       clk = 1'b0;                     // Master clock
    logic       rst_n = 1'b0;                   // Active-low reset
    logic       ce_ym, ce_pix, ce_z80;          // Enables under test
    logic [3:0] phase;                          // Phase counter

    int failures = 0;

    always #20.69 clk = ~clk;                   // 24.167829 MHz

    ng_clkgen #(.MASTER_HZ(24167829)) dut (
        .i_clk    ( clk    ),
        .i_rst_n  ( rst_n  ),
        .o_ce_ym  ( ce_ym  ),
        .o_ce_pix ( ce_pix ),
        .o_ce_z80 ( ce_z80 ),
        .o_phase  ( phase  )
    );

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            $display("[ng_clkgen_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Counts and spacing, sampled at every posedge (stimulus changes at negedges).
    int n_ym, n_pix, n_z80;
    int last_ym, last_pix, last_z80, cyc;
    bit run;

    always @(posedge clk) begin
        if (run) begin
            if (ce_ym) begin
                if (last_ym >= 0) check(cyc - last_ym == 3, "clk_spacing", "YM not every 3");
                last_ym = cyc; n_ym++;
            end
            if (ce_pix) begin
                if (last_pix >= 0) check(cyc - last_pix == 4, "clk_spacing", "pixel not every 4");
                last_pix = cyc; n_pix++;
            end
            if (ce_z80) begin
                if (last_z80 >= 0) check(cyc - last_z80 == 6, "clk_spacing", "Z80 not every 6");
                last_z80 = cyc; n_z80++;
            end
            check((ce_ym && ce_pix && ce_z80) == (phase == 4'd0), "clk_alignment",
                  "all three must coincide exactly at phase 0");
            check(!(ce_ym && ce_pix) || phase == 4'd0, "clk_alignment", "YM and pixel off phase 0");
            check(!(ce_ym && ce_z80) || phase == 4'd0 || phase == 4'd6, "clk_alignment",
                  "YM and Z80 off phases 0 and 6");
            cyc++;
        end
    end

    // One pulse at a time: an enable is never high on two consecutive clocks.
    logic p_ym, p_pix, p_z80;
    always @(posedge clk) begin
        if (run) check(!(p_ym && ce_ym) && !(p_pix && ce_pix) && !(p_z80 && ce_z80),
                       "clk_width", "enable high for more than one clock");
        p_ym = ce_ym; p_pix = ce_pix; p_z80 = ce_z80;
    end

    task automatic start_window;
        n_ym = 0; n_pix = 0; n_z80 = 0;
        last_ym = -1; last_pix = -1; last_z80 = -1; cyc = 0;
    endtask

    initial begin
        run = 0;
        repeat (5) @(negedge clk);
        check(!ce_ym && !ce_pix && !ce_z80 && phase == 4'd0, "clk_reset", "enable during reset");
        $display("[ng_clkgen_tb] check clk_reset done");

        start_window();
        @(negedge clk); rst_n = 1'b1;           // First clock out of reset is phase 0
        run = 1;
        #1;
        check(ce_ym && ce_pix && ce_z80, "clk_alignment", "first clock out of reset not phase 0");
        repeat (1200) @(posedge clk);
        @(negedge clk);
        run = 0;
        check(n_ym == 400, "clk_rates", $sformatf("YM %0d pulses, want 400", n_ym));
        check(n_pix == 300, "clk_rates", $sformatf("pixel %0d pulses, want 300", n_pix));
        check(n_z80 == 200, "clk_rates", $sformatf("Z80 %0d pulses, want 200", n_z80));
        $display("[ng_clkgen_tb] check clk_rates: YM %0d, pixel %0d, Z80 %0d in 1200 clocks",
                 n_ym, n_pix, n_z80);
        $display("[ng_clkgen_tb] check clk_spacing, clk_width, clk_alignment done");

        // Reset mid-cycle: phase restarts.
        repeat (5) @(negedge clk);
        rst_n = 1'b0;
        @(negedge clk);
        check(!ce_ym && !ce_pix && !ce_z80, "clk_rereset", "enable during reset");
        rst_n = 1'b1;
        #1;
        check(phase == 4'd0 && ce_ym && ce_pix && ce_z80, "clk_rereset", "phase not restarted");
        $display("[ng_clkgen_tb] check clk_rereset done");

        if (failures != 0) $fatal(1, "[ng_clkgen_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_clkgen_tb] PASS: clk_reset, clk_rates, clk_spacing, clk_width, clk_alignment, clk_rereset");
        $finish;
    end

endmodule : ng_clkgen_tb
`default_nettype wire
