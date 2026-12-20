// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md (Gate 1). The 68000, at MCLK/7 on md_clkgen's enable, boots
//  sw/md_gate1.s from the cartridge model (+ROM=<hex> loads another image) against
//  a stand-in for the cartridge's /TIME region. The I/O region (md_io, Gate 2), Z80
//  space and BUSREQ/RESET (md_zbus, Gate 3) and the VDP (md_vdp, Gate 4) are inside
//  md: the bench checks their decode and timing (no device select, no wait; VDP
//  data-port cycles may wait, which md_vdp_tb covers) and the program checks their
//  data. The Z80 stays in reset. No controller is attached and no interrupt
//  source is enabled; md_gate2_tb covers those. The program checks the map from
//  software and reports through a bench port in unmapped space ($BFFFF0 test id,
//  $BFFFF2 ready delays, $BFFFF4 fail). Independently, a monitor checks every bus cycle
//  against md_map_ref.svh at each bus state (each enabled MCLK edge): region code,
//  device select and offset, the strobe pulses, read data (work RAM against a shadow
//  copy, by byte lane), and /AS held for exactly 5 + 2 x waits bus states, where the
//  waits are the whole CPU clocks the cycle's ready input costs.
//  Named checks:
//    sys_reset_vector   the first four cycles read SSP and PC from $000000-$000006 in
//                       the cartridge, and the next fetches the reset PC
//    sys_pass_pc        the CPU fetches PASS_PC after test 13, with tests 1-13 in order
//    sys_wram_byte_word work RAM read and written by word, even byte and odd byte, every
//                       read matching the shadow copy; TAS leaves it unchanged
//    sys_decode         every cycle's region, select, offset, strobes and data
//    sys_mirror         cycles through work RAM and BUSREQ/RESET mirror copies
//    sys_ready          every cycle's length; cartridge and device delays 0-9 exercised
//    sys_clock          the 68000's bus states fall only on enabled MCLK edges, two per
//                       7 MCLK
//  plus the program's own tests 1-12 (names in TEST_NAME). Failures accumulate; a
//  nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_DELAY = 'hBFFFF2;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int LAST_TEST   = 13;
    localparam int AS_BASE     = 5;             // /AS low states in a zero-wait cycle
    localparam int MAX_CLOCKS  = 2000000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "wram_word", "wram_byte",
        "wram_long_stack", "wram_mirror", "cart_pattern", "z80_decode", "io_decode",
        "ctrl_decode", "time_decode", "vdp_decode", "unmapped", "ready_sweep", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k, ce_fm, ce_z80, ce_psg;
    logic        cart_rd, cart_wr;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [15:1] dev_adr;
    logic [ 1:0] dev_be;
    logic [15:0] dev_dat;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:0] region;
    logic        cart_ready, dev_ready;

    always #9.312 clk = ~clk;                   // 53.693175 MHz master clock

    // Ready inputs: high once /AS has been low for cart_delay (dev_delay) bus states.
    int   cart_delay = 0, dev_delay = 0, as_states = 0;
    always @(posedge clk) if (ce_68k) as_states <= as_n ? 0 : as_states + 1;
    assign cart_ready = (as_states >= cart_delay);
    assign dev_ready  = (as_states >= dev_delay);

    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       ( ce_fm     ),
        .o_ce_z80      ( ce_z80     ), .o_ce_psg      ( ce_psg    ),
        .o_cart_rd     ( cart_rd    ), .o_cart_wr     ( cart_wr   ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( cart_ready ),
        .o_dev_sel     ( dev_sel    ), .o_dev_rd      ( dev_rd    ), .o_dev_wr ( dev_wr ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      ( dev_be    ), .o_dev_dat ( dev_dat ),
        .i_dev_ready   ( dev_ready  ),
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
        .o_mon_ipl_n   (            ),
        .o_mon_as_n    ( as_n       ), .o_mon_rd_wr_n ( rd_wr_n   ),
        .o_mon_uds_n   ( uds_n      ), .o_mon_lds_n   ( lds_n     ),
        .o_mon_adr     ( adr        ), .o_mon_fc      ( fc        ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n    ), .o_mon_region  ( region    ),
        .o_halted      ( halted     )
    );

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate1.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int  failures = 0;
    int  n_cycles = 0;
    int  n_rd [NREG], n_wr [NREG], n_mirror [NREG];
    int  n_late [NREG];                         // Cycles that waited for a ready input
    int  n_wram [2][4];                         // [write][be]
    int  test_id = 0;
    int  test_cycles [LAST_TEST+1];
    bit  passed = 0;
    bit  delay_seen [2][10];                    // [cartridge, device][delay]
    logic [15:0] shadow [0:32767];              // Work RAM as the program wrote it
    logic [ 1:0] shadow_ok [0:32767];           // Lanes written so far {even, odd}
    int  reset_pc;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_tb] FAIL %s: %s (t=%0t, test %0d %s)", name, msg,
                                        $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Clock check: the 68000's outputs change only just after an enabled MCLK edge.
    //-----------------------------------------------------------------------------------
    int   n_ce = 0, n_mclk = 0;
    logic ce_q = 1'b0;
    logic [27:0] bus_q;
    always @(posedge clk) begin : CLOCK_CHECK
        ce_q <= ce_68k;
        if (rst_n) begin
            n_mclk++;
            n_ce += ce_68k;
        end
    end : CLOCK_CHECK
    always @(negedge clk) begin : CHANGE_CHECK
        if (rst_n && !ce_q)
            check({as_n, rd_wr_n, uds_n, lds_n, adr} === bus_q, "sys_clock",
                  "the 68000's bus moved after an MCLK edge without i_ce");
        bus_q = {as_n, rd_wr_n, uds_n, lds_n, adr};
    end : CHANGE_CHECK

    //-----------------------------------------------------------------------------------
    // Bus monitor: one record per /AS assertion, sampled at each bus state's end (an
    // enabled MCLK edge); the one-MCLK strobes are counted at every edge. TAS holds /AS
    // from its read to its write and makes two: the read ends when its data strobes negate,
    // and the write starts when R/W goes low.
    //-----------------------------------------------------------------------------------
    int          len = 0;
    exp_t        e;
    int          c_adr;
    logic [ 2:0] c_fc;
    bit          c_rd, c_sel_ok, c_adr_ok, c_reg_ok;
    logic [ 1:0] c_be;
    logic [15:0] c_dat;
    int          c_rdp, c_wrp, c_cart_wr, c_cart_rd, c_cd, c_dd;
    bit          c_tas = 0;                     // After TAS's read, until /AS negates
    int          n_tas = 0;                     // TAS writes in work RAM

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n && len > 0 && c_rd && uds_n && lds_n) begin
            if (ce_68k) begin
                end_cycle();
                len = 0; c_tas = 1;
            end
        end
        else if (rst_n && !as_n && !(c_tas && rd_wr_n)) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_fc = fc; c_rd = rd_wr_n;
                e = ref_decode(c_adr);
                if (e.region inside {R_IO, R_Z80, R_CTRL, R_VDP}) e.sel = 5'd0;  // Inside md
                c_be = 2'b00; c_rdp = 0; c_wrp = 0; c_cart_wr = 0; c_cart_rd = 0;
                c_sel_ok = 1; c_adr_ok = 1; c_reg_ok = 1;
                c_cd = cart_delay; c_dd = dev_delay;
            end
            c_rdp += dev_rd; c_wrp += dev_wr; c_cart_wr += cart_wr;
            if (ce_68k) begin
                len++;
                c_be  |= {!uds_n, !lds_n};
                c_dat  = dat;
                c_cart_rd += cart_rd;
                if (fc == 3'b111) begin
                    c_reg_ok &= (region == 4'(R_IACK));
                end else begin
                    c_reg_ok &= (region == 4'(e.region));
                    c_sel_ok &= (dev_sel == e.sel);
                    if (e.sel != 0) c_adr_ok &= (dev_adr == e.dadr);
                    if (e.region == R_CART) c_adr_ok &= (cart_adr == 21'(e.off >> 1));
                end
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0; c_tas = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        string       where;
        logic [15:0] want, mask;
        int          w, d, waits;
        where = $sformatf("%s $%06h %s be=%b fc=%0d", RNAME[e.region], c_adr,
                          c_rd ? "rd" : "wr", c_be, c_fc);
        n_cycles++;
        if (test_id <= LAST_TEST) test_cycles[test_id]++;

        // Reset: SSP and PC from the cartridge, then the first fetch at the PC.
        if (n_cycles <= 4) begin
            check(c_rd && c_adr == 2 * (n_cycles - 1) && e.region == R_CART && c_reg_ok,
                  "sys_reset_vector", $sformatf("cycle %0d: %s", n_cycles, where));
            if (n_cycles == 3) reset_pc = int'(c_dat) << 16;
            if (n_cycles == 4) reset_pc |= int'(c_dat);
        end
        if (n_cycles == 5) begin
            check(c_rd && c_fc == 3'b110 && c_adr == reset_pc && e.region == R_CART,
                  "sys_reset_vector", $sformatf("first fetch %s, reset PC $%06h", where, reset_pc));
            $display("[md_tb] check sys_reset_vector: SSP/PC read from the cartridge, first fetch at $%06h",
                     reset_pc);
        end

        if (c_fc == 3'b111) begin
            check(0, "sys_decode", {where, ": unexpected interrupt acknowledge"});
            return;
        end
        check(c_reg_ok, "sys_decode", {where, ": region code"});
        check(c_sel_ok, "sys_decode", {where, ": device select"});
        check(c_adr_ok, "sys_decode", {where, ": device or cartridge address"});

        // Length: the ready input's delay, rounded up to whole CPU clocks of wait.
        d = 0;
        if (e.region == R_CART && c_rd) d = c_cd;
        if (e.sel != 0) d = c_dd;
        waits = (d > 2) ? (d - 1) / 2 : 0;
        // A VDP data-port cycle waits for the FIFO or the prefetch (md_vdp_tb).
        if (!(e.region == R_VDP && (c_adr & 'h1C) == 0))
        check(len == AS_BASE + 2 * waits, "sys_ready",
              $sformatf("%s: /AS low %0d states, want %0d (delay %0d)", where, len,
                        AS_BASE + 2 * waits, d));
        if (e.region == R_CART && c_rd) delay_seen[0][c_cd] = 1;
        if (e.sel != 0) delay_seen[1][c_dd] = 1;
        if (waits > 0) n_late[e.region]++;
        if (e.mirror) n_mirror[e.region]++;

        if (c_rd) begin
            n_rd[e.region]++;
            check(c_rdp == (e.sel != 0) && c_wrp == 0 && c_cart_wr == 0, "sys_decode",
                  $sformatf("%s: read strobes rd %0d wr %0d cart %0d", where, c_rdp, c_wrp, c_cart_wr));
            check((c_cart_rd > 0) == (e.region == R_CART), "sys_decode",
                  {where, ": cartridge read select"});
            mask = {{8{c_be[1]}}, {8{c_be[0]}}};
            if (e.region == R_WRAM) begin
                w = e.off >> 1;
                n_wram[0][c_be]++;
                mask &= {{8{shadow_ok[w][1]}}, {8{shadow_ok[w][0]}}};
                want = shadow[w];
                check(c_be != 0, "sys_wram_byte_word", {where, ": no data strobe"});
                check((c_dat & mask) === (want & mask), "sys_wram_byte_word",
                      $sformatf("%s: read %h, want %h (lanes %b)", where, c_dat, want, c_be));
            end else if (!(e.region inside {R_IO, R_Z80, R_CTRL, R_VDP})) begin
                want = (e.region == R_CART) ? u_rom.r_mem[e.off >> 1] : stub_dat(e.region, e.dadr);
                check((c_dat & mask) === (want & mask), "sys_decode",
                      $sformatf("%s: read %h, want %h", where, c_dat, want));
            end
        end else begin
            n_wr[e.region]++;
            check(c_wrp == (e.sel != 0) && c_rdp == 0 && c_cart_rd == 0 &&
                  c_cart_wr == (e.region == R_CART), "sys_decode",
                  $sformatf("%s: write strobes rd %0d wr %0d cart %0d", where, c_rdp, c_wrp, c_cart_wr));
            if (e.region == R_WRAM) begin
                w = e.off >> 1;
                n_wram[1][c_be]++;
                check(c_be != 0, "sys_wram_byte_word", {where, ": no data strobe"});
                if (c_tas) n_tas++;              // The console ignores it
                else begin
                    if (c_be[1]) shadow[w][15:8] = c_dat[15:8];
                    if (c_be[0]) shadow[w][ 7:0] = c_dat[ 7:0];
                    shadow_ok[w] |= c_be;
                end
            end
            if (c_adr == BENCH_TEST) begin
                check(int'(c_dat) == test_id + 1, "sys_pass_pc",
                      $sformatf("test %0d after test %0d", c_dat, test_id));
                if (test_id > 0)
                    $display("[md_tb] check rom_%s (test %0d) passed, %0d bus cycles",
                             TEST_NAME[test_id], test_id, test_cycles[test_id]);
                test_id = int'(c_dat);
            end
            if (c_adr == BENCH_DELAY) begin
                cart_delay = int'(c_dat[7:4]);
                dev_delay  = int'(c_dat[3:0]);
            end
            if (c_adr == BENCH_FAIL)
                check(0, "rom_test", $sformatf("the program failed test %0d (%s)", c_dat,
                                               (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
        end

        if (c_rd && c_fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "sys_pass_pc",
                  $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        for (int i = 0; i < 32768; i++) begin shadow[i] = 'x; shadow_ok[i] = 2'b00; end
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (100) @(negedge clk);
        check(!halted, "sys_pass_pc", "the 68000 halted");
        check(passed, "sys_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d %s)",
                                               clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[md_tb] check sys_pass_pc: PASS_PC $%06h fetched after test %0d, %0d MCLK, %0d bus cycles",
                     PASS_PC, test_id, clocks, n_cycles);

        check(n_ce * 7 >= n_mclk * 2 - 2 && n_ce * 7 <= n_mclk * 2 + 7, "sys_clock",
              $sformatf("%0d bus states in %0d MCLK, want two per 7", n_ce, n_mclk));
        $display("[md_tb] check sys_clock: %0d bus states in %0d MCLK", n_ce, n_mclk);

        $display("[md_tb] check sys_wram_byte_word: reads word %0d even %0d odd %0d, writes word %0d even %0d odd %0d",
                 n_wram[0][3], n_wram[0][2], n_wram[0][1], n_wram[1][3], n_wram[1][2], n_wram[1][1]);
        check(n_tas == 3, "sys_wram_byte_word", $sformatf("%0d TAS writes seen, want 3", n_tas));
        for (int r = 1; r < 4; r++)
            check(n_wram[0][r] > 0 && n_wram[1][r] > 0, "sys_wram_byte_word",
                  $sformatf("work RAM lane set %b not both read and written", r[1:0]));

        for (int r = R_CART; r <= R_NONE; r++) begin
            $display("[md_tb]   %-5s reads %4d writes %4d mirror copies %3d waited %3d",
                     RNAME[r], n_rd[r], n_wr[r], n_mirror[r], n_late[r]);
            check(n_rd[r] > 0 && n_wr[r] > 0, "sys_decode", {RNAME[r], " not both read and written"});
        end
        check(n_mirror[R_WRAM] > 0 && n_mirror[R_CTRL] > 0, "sys_mirror",
              "a mirror copy was not exercised");
        for (int d = 0; d < 10; d++)
            check(delay_seen[0][d] && delay_seen[1][d], "sys_ready",
                  $sformatf("delay %0d not seen for both the cartridge and a device", d));

        if (failures != 0) $fatal(1, "[md_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_tb] PASS: sys_reset_vector, sys_pass_pc, sys_wram_byte_word, sys_decode, sys_mirror, sys_ready, sys_clock, rom tests 1-12");
        $finish;
    end : RUN

endmodule : md_tb
`default_nettype wire
