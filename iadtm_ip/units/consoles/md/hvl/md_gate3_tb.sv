// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md, Gate 3: the 68000 runs sw/md_gate3.s (+ROM=<hex> for another
//  image), which loads and drives the Z80 program sw/md_gate3_z80.asm. Besides the
//  programs' own checks, the bench watches the Z80 bus, the arbitration pins and the
//  68000 bus. Named checks:
//    g3_pass_pc   the CPU fetches PASS_PC after test 10, tests 1-10 in order, no
//                 failure reported
//    g3_window    every Z80 window access (reads and writes at $7F00-$FFFF) becomes
//                 exactly one 68000-bus cycle by md_zbus, at {bank, A14-A0} (or
//                 $C00000 + A7-A0), with R/W matching, only the strobe of its byte
//                 lane, and for a write the Z80's byte on that lane; the bank is the
//                 bench's own model, built from the Z80's and the 68000's writes to
//                 the bank register; the cycles reach cartridge, work RAM, I/O, VDP,
//                 Z80 space and unmapped space, and the PSG write lands at $C00011
//    g3_stall     for each window cycle, the master clocks from /BR to /BGACK
//                 released (the 68000 held off its bus) and of /WAIT low (the Z80
//                 held), both reported; every 68000 hold under 120 master clocks
//    g3_busreq    while the Z80 gives /BUSAK it makes no memory cycle, and the
//                 68000 takes the Z80 bus at least 20 times
//    g3_ym_timer  each timer's first flag after a load comes within one count of
//                 (top - N) counts (1,008 master clocks for A, 16,128 for B)
//    g3_z80_reset the Z80 leaves reset twice (tests 3 and 9)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate3_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int LAST_TEST   = 10;
    localparam int MAX_CLOCKS  = 12000000;
    localparam int MAX_HOLD    = 120;           // Master clocks the 68000 may be held
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "ctrl_reset", "load",
        "start", "bank_reads", "window_writes", "z80_timers", "m68k_timer", "echo",
        "z80_reset", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [15:1] dev_adr;
    logic [ 1:0] dev_be;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:0] region;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     (            ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( 1'b1       ),
        .o_dev_sel     ( dev_sel    ), .o_dev_rd      ( dev_rd    ), .o_dev_wr ( dev_wr ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      ( dev_be    ), .o_dev_dat (       ),
        .i_dev_ready   ( 1'b1       ),
        .i_time_dat    ( stub_dat(R_TIME, dev_adr) ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd (   ),
        .o_pix_ce      (            ), .o_hsync_n     (           ), .o_vsync_n ( ),
        .o_de          (            ), .o_h40         (           ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_psg_wr      (            ), .o_psg_dat     (           ),
        .o_snd_tick    (            ), .o_snd_l       (           ), .o_snd_r ( ),
        .i_pad1_type   ( 2'd0       ), .i_pad1        ( 12'h000   ),
        .i_pad2_type   ( 2'd0       ), .i_pad2        ( 12'h000   ), .i_th ( 3'b111 ),
        .o_mon_as_n    ( as_n       ), .o_mon_rd_wr_n ( rd_wr_n   ),
        .o_mon_uds_n   ( uds_n      ), .o_mon_lds_n   ( lds_n     ),
        .o_mon_adr     ( adr        ), .o_mon_fc      ( fc        ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n    ), .o_mon_region  ( region    ),
        .o_mon_ipl_n   (            ),
        .o_halted      ( halted     )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate3.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    // Inside md
    wire [15:0] z_adr    = dut.w_z_adr;
    wire [ 7:0] z_wdat   = dut.w_z_wdat;
    wire        z_mreq_n = dut.w_z_mreq_n;
    wire        z_rd_n   = dut.w_z_rd_n;
    wire        z_wr_n   = dut.w_z_wr_n;
    wire        z_rfsh_n = dut.w_z_rfsh_n;
    wire        z_busak_n = dut.w_z_busak_n;
    wire        z_wait_n = dut.w_z_wait_n;
    wire        z_rst_n  = dut.w_z_rst_n;
    wire        br_n     = dut.w_br_n;
    wire        bgack_n  = dut.w_bgack_n;
    wire        m_own    = dut.w_m_own;

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int  failures = 0;
    int  test_id = 0;
    bit  passed = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_gate3_tb] FAIL %s: %s (t=%0t, test %0d %s)", name,
                                        msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Z80 side: window accesses and the bench's bank model
    //-----------------------------------------------------------------------------------
    logic [8:0] bank = 9'd0;
    bit         zmem_q = 0;
    int         exp_adr [$];                    // Expected master cycles, in order
    bit         exp_wr [$];
    logic [7:0] exp_dat [$];
    int         n_win = 0, n_win_wr = 0, n_busak = 0, n_zrst = 0;
    bit         busak_q = 1, zrst_q = 0;

    always @(posedge clk) if (rst_n) begin : Z80_SIDE
        bit zmem;
        zmem = !z_mreq_n && z_rfsh_n && (!z_rd_n || !z_wr_n);
        if (zmem && !zmem_q) begin
            if (z_adr[15] || z_adr[15:8] == 8'h7F) begin
                exp_adr.push_back(z_adr[15] ? int'({bank, z_adr[14:0]}) : ('hC00000 | int'(z_adr[7:0])));
                exp_wr.push_back(!z_wr_n);
                exp_dat.push_back(z_wdat);
                n_win++;
                n_win_wr += !z_wr_n;
            end
            if (!z_wr_n && z_adr[15:8] == 8'h60)
                bank = {z_wdat[0], bank[8:1]};
        end
        zmem_q = zmem;
        if (!z_busak_n) check(z_mreq_n, "g3_busreq", "a Z80 memory cycle with /BUSAK low");
        if (!z_busak_n && busak_q) n_busak++;
        busak_q = z_busak_n;
        if (z_rst_n && !zrst_q) n_zrst++;
        zrst_q = z_rst_n;
    end : Z80_SIDE

    //-----------------------------------------------------------------------------------
    // 68000 bus: master cycles, 68000 writes to the bank register, the bench port
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    bit          c_rd, c_own, c_uds, c_lds;
    logic [15:0] c_dat;
    int          n_reg [NREG];
    bit          psg_seen = 0;

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_rd = rd_wr_n; c_own = m_own; c_uds = 0; c_lds = 0;
            end
            if (ce_68k) begin
                len++;
                c_dat = dat;
                c_uds |= !uds_n;
                c_lds |= !lds_n;
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        int  want;
        bit  wr, odd;
        logic [7:0] b;
        if (c_own) begin
            if (exp_adr.size() == 0) begin
                check(0, "g3_window", $sformatf("master cycle at $%06h with no Z80 access", c_adr));
                return;
            end
            want = exp_adr.pop_front(); wr = exp_wr.pop_front(); b = exp_dat.pop_front();
            odd = want[0];
            check((c_adr | int'(odd)) == want, "g3_window",
                  $sformatf("master cycle at $%06h, want $%06h", c_adr | int'(odd), want));
            check(c_rd == !wr, "g3_window", $sformatf("$%06h: R/W", want));
            check(c_uds == !odd && c_lds == odd, "g3_window",
                  $sformatf("$%06h: strobes U%0d L%0d", want, c_uds, c_lds));
            if (wr) check((odd ? c_dat[7:0] : c_dat[15:8]) == b, "g3_window",
                          $sformatf("$%06h: wrote %h, want %h", want, c_dat, b));
            begin   // Questa: no function-call member select in an lvalue index
                automatic exp_t d = ref_decode(want & 'hFFFFFE);
                n_reg[d.region]++;
            end
            if (wr && want == 'hC00011) psg_seen = 1;
            return;
        end
        if (!c_rd) begin
            // The 68000's writes to the bank register ($A06000-$A060FF).
            if ((c_adr & 'hFFFF00) == 'hA06000)
                bank = {c_lds ? c_dat[0] : c_dat[8], bank[8:1]};
            if (c_adr == BENCH_TEST) begin
                check(int'(c_dat) == test_id + 1, "g3_pass_pc",
                      $sformatf("test %0d after test %0d", c_dat, test_id));
                if (test_id > 0)
                    $display("[md_gate3_tb] check rom_%s (test %0d) passed", TEST_NAME[test_id], test_id);
                test_id = int'(c_dat);
            end
            if (c_adr == BENCH_FAIL)
                check(0, "rom_test", $sformatf("the program failed test %0d (%s)", c_dat,
                                               (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
        end
        if (c_rd && c_adr == PASS_PC && fc == 3'b110) begin
            check(test_id == LAST_TEST, "g3_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    // The bank register as md_zbus holds it must match the model.
    always @(negedge clk) if (rst_n)
        check(dut.u_md_zbus.r_bank == bank, "g3_window",
              $sformatf("bank register %h, model %h", dut.u_md_zbus.r_bank, bank));

    //-----------------------------------------------------------------------------------
    // Stall: /BR to /BGACK released, and /WAIT low
    //-----------------------------------------------------------------------------------
    int     hold = 0, wait_len = 0, n_hold = 0, n_wait = 0;
    longint sum_hold = 0, sum_wait = 0;
    int     min_hold = 1 << 30, max_hold = 0, min_wait = 1 << 30, max_wait = 0;
    bit     holding = 0;
    always @(posedge clk) if (rst_n) begin : STALL
        if (!br_n && !holding) begin holding = 1; hold = 0; end
        if (holding) begin
            hold++;
            if (bgack_n && br_n && !m_own && hold > 1 && dut.u_md_zbus.r_m_state == 0) begin
                holding = 0;
                n_hold++; sum_hold += hold;
                if (hold < min_hold) min_hold = hold;
                if (hold > max_hold) max_hold = hold;
                check(hold <= MAX_HOLD, "g3_stall", $sformatf("68000 held %0d master clocks", hold));
            end
        end
        if (!z_wait_n) wait_len++;
        else if (wait_len > 0) begin
            n_wait++; sum_wait += wait_len;
            if (wait_len < min_wait) min_wait = wait_len;
            if (wait_len > max_wait) max_wait = wait_len;
            wait_len = 0;
        end
    end : STALL

    //-----------------------------------------------------------------------------------
    // YM2612 timers: first flag after a load
    //-----------------------------------------------------------------------------------
    longint t_mclk = 0;
    longint start_t [2];
    int     start_n [2];
    bit     armed [2];
    logic [1:0] flag_q = 2'b00;
    int     n_ym [2];
    always @(posedge clk) begin : YM_TIMERS
        t_mclk++;
        if (dut.u_md_ym2612.c_start_a) begin armed[0] = 1; start_t[0] = t_mclk; start_n[0] = 1024 - int'(dut.u_md_ym2612.r_na); end
        if (dut.u_md_ym2612.c_start_b) begin armed[1] = 1; start_t[1] = t_mclk; start_n[1] = 256 - int'(dut.u_md_ym2612.r_nb); end
        for (int f = 0; f < 2; f++) begin
            if (dut.u_md_ym2612.r_flag[f] && !flag_q[f] && armed[f]) begin
                longint per, el;
                per = longint'(start_n[f]) * (f == 0 ? 1008 : 16128);
                el  = t_mclk - start_t[f];
                check(el > per - (f == 0 ? 1008 : 16128) && el <= per + 2, "g3_ym_timer",
                      $sformatf("timer %s: first flag %0d clocks after the load, want within a count of %0d",
                                f == 0 ? "A" : "B", el, per));
                armed[f] = 0;
                n_ym[f]++;
            end
        end
        flag_q = dut.u_md_ym2612.r_flag;
    end : YM_TIMERS

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        int want_reg [6];
        want_reg = '{R_CART, R_WRAM, R_IO, R_VDP, R_Z80, R_NONE};
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (100) @(negedge clk);
        check(!halted, "g3_pass_pc", "the 68000 halted");
        check(passed, "g3_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[md_gate3_tb] check g3_pass_pc: PASS_PC fetched after test %0d, %0d MCLK",
                     test_id, clocks);

        check(exp_adr.size() == 0, "g3_window",
              $sformatf("%0d Z80 window accesses never reached the 68000 bus", exp_adr.size()));
        foreach (want_reg[i])
            check(n_reg[want_reg[i]] > 0, "g3_window", {"no window cycle reached ", RNAME[want_reg[i]]});
        check(psg_seen, "g3_window", "the PSG write did not reach $C00011");
        $display("[md_gate3_tb] check g3_window: %0d window cycles (%0d writes): CART %0d WRAM %0d IO %0d VDP %0d Z80 %0d NONE %0d",
                 n_win, n_win_wr, n_reg[R_CART], n_reg[R_WRAM], n_reg[R_IO], n_reg[R_VDP],
                 n_reg[R_Z80], n_reg[R_NONE]);

        check(n_hold == n_win, "g3_stall", $sformatf("%0d holds for %0d window cycles", n_hold, n_win));
        if (n_hold > 0 && n_wait > 0)
            $display("[md_gate3_tb] check g3_stall: 68000 held %0d-%0d master clocks (mean %0.1f); Z80 /WAIT %0d-%0d (mean %0.1f)",
                     min_hold, max_hold, real'(sum_hold) / n_hold, min_wait, max_wait,
                     real'(sum_wait) / n_wait);

        check(n_busak >= 20, "g3_busreq", $sformatf("the 68000 took the Z80 bus only %0d times", n_busak));
        $display("[md_gate3_tb] check g3_busreq: %0d grants", n_busak);
        check(n_ym[0] >= 2 && n_ym[1] >= 1, "g3_ym_timer",
              $sformatf("first flags seen: A %0d, B %0d", n_ym[0], n_ym[1]));
        $display("[md_gate3_tb] check g3_ym_timer: A %0d, B %0d first periods", n_ym[0], n_ym[1]);
        check(n_zrst == 2, "g3_z80_reset", $sformatf("the Z80 left reset %0d times", n_zrst));

        if (failures != 0) $fatal(1, "[md_gate3_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate3_tb] PASS: g3_pass_pc, g3_window, g3_stall, g3_busreq, g3_ym_timer, g3_z80_reset, rom tests 1-9");
        $finish;
    end : RUN

endmodule : md_gate3_tb
`default_nettype wire
