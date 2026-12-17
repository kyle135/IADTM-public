// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_ym2612's register port, busy bit and timers, with i_ce
//  every 7 master clocks as on the board (md_fm_tb checks its sound). Named checks:
//    ym_reset      the status reads 0 at all four addresses out of reset
//    ym_timer_a    for N = 1023, 1020, 1000 and 768: the first flag comes within one
//                  count of (1024 - N) x 1,008 clocks after the load, and every later
//                  period is exactly (1024 - N) x 1,008
//    ym_timer_b    the same for N = 255 and 252 with 16,128 clocks a count
//    ym_enable     a running timer with its enable bit clear never sets its flag
//    ym_flag_reset a reset bit clears its own flag only
//    ym_stop       a load bit written 0 stops its timer
//    ym_part2      writes through part II (A1 = 1) do not reach the timers, nor does data
//                  port 3 after a part I address or data port 1 after a part II one
//    ym_busy       bit 7 reads 1 for 192 clock enables from a data write, at every
//                  address; a second write starts it again; an address write, or data
//                  for a register part II does not have, leaves it alone
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_ym2612_tb;

    localparam int CNT_A = 1008;                // Master clocks per timer A count
    localparam int CNT_B = 16 * CNT_A;          // Per timer B count

    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       ce;
    logic       wr = 1'b0;
    logic [1:0] a = 2'd0;
    logic [7:0] wdat = 8'd0;
    logic [7:0] rdat;
    logic [1:0] flags;

    int failures = 0;
    longint mclk = 0;                           // Master clocks since reset
    int     div7 = 0;

    always #9.312 clk = ~clk;
    always @(posedge clk) begin
        mclk <= mclk + 1;
        div7 <= (div7 == 6) ? 0 : div7 + 1;
    end
    assign ce = (div7 == 0);

    /* verilator lint_off PINCONNECTEMPTY */
    md_ym2612 dut (
        .i_clk   ( clk   ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr    ( wr    ), .i_a     ( a     ), .i_dat ( wdat ), .o_dat ( rdat ),
        .o_flags ( flags ), .o_tick ( ), .o_l ( ), .o_r ( )
    );

    /* verilator lint_on PINCONNECTEMPTY */

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_ym2612_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    task automatic wport(input logic [1:0] port, input logic [7:0] d);
        @(negedge clk);
        a = port; wdat = d; wr = 1'b1;
        @(negedge clk);
        wr = 1'b0;
    endtask

    task automatic wreg(input logic [7:0] r, input logic [7:0] d, input bit part2 = 0);
        wport({part2, 1'b0}, r);
        wport({part2, 1'b1}, d);
    endtask

    // Clocks until flag bit f is set, at most limit (returns -1 on timeout).
    task automatic wait_flag(input int f, input longint limit, output longint t);
        longint t0 = mclk;
        t = -1;
        while (mclk - t0 < limit) begin
            @(negedge clk);
            if (flags[f]) begin t = mclk - t0; return; end
        end
    endtask

    // Master clocks until busy clears (at most 3,000).
    task automatic wait_busy(output int n);
        n = 0;
        while (rdat[7] && n < 3000) begin
            @(negedge clk);
            n++;
        end
    endtask

    task automatic run_timer(input int f, input int n, input string name);
        longint per, t, top, cnt;
        top = (f == 0) ? 1024 : 256;
        cnt = (f == 0) ? CNT_A : CNT_B;
        per = (top - n) * cnt;
        if (f == 0) begin
            wreg(8'h24, 8'(n >> 2));
            wreg(8'h25, 8'(n & 3));
            wreg(8'h27, 8'h15);                 // Reset A, enable A, load A
        end else begin
            wreg(8'h26, 8'(n));
            wreg(8'h27, 8'h2A);                 // Reset B, enable B, load B
        end
        wait_flag(f, per + 100, t);
        check(t > per - cnt - 4 && t <= per + 4, name,
              $sformatf("N=%0d first flag after %0d clocks, want (%0d, %0d]", n, t, per - cnt, per));
        for (int k = 0; k < 3; k++) begin
            wreg(8'h27, (f == 0) ? 8'h15 : 8'h2A);   // Clear the flag, keep running
            check(!flags[f], "ym_flag_reset", $sformatf("N=%0d flag did not clear", n));
            wait_flag(f, per + 100, t);
            // The clear took 2 writes (4 clocks) after the previous flag.
            check(t >= per - 6 && t <= per, name,
                  $sformatf("N=%0d period %0d: %0d clocks after the clear, want %0d less the write",
                            n, k + 2, t, per));
        end
        wreg(8'h27, (f == 0) ? 8'h10 : 8'h20);  // Clear and stop
    endtask

    initial begin
        longint t;
        automatic int na [4] = '{1023, 1020, 1000, 768};
        automatic int nb [2] = '{255, 252};
        repeat (10) @(negedge clk);
        for (int p = 0; p < 4; p++) begin a = 2'(p); #1; check(rdat == 0, "ym_reset", "status not 0"); end
        rst_n = 1'b1;
        @(negedge clk);
        $display("[md_ym2612_tb] check ym_reset done");

        foreach (na[i]) run_timer(0, na[i], "ym_timer_a");
        $display("[md_ym2612_tb] check ym_timer_a done");
        foreach (nb[i]) run_timer(1, nb[i], "ym_timer_b");
        $display("[md_ym2612_tb] check ym_timer_b done");

        // ym_enable: both running, neither enabled.
        wreg(8'h24, 8'hFF); wreg(8'h25, 8'h03); wreg(8'h26, 8'hFF);
        wreg(8'h27, 8'h03);
        repeat (3 * CNT_B) @(negedge clk);
        check(flags == 2'b00, "ym_enable", $sformatf("flags %b with the enables clear", flags));
        $display("[md_ym2612_tb] check ym_enable done");

        // ym_flag_reset: both flags set, clear A then B.
        wreg(8'h27, 8'h0F);
        repeat (2 * CNT_B) @(negedge clk);
        check(flags == 2'b11, "ym_flag_reset", "both flags not set");
        wreg(8'h27, 8'h10 | 8'h0C);             // Reset A, nothing loading: stop both
        check(flags == 2'b10, "ym_flag_reset", $sformatf("after reset A: %b", flags));
        wreg(8'h27, 8'h20);
        check(flags == 2'b00, "ym_flag_reset", $sformatf("after reset B: %b", flags));
        for (int p = 0; p < 4; p++) begin a = 2'(p); #1; check(rdat == {1'b1, 5'd0, flags}, "ym_flag_reset", "status"); end
        $display("[md_ym2612_tb] check ym_flag_reset done");

        // ym_stop: loads at 0 with the enables on: no flag.
        wreg(8'h27, 8'h0C);
        repeat (2 * CNT_B) @(negedge clk);
        check(flags == 2'b00, "ym_stop", $sformatf("flags %b with the timers stopped", flags));
        $display("[md_ym2612_tb] check ym_stop done");

        // ym_part2: $24-$27 through part II change nothing.
        wreg(8'h24, 8'hFF, 1); wreg(8'h25, 8'h03, 1); wreg(8'h27, 8'h15, 1);
        repeat (3 * CNT_A) @(negedge clk);
        check(flags == 2'b00, "ym_part2", "a part II write started timer A");
        // Timer A's value in part I is still 1023 from ym_enable: one count.
        wreg(8'h27, 8'h15);
        wait_flag(0, CNT_A + 100, t);
        check(t > 0 && t <= CNT_A + 4, "ym_part2", $sformatf("part I timer A after %0d", t));

        wreg(8'h27, 8'h10);                     // Stop and clear
        wport(2'd0, 8'h27); wport(2'd3, 8'h15); // Part I address, data port 3
        wport(2'd2, 8'h27); wport(2'd1, 8'h15); // Part II address, data port 1
        repeat (3 * CNT_A) @(negedge clk);
        check(flags == 2'b00, "ym_part2", "$27 taken through the wrong port");
        $display("[md_ym2612_tb] check ym_part2 done");

        begin : BUSY
            automatic int n;
            wport(2'd0, 8'h40);
            #1 check(!rdat[7], "ym_busy", "busy after an address write");
            wport(2'd1, 8'h7F);
            for (int p = 0; p < 4; p++) begin
                a = 2'(p); #1; check(rdat[7], "ym_busy", $sformatf("not busy at address %0d", p));
            end
            wait_busy(n);
            check(n > 191 * 7 && n <= 192 * 7, "ym_busy", $sformatf("busy for %0d clocks", n));
            wport(2'd1, 8'h7F);
            repeat (1000) @(negedge clk);
            wport(2'd3, 8'h7E);                 // $40 again, through the other data port
            wait_busy(n);
            check(n > 191 * 7 && n <= 192 * 7, "ym_busy", $sformatf("%0d clocks after a second write", n));
            wport(2'd2, 8'h28);
            wport(2'd3, 8'hF0);
            #1 check(!rdat[7], "ym_busy", "busy after data for part II's $28");
            $display("[md_ym2612_tb] check ym_busy done");
        end : BUSY

        if (failures != 0) $fatal(1, "[md_ym2612_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_ym2612_tb] PASS: ym_reset, ym_timer_a, ym_timer_b, ym_enable, ym_flag_reset, ym_stop, ym_part2, ym_busy");
        $finish;
    end

endmodule : md_ym2612_tb
`default_nettype wire
