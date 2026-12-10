//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_gate9_tb.sv
//  Module:      md_gate9_tb
//  Description:
//      System bench for md with md_cart, Gate 9 (battery RAM): md_play_top runs
//      sw/md_gate9.s (+ROM=<hex> for another image) from a ROM that answers after four
//      clocks. The program saves a block and asks to be switched off; the bench takes the
//      RAM's contents out through the battery port, fills the RAM with something else,
//      puts them back, and switches on again. Named checks:
//        g9_header   md stays in reset until the header is read, and the RAM is found
//        g9_tests    the program runs tests 1-7, then 1 and 8, with no failure reported
//        g9_save     the image the bench takes out holds the signature, the 1,024 bytes
//                    and their sum
//        g9_even     the image's even bytes, and all past the RAM's end, are as the bench
//                    left them
//        g9_dirty    the RAM is marked written at switch-off, and neither the battery port
//                    nor the second run, which only reads, marks it
//        g9_pass_pc  the CPU fetches PASS_PC after test 8
//      Failures accumulate; a nonzero count ends with $fatal.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate9_tb;

    localparam int PASS_PC    = 'h000200;
    localparam int BENCH_TEST = 'hBFFFF0;
    localparam int BENCH_FAIL = 'hBFFFF4;
    localparam int BENCH_OFF  = 'hBFFFF8;
    localparam int MAX_CLOCKS = 12000000;
    localparam int ROM_WAIT   = 4;              // Clocks from an address to ready
    localparam int N_SEQ      = 10;
    localparam int SEQ [N_SEQ] = '{1, 2, 3, 4, 5, 6, 7, 1, 8, 9};

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        run, rom_rd, rom_ready, present, dirty, halted;
    logic [21:1] rom_adr, rom_adr_q = '0;
    logic [15:0] rom_dat, bat_dat;
    logic [15:1] bat_adr = '0;
    logic        bat_wr = 1'b0, bat_clean = 1'b0;
    logic [15:0] bat_wdat = '0;
    logic        ce_68k, as_n, rd_wr_n;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md_play_top dut (
        .i_clk         ( clk       ), .i_rst_n       ( rst_n     ), .o_run     ( run     ),
        .i_rom_mask    ( '1        ), .o_rom_rd      ( rom_rd    ), .o_rom_adr ( rom_adr ),
        .i_rom_dat     ( rom_ready ? rom_dat : 16'hDEAD ), .i_rom_ready ( rom_ready ),
        .o_bat_present ( present   ), .i_bat_adr     ( bat_adr   ), .i_bat_wr  ( bat_wr  ),
        .i_bat_dat     ( bat_wdat  ), .o_bat_dat     ( bat_dat   ),
        .o_bat_dirty   ( dirty     ), .i_bat_clean   ( bat_clean ),
        .o_pix_ce      (           ), .o_vsync_n     (           ), .o_de      (         ),
        .o_h40         (           ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_snd_tick    (           ), .o_snd_l       (           ), .o_snd_r   (         ),
        .i_pad1_type   ( 2'd0      ), .i_pad1        ( 12'h000   ),
        .i_pad2_type   ( 2'd0      ), .i_pad2        ( 12'h000   ),
        .o_ce_68k      ( ce_68k    ), .o_mon_as_n    ( as_n      ),
        .o_mon_rd_wr_n ( rd_wr_n   ), .o_mon_adr     ( adr       ), .o_mon_fc  ( fc      ),
        .o_mon_dat     ( dat       ), .o_halted      ( halted    ));
    /* verilator lint_on PINCONNECTEMPTY */

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate9.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( rom_adr ), .o_dat ( rom_dat ));

    int rom_t = 0;
    always @(posedge clk) begin : ROM_READY
        rom_adr_q <= rom_adr;
        rom_t <= (!rom_rd || rom_adr != rom_adr_q) ? 0 : (rom_t < ROM_WAIT) ? rom_t + 1 : rom_t;
    end : ROM_READY
    assign rom_ready = rom_rd && (rom_adr == rom_adr_q) && (rom_t >= ROM_WAIT - 1);

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    int          step = 0;                      // Tests announced, an index into SEQ
    bit          off = 0, passed = 0;
    logic [15:0] image [0:32767];

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_gate9_tb] FAIL %s: %s (t=%0t, step %0d)", name, msg, $time, step);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // 68000 bus: the bench port
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    bit          c_rd;
    logic [15:0] c_dat;

    always @(posedge clk) begin : MONITOR
        if (!run) len = 0;
        else if (!as_n) begin
            if (len == 0 && ce_68k) begin c_adr = {adr, 1'b0}; c_rd = rd_wr_n; end
            if (ce_68k) begin len++; c_dat = dat; end
        end
        else if (len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        if (fc == 3'b111) return;
        if (!c_rd && c_adr == BENCH_TEST) begin
            check(step < N_SEQ && int'(c_dat) == SEQ[step], "g9_tests", $sformatf("test %0d at step %0d", c_dat, step));
            step++;
        end
        if (!c_rd && c_adr == BENCH_OFF) off = 1;
        if (!c_rd && c_adr == BENCH_FAIL)
            check(0, "g9_tests", $sformatf("the program failed test %0d", c_dat));
        if (c_rd && fc == 3'b110 && c_adr == PASS_PC) begin
            check(step == N_SEQ, "g9_pass_pc", $sformatf("PASS_PC fetched at step %0d", step));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Battery port and switch
    //-----------------------------------------------------------------------------------
    task automatic fill(input bit from_image);
        for (int i = 0; i < 32768; i++) begin
            @(negedge clk);
            bat_adr = 15'(i); bat_wr = 1'b1;
            bat_wdat = from_image ? image[i] : 16'(i * 40503) ^ 16'h3C69;
        end
        @(negedge clk);
        bat_wr = 1'b0;
    endtask

    task automatic switch_on;
        automatic int t = 0;
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        while (!run && t < 1000) begin
            check(as_n, "g9_header", "a 68000 cycle before the header was read");
            @(negedge clk);
            t++;
        end
        check(run && t > 48 && present, "g9_header", $sformatf("run %0d, RAM present %0d after %0d clocks", run, present, t));
        check(!dirty, "g9_dirty", "set at switch-on");
    endtask

    task automatic run_until_stop;
        automatic int clocks = 0;
        while (!passed && !off && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        check(!halted, "g9_pass_pc", "the 68000 halted");
        check(passed || off, "g9_pass_pc", $sformatf("neither saved nor passed in %0d clocks", clocks));
    endtask

    function automatic logic [7:0] odd(input int a);    // The byte at $200000 + a
        return image[a / 2][7:0];
    endfunction

    initial begin : RUN
        automatic logic [15:0] x = 16'h2026, sum = 0;
        automatic int bad = 0;
        fill(0);
        switch_on();
        run_until_stop();

        // Off: take the RAM out
        check(off, "g9_save", "nothing saved");
        check(dirty, "g9_dirty", "not set by the first run");
        rst_n = 1'b0;
        for (int i = 0; i < 32768; i++) begin
            bat_adr = 15'(i);
            @(negedge clk);
            image[i] = bat_dat;
        end
        check({odd(1), odd(3), odd(5), odd(7)} == "SAVE", "g9_save", "no signature");
        for (int i = 0; i < 1024; i++) begin
            x = 16'(x * 25173 + 13849);
            sum = sum + 16'(x[15:8]);
            if (odd('h1001 + 2 * i) != x[15:8]) bad++;
        end
        check(bad == 0, "g9_save", $sformatf("%0d of 1024 bytes wrong", bad));
        check({odd('h1801), odd('h1803)} == sum, "g9_save", "wrong sum");
        $display("[md_gate9_tb] check g9_save: 1024 bytes, sum %04h", sum);
        bad = 0;
        for (int i = 0; i < 32768; i++) begin
            automatic logic [15:0] was = 16'(i * 40503) ^ 16'h3C69;
            if (image[i][15:8] != was[15:8] || (i >= 'h2000 && image[i] != was)) bad++;
        end
        check(bad == 0, "g9_even", $sformatf("%0d words changed outside the RAM", bad));

        // Something else in between, then the image again
        fill(0);
        off = 0;
        fill(1);
        switch_on();
        run_until_stop();
        check(passed, "g9_pass_pc", "PASS_PC not reached");
        check(!dirty, "g9_dirty", "set by the second run");
        if (passed) $display("[md_gate9_tb] check g9_pass_pc: the second run found the block");

        if (failures != 0) $fatal(1, "[md_gate9_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate9_tb] PASS: g9_header, g9_tests, g9_save, g9_even, g9_dirty, g9_pass_pc");
        $finish;
    end : RUN

endmodule : md_gate9_tb
`default_nettype wire
