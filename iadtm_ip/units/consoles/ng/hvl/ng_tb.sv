// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng (Gate 1). The 68000 boots sw/ng_gate1.s from the system ROM
//  model (plusarg +SROM=<hex> overrides sw/out/ng_gate1.hex), against a pattern P ROM
//  model (+PROM=<hex> to load an image instead) and stand-in devices for the regions of
//  later gates. Since Gate 2 the I/O and system latch regions are ng_io, read with the
//  fixed joypad and status inputs below (ng_gate2_tb checks those devices in depth);
//  since Gate 4 the LSPC and palette are ng_lspc and ng_palette, whose read data the
//  program checks itself (ng_gate4_tb checks them in depth). The program checks the map from software and reports through a bench
//  port in unmapped space ($FFFFF0 test id, $FFFFF2 cartridge wait pins, $FFFFF4 fail).
//  Independently, a monitor checks every bus cycle against ng_map_ref.svh: region code,
//  device select and offset, the strobe pulses, read data (work RAM against a shadow
//  copy, by byte lane), and /AS held for exactly 5 + 2 x waits bus states.
//  Named checks:
//    sys_reset_vector   the first four cycles read SSP and PC from $000000-$000006
//                       through the BIOS vectors, and the next fetches the reset PC
//    sys_pass_pc        the CPU fetches PASS_PC after test 16, with tests 1-16 in order
//    sys_wram_byte_word work RAM read and written by word, even byte and odd byte, every
//                       read matching the shadow copy
//    sys_decode         every cycle's region, select, offset, strobes and data
//    sys_mirror         cycles through work RAM, palette and system ROM mirror copies
//    sys_waits          every cycle's length; ROMWAIT 0-1 and PWAIT 0-3 all exercised
//    sys_vector_swap    REG_SWPROM and REG_SWPBIOS from software
//  plus the program's own tests 1-15 (names in TEST_NAME). Failures accumulate; a
//  nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_WAIT = 'hFFFFF2;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 16;
    localparam int AS_BASE    = 5;              // /AS low states in a zero-wait cycle
    localparam int MAX_CLOCKS = 400000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "wram_word", "wram_byte",
        "wram_long_stack", "wram_mirror", "prom_fixed", "vector_swap", "prom_window",
        "srom_mirror", "io_decode", "sys_latch_decode", "lspc_decode", "palette_mirror",
        "memcard_decode", "unmapped", "romwait_pwait_sweep", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        romwait = 1'b0;
    logic [ 1:0] pwait = 2'd0;
    logic        ce_ym, ce_pix, ce_z80;
    logic        prom_rd, srom_rd, pbank_wr;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [15:0] prom_dat, srom_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic [ 1:0] dev_be;
    logic [15:0] dev_dat;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, bios_vec, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:0] region;

    // ng_io inputs, fixed for this bench (sw/ng_gate1.s test 9 expects these values).
    // The Z80 reply is $00: the M ROM holds the idle program (Gate 3 on).
    localparam logic [7:0] P1_N = 8'hE1, P2_N = 8'hD2, STATUS_A = 8'hC3, REPLY = 8'h00;
    localparam logic [1:0] START_N = 2'b10, SELECT_N = 2'b01;

    logic        mrom_req;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [ 7:0] mrom_dat;

    always #20.69 clk = ~clk;                   // 24.167829 MHz master clock

    // P ROM port: acknowledge one clock after each request, the registered read of
    // ng_rom_model, which keeps the bus timing of Gates 1-6.
    logic        prom_req, prom_ack = 1'b0;
    always @(posedge clk) prom_ack <= prom_req;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       ( ce_ym    ), .o_ce_pix      ( ce_pix   ), .o_ce_z80 ( ce_z80 ),
        .i_romwait     ( romwait  ), .i_pwait       ( pwait    ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    ( pbank_wr ),
        .i_cart_type   ( 2'd0 ), .i_fix_banked ( 1'b0 ),
        .o_srom_rd     ( srom_rd  ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     ( dev_sel  ), .o_dev_rd      ( dev_rd   ), .o_dev_wr   ( dev_wr   ),
        .o_dev_adr     ( dev_adr  ), .o_dev_be      ( dev_be   ), .o_dev_dat  ( dev_dat  ),
        .i_pal         ( 1'b0     ), .o_fixrom_req ( ), .o_fixrom_adr  ( ), .i_fixrom_ack ( 1'b0 ), .i_fixrom_dat ( 32'h0 ),
        .o_crom_req    ( crom_req ), .o_crom_adr ( ), .i_crom_ack ( crom_ack ), .i_crom_dat ( 64'h0 ),
        .o_vid_ce      (          ), .o_vid_de      (          ), .o_vid_hs   (          ),
        .o_vid_vs      (          ), .o_vid_r       (          ), .o_vid_g    (          ),
        .o_vid_b       (          ),
        .o_snd_ssg_tick (         ), .o_snd_ssg   (            ),
        .o_snd_adpcma_tick ( ), .o_snd_adpcma_l ( ), .o_snd_adpcma_r ( ),
        .o_vrom_req ( ), .o_vrom_adr ( ), .i_vrom_ack ( 1'b0 ), .i_vrom_dat ( 8'h00 ),
        .o_snd_adpcmb_tick ( ), .o_snd_adpcmb_l ( ), .o_snd_adpcmb_r ( ),
        .o_snd_fm_tick ( ), .o_snd_fm_l ( ), .o_snd_fm_r ( ),
        .o_snd_tick ( ), .o_snd_l ( ), .o_snd_r ( ),
        .o_vromb_req ( ), .o_vromb_adr ( ), .i_vromb_ack ( 1'b0 ), .i_vromb_dat ( 8'h00 ),
        .o_mon_line    (          ), .o_mon_hcnt    (          ), .o_mon_frame_start (  ),
        .o_mon_lspc_vblank (      ), .o_mon_lspc_timer (       ), .o_mon_auto_anim (    ),
        .i_mcard_dat   ( stub_dat(R_MCARD, dev_adr) ),
        .o_mon_as_n    ( as_n     ), .o_mon_rd_wr_n ( rd_wr_n  ),
        .o_mon_uds_n   ( uds_n    ), .o_mon_lds_n   ( lds_n    ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n  ), .o_mon_region  ( region   ),
        .i_p1_n        ( P1_N     ), .i_p2_n        ( P2_N     ),
        .i_start_n     ( START_N  ), .i_select_n    ( SELECT_N ), .i_status_a ( STATUS_A ),
        .o_p1_out      (          ), .o_p2_out      (          ), .o_crdbank  (          ),
        .o_sys_latch   (          ),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
        .o_mon_snd_cmd_wr (          ), .o_mon_snd_cmd (          ),
        .o_zmon_adr    (          ), .o_zmon_rdat   (          ), .o_zmon_wdat (         ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n (       ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   (          ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .i_irq_vblank  ( 1'b0     ), .i_irq_timer   ( 1'b0     ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
        .o_mon_bios_vec( bios_vec ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired (       ), .o_halted   ( halted   )
    );

    // M ROM: the idle Z80 program (sw/ng_idle_z80.s), so the reply stays $00.
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_idle_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat ));
    always_ff @(posedge clk) mrom_ack <= mrom_req;    // M ROM: ack 1 clock after

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate1.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));

    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int  failures = 0;
    int  n_cycles = 0;
    int  n_rd [NREG], n_wr [NREG], n_mirror [NREG];
    bit  wait_seen [NREG][4];
    int  n_wram [2][4];                         // [write][be]
    int  test_id = 0;
    int  test_cycles [LAST_TEST+1];
    bit  passed = 0;
    int  n_swaps = 0;
    bit  m_bv = 1;                              // The reference's vector latch
    logic [15:0] shadow [0:32767];              // Work RAM as the program wrote it
    logic [ 1:0] shadow_ok [0:32767];           // Lanes written so far {even, odd}
    int  reset_pc;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_tb] FAIL %s: %s (t=%0t, test %0d %s)", name, msg,
                                        $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    function automatic logic [15:0] exp_rdat(input exp_t e);
        case (e.region)
            R_PROM, R_PWIN: exp_rdat = u_prom.r_mem[e.off >> 1];
            R_VEC, R_SROM:  exp_rdat = u_srom.r_mem[e.off >> 1];
            R_IO:           exp_rdat = ref_io_dat(e.dadr, P1_N, P2_N, START_N, SELECT_N,
                                                  STATUS_A, REPLY);
            R_SYS:          exp_rdat = 16'hFFFF;
            R_LSPC, R_PAL:  exp_rdat = 16'hxxxx;  // real devices since Gate 4: the ROM checks them
            default:        exp_rdat = stub_dat(e.region, e.dadr);
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Bus monitor: one record per /AS assertion, sampled at negedges (mid-state)
    //-----------------------------------------------------------------------------------
    int          len = 0;
    exp_t        e;
    int          c_adr;
    logic [ 2:0] c_fc;
    bit          c_rd, c_sel_ok, c_adr_ok, c_reg_ok;
    logic [ 1:0] c_be;
    logic [15:0] c_dat;
    int          c_rdp, c_wrp, c_pbank, c_prom, c_srom;

    always @(negedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0) begin
                c_adr = {adr, 1'b0}; c_fc = fc; c_rd = rd_wr_n;
                e = ref_decode(c_adr, m_bv, romwait, pwait);
                c_be = 2'b00; c_rdp = 0; c_wrp = 0; c_pbank = 0; c_prom = 0; c_srom = 0;
                c_sel_ok = 1; c_adr_ok = 1; c_reg_ok = 1;
            end
            len++;
            c_be  |= {!uds_n, !lds_n};
            c_dat  = dat;
            c_rdp += dev_rd; c_wrp += dev_wr; c_pbank += pbank_wr;
            c_prom += prom_rd; c_srom += srom_rd;
            if (fc == 3'b111) begin
                c_reg_ok &= (region == 4'(R_IACK));
            end else begin
                c_reg_ok &= (region == 4'(e.region));
                c_sel_ok &= (dev_sel == e.sel);
                if (e.sel != 0) c_adr_ok &= (dev_adr == e.dadr);
            end
            if (prom_rd) c_adr_ok &= (prom_adr[23:21] == 3'd0);
        end
        else if (len > 0) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        string       where;
        logic [15:0] want, mask;
        int          w;
        where = $sformatf("%s $%06h %s be=%b fc=%0d", RNAME[e.region], c_adr,
                          c_rd ? "rd" : "wr", c_be, c_fc);
        n_cycles++;
        if (test_id <= LAST_TEST) test_cycles[test_id]++;

        // Reset: SSP and PC through the BIOS vectors, then the first fetch at the PC.
        if (n_cycles <= 4) begin
            check(c_rd && c_adr == 2 * (n_cycles - 1) && e.region == R_VEC && c_reg_ok,
                  "sys_reset_vector", $sformatf("cycle %0d: %s", n_cycles, where));
            if (n_cycles == 3) reset_pc = int'(c_dat) << 16;
            if (n_cycles == 4) reset_pc |= int'(c_dat);
        end
        if (n_cycles == 5) begin
            check(c_rd && c_fc == 3'b110 && c_adr == reset_pc && e.region == R_SROM,
                  "sys_reset_vector", $sformatf("first fetch %s, reset PC $%06h", where, reset_pc));
            $display("[ng_tb] check sys_reset_vector: SSP/PC read through the BIOS vectors, first fetch at $%06h",
                     reset_pc);
        end

        if (c_fc == 3'b111) begin
            check(0, "sys_decode", {where, ": unexpected interrupt acknowledge"});
            return;
        end
        check(c_reg_ok, "sys_decode", {where, ": region code"});
        check(c_sel_ok, "sys_decode", {where, ": device select"});
        check(c_adr_ok, "sys_decode", {where, ": device or P ROM address"});
        check(len == AS_BASE + 2 * e.waits, "sys_waits",
              $sformatf("%s: /AS low %0d states, want %0d", where, len, AS_BASE + 2 * e.waits));
        if (len == AS_BASE + 2 * e.waits) wait_seen[e.region][e.waits] = 1;
        if (e.mirror) n_mirror[e.region]++;

        if (c_rd) begin
            n_rd[e.region]++;
            check(c_rdp == (e.sel != 0) && c_wrp == 0 && c_pbank == 0, "sys_decode",
                  {where, ": read strobes"});
            check((c_prom > 0) == (e.region == R_PROM || e.region == R_PWIN), "sys_decode",
                  {where, ": P ROM select"});
            check((c_srom > 0) == (e.region == R_SROM || e.region == R_VEC), "sys_decode",
                  {where, ": system ROM select"});
            mask = {{8{c_be[1]}}, {8{c_be[0]}}};
            if (e.region == R_WRAM) begin
                w = e.off >> 1;
                n_wram[0][c_be]++;
                mask &= {{8{shadow_ok[w][1]}}, {8{shadow_ok[w][0]}}};
                want = shadow[w];
                check(c_be != 0, "sys_wram_byte_word", {where, ": no data strobe"});
                check((c_dat & mask) === (want & mask), "sys_wram_byte_word",
                      $sformatf("%s: read %h, want %h (lanes %b)", where, c_dat, want, mask[15:14]));
            end else begin
                want = exp_rdat(e);
                if (e.region == R_LSPC || e.region == R_PAL) mask = 16'h0000;
                check((c_dat & mask) === (want & mask), "sys_decode",
                      $sformatf("%s: read %h, want %h", where, c_dat, want));
            end
        end else begin
            n_wr[e.region]++;
            check(c_wrp == (e.sel != 0) && c_rdp == 0 && c_prom == 0 && c_srom == 0 &&
                  c_pbank == (e.region == R_PWIN), "sys_decode", {where, ": write strobes"});
            if (e.region == R_WRAM) begin
                w = e.off >> 1;
                n_wram[1][c_be]++;
                check(c_be != 0, "sys_wram_byte_word", {where, ": no data strobe"});
                if (c_be[1]) shadow[w][15:8] = c_dat[15:8];
                if (c_be[0]) shadow[w][ 7:0] = c_dat[ 7:0];
                shadow_ok[w] |= c_be;
            end
            if (e.region == R_SYS && (e.dadr == 1 || e.dadr == 9)) begin
                m_bv = (e.dadr == 1);
                n_swaps++;
            end
            if (c_adr == BENCH_TEST) begin
                check(int'(c_dat) == test_id + 1, "sys_pass_pc",
                      $sformatf("test %0d after test %0d", c_dat, test_id));
                if (test_id > 0)
                    $display("[ng_tb] check rom_%s (test %0d) passed, %0d bus cycles",
                             TEST_NAME[test_id], test_id, test_cycles[test_id]);
                test_id = int'(c_dat);
            end
            if (c_adr == BENCH_WAIT) begin
                romwait = c_dat[2];
                pwait   = c_dat[1:0];
            end
            if (c_adr == BENCH_FAIL)
                check(0, "rom_test", $sformatf("the program failed test %0d (%s)", c_dat,
                                               (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
        end
        check(bios_vec == m_bv, "sys_vector_swap", {where, ": vector latch"});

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
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(!halted, "sys_pass_pc", "the 68000 halted");
        check(passed, "sys_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s)",
                                               clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[ng_tb] check sys_pass_pc: PASS_PC $%06h fetched after test %0d, %0d clocks, %0d bus cycles",
                     PASS_PC, test_id, clocks, n_cycles);

        $display("[ng_tb] check sys_wram_byte_word: reads word %0d even %0d odd %0d, writes word %0d even %0d odd %0d",
                 n_wram[0][3], n_wram[0][2], n_wram[0][1], n_wram[1][3], n_wram[1][2], n_wram[1][1]);
        for (int r = 0; r < 4; r++)
            if (r != 0) check(n_wram[0][r] > 0 && n_wram[1][r] > 0, "sys_wram_byte_word",
                              $sformatf("work RAM lane set %b not both read and written", r[1:0]));

        for (int r = R_PROM; r <= R_NONE; r++) begin
            $display("[ng_tb]   %-5s reads %4d writes %4d mirror copies %3d waits seen %b%b%b%b",
                     RNAME[r], n_rd[r], n_wr[r], n_mirror[r], wait_seen[r][3], wait_seen[r][2],
                     wait_seen[r][1], wait_seen[r][0]);
            check(n_rd[r] > 0, "sys_decode", {RNAME[r], " never read"});
            if (r != R_VEC) check(n_wr[r] > 0, "sys_decode", {RNAME[r], " never written"});
        end
        check(n_mirror[R_WRAM] > 0 && n_mirror[R_PAL] > 0 && n_mirror[R_SROM] > 0, "sys_mirror",
              "a mirror copy was not exercised");
        check(wait_seen[R_PROM][0] && wait_seen[R_PROM][1], "sys_waits", "ROMWAIT 0/1 not both seen");
        check(wait_seen[R_PWIN][0] && wait_seen[R_PWIN][1] && wait_seen[R_PWIN][2] &&
              wait_seen[R_PWIN][3], "sys_waits", "PWAIT 0-3 not all seen");
        check(wait_seen[R_MCARD][2], "sys_waits", "memory card waits not seen");
        check(n_swaps >= 2, "sys_vector_swap", "the program did not swap the vectors");

        if (failures != 0) $fatal(1, "[ng_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_tb] PASS: sys_reset_vector, sys_pass_pc, sys_wram_byte_word, sys_decode, sys_mirror, sys_waits, sys_vector_swap, rom tests 1-15");
        $finish;
    end : RUN

endmodule : ng_tb
`default_nettype wire
