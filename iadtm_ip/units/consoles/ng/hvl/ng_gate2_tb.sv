// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 2: I/O, interrupts and the watchdog. The 68000 boots
//  sw/ng_gate2.s (plusarg +SROM=<hex> overrides sw/out/ng_gate2.hex) on an ng built with
//  a 20,000-clock watchdog period. The program drives the joypad, status and interrupt
//  inputs through a bench port in unmapped space (see the program's header) and checks
//  what software sees; this bench models ng_io, ng_irq and the watchdog from the bus
//  cycles alone and compares them with the hardware. Named checks:
//    g2_io_read      every read of $300000-$39FFFF against ref_io_dat with the inputs
//                    the program set, and $FFFF from the system latches
//    g2_outputs      REG_POUTPUT and REG_CRDBANK against the model after every cycle
//    g2_sound        o_snd_cmd_wr pulses once per REG_SOUND write with D15-D8, with the
//                    byte; the program's four commands, in order
//    g2_latch        the system latch and the vector latch against the model, every cycle
//    g2_irq_pending  the pending levels against the model after every cycle (raised by
//                    the bench port, cleared by REG_IRQACK writes with the byte the
//                    program wrote, by lane)
//    g2_iack         each interrupt acknowledge is for the highest pending level; every
//                    level is taken
//    g2_watchdog     no reset while kicked (tests 1-11); in test 12 the reset starts
//                    exactly PERIOD clocks after the last kick and lasts 32 clocks
//    g2_reset_state  after the watchdog reset: SSP and PC through the BIOS vectors, the
//                    latches and outputs clear, and only level 3 pending
//    g2_pass_pc      tests 1-14 run in order and the CPU fetches PASS_PC
//  plus the program's own tests (names in TEST_NAME). Failures accumulate; a nonzero
//  count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate2_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int BENCH_IN0  = 'hFFFFE0;
    localparam int BENCH_IN1  = 'hFFFFE2;
    localparam int BENCH_IN2  = 'hFFFFE4;
    localparam int BENCH_IRQ  = 'hFFFFE6;
    localparam int LAST_TEST  = 14;
    localparam int WDOG_TEST  = 12;             // The test that lets the watchdog fire
    localparam int PERIOD     = 20000;          // Watchdog period of this build
    localparam int RST_CLOCKS = 32;             // ng_watchdog's default reset length
    localparam int MAX_CLOCKS = 800000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "io_inputs", "io_outputs",
        "sound_command", "system_latch", "irq_level3_reset", "irq_levels", "irq_priority",
        "irq_mask", "irq_ack", "irq_nesting", "watchdog_kicked", "watchdog_fires",
        "after_watchdog", "done"};
    localparam int N_CMDS = 4;
    localparam logic [7:0] SND_CMDS [N_CMDS] = '{8'h11, 8'h22, 8'h33, 8'h44};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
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
    logic [ 2:0] ipl_n;
    logic [ 3:1] irq_pend;
    logic        sys_rst_n, wdog_fired;
    logic [ 2:0] p1_out, p2_out, crdbank;
    logic [ 7:0] sys_latch, snd_cmd;
    logic        snd_cmd_wr;
    // The Z80 runs the idle program (sw/ng_idle_z80.s), so its reply stays $00.
    // Inputs the program sets through the bench port
    logic [ 7:0] p1_n = 8'hFF, p2_n = 8'hFF, status_a = 8'hFF;
    localparam logic [7:0] reply = 8'h00;
    logic [ 1:0] start_n = 2'b11, select_n = 2'b11;
    logic        irq_vblank = 1'b0, irq_timer = 1'b0;

    logic        mrom_req;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [ 7:0] mrom_dat;

    always #20.69 clk = ~clk;

    // P ROM port: acknowledge one clock after each request, the registered read of
    // ng_rom_model, which keeps the bus timing of Gates 1-6.
    logic        prom_req, prom_ack = 1'b0;
    always @(posedge clk) prom_ack <= prom_req;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng #(.WDOG_PERIOD(PERIOD)) dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      (          ), .o_ce_z80 (        ),
        .i_romwait     ( 1'b0     ), .i_pwait       ( 2'd0     ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    ( pbank_wr ),
        .i_cart_type   ( 3'd0 ), .i_fix_banked ( 1'b0 ),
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
        .i_p1_n        ( p1_n     ), .i_p2_n        ( p2_n     ),
        .i_start_n     ( start_n  ), .i_select_n    ( select_n ), .i_status_a ( status_a ),
        .o_p1_out      ( p1_out   ), .o_p2_out      ( p2_out   ), .o_crdbank  ( crdbank  ),
        .o_sys_latch   ( sys_latch),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
        .o_mon_snd_cmd_wr ( snd_cmd_wr ), .o_mon_snd_cmd ( snd_cmd  ),
        .o_zmon_adr    (          ), .o_zmon_rdat   (          ), .o_zmon_wdat (         ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n (       ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   (          ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .i_irq_vblank  ( irq_vblank ), .i_irq_timer ( irq_timer ),
        .o_mon_as_n    ( as_n     ), .o_mon_rd_wr_n ( rd_wr_n  ),
        .o_mon_uds_n   ( uds_n    ), .o_mon_lds_n   ( lds_n    ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n  ), .o_mon_region  ( region   ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
        .o_mon_bios_vec( bios_vec ), .o_mon_ipl_n   ( ipl_n    ), .o_mon_irq_pend ( irq_pend ),
        .o_mon_rst_n   ( sys_rst_n), .o_mon_wdog_fired ( wdog_fired ), .o_halted ( halted )
    );

    // M ROM: the idle Z80 program (sw/ng_idle_z80.s), so the reply stays $00.
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_idle_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat ));
    always_ff @(posedge clk) mrom_ack <= mrom_req;    // M ROM: ack 1 clock after

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate2.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));

    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));

    //-----------------------------------------------------------------------------------
    // Reference model and bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    int          test_id = 0;
    int          test_cycles [LAST_TEST+1];
    bit          passed = 0;
    bit          m_bv = 1;                      // Vector latch
    logic [ 7:0] m_latch = '0;                  // System latch
    logic [ 5:0] m_pout = '0;                   // REG_POUTPUT
    logic [ 2:0] m_crd = '0;                    // REG_CRDBANK
    bit   [ 3:1] m_pend = 3'b100;               // Pending levels
    logic [ 7:0] want_cmds [$];                 // Commands written, from the bus
    logic [ 7:0] got_cmds [$];                  // Commands ng_io gave
    int          n_iack [4];
    int          n_io_rd = 0, n_kicks = 0, n_fires = 0, n_latch_wr = 0, n_out_wr = 0;
    int          n_cycles_since_rst = 0;        // Bus cycles since the last system reset
    int          n_sys_resets = 0;
    longint      clk_n = 0, last_kick = 0, fire_clk = -1;
    int          rst_len = 0, last_rst_len = 0;
    bit          irq_req_v = 0, irq_req_t = 0;  // Pulses to give at the next negedge
    int          reset_pc;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_gate2_tb] FAIL %s: %s (t=%0t, test %0d %s)",
                                        name, msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    function automatic int highest(input bit [3:1] p);
        return p[3] ? 3 : (p[2] ? 2 : (p[1] ? 1 : 0));
    endfunction

    //-----------------------------------------------------------------------------------
    // Monitor: one record per /AS assertion, sampled at negedges (mid-state)
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    logic [ 2:0] c_fc;
    bit          c_rd;
    logic [ 1:0] c_be;
    logic [15:0] c_dat;

    always @(negedge clk) begin : MONITOR
        clk_n++;
        irq_vblank = 1'b0;
        irq_timer  = 1'b0;
        if (irq_req_v || irq_req_t) begin
            irq_vblank = irq_req_v;
            irq_timer  = irq_req_t;
            m_pend    |= {1'b0, irq_req_t, irq_req_v};
            irq_req_v  = 0;
            irq_req_t  = 0;
        end

        // Watchdog: kicks from the bus, the reset from ng.
        if (dev_wr && !as_n && !rd_wr_n && !lds_n && {adr, 1'b0} >= 'h300000 &&
            {adr, 1'b0} <= 'h31FFFF) begin
            last_kick = clk_n;
            n_kicks++;
        end
        if (wdog_fired) begin
            n_fires++;
            fire_clk = clk_n;
            check(test_id == WDOG_TEST, "g2_watchdog", "the watchdog fired while kicked");
            // The kick strobe is seen at the negedge before the posedge that takes it,
            // and the reset starts PERIOD posedges after that one: PERIOD + 1 negedges.
            check(clk_n - last_kick == PERIOD + 1, "g2_watchdog",
                  $sformatf("reset %0d clocks after the clock that took the last kick, want %0d",
                            clk_n - last_kick - 1, PERIOD));
        end
        if (snd_cmd_wr) got_cmds.push_back(snd_cmd);

        if (!sys_rst_n) begin
            // A system reset: the cycle in flight is abandoned and the model resets.
            if (rst_len == 0) n_sys_resets++;
            rst_len++;
            len = 0;
            m_bv = 1; m_latch = '0; m_pout = '0; m_crd = '0; m_pend = 3'b100;
            n_cycles_since_rst = 0;
        end
        else begin
            if (rst_len > 0) last_rst_len = rst_len;
            rst_len = 0;
            if (rst_n && !as_n) begin
                if (len == 0) begin
                    c_adr = {adr, 1'b0}; c_fc = fc; c_rd = rd_wr_n; c_be = 2'b00;
                end
                len++;
                c_be  |= {!uds_n, !lds_n};
                c_dat  = dat;
            end
            else if (len > 0) begin
                end_cycle();
                len = 0;
            end
        end
    end : MONITOR

    // The byte or word the program wrote, as it appears on its own lane(s).
    function automatic logic [15:0] written(input logic [1:0] be, input logic [15:0] d);
        case (be)
            2'b10:   return {8'h00, d[15:8]};
            2'b01:   return {8'h00, d[7:0]};
            default: return d;
        endcase
    endfunction

    task automatic end_cycle;
        string       where;
        exp_t        e;
        logic [15:0] want, mask, w;
        int          lvl;
        e = ref_decode(c_adr, m_bv, 1'b0, 2'd0);
        where = $sformatf("%s $%06h %s be=%b fc=%0d", RNAME[e.region], c_adr,
                          c_rd ? "rd" : "wr", c_be, c_fc);
        n_cycles_since_rst++;
        if (test_id <= LAST_TEST) test_cycles[test_id]++;

        // After every reset: SSP and PC through the BIOS vectors, then the reset PC.
        if (n_cycles_since_rst <= 4) begin
            check(c_rd && c_fc != 3'b111 && c_adr == 2 * (n_cycles_since_rst - 1) &&
                  e.region == R_VEC, n_sys_resets > 1 ? "g2_reset_state" : "g2_pass_pc",
                  $sformatf("vector cycle %0d: %s", n_cycles_since_rst, where));
            if (n_cycles_since_rst == 3) reset_pc = int'(c_dat) << 16;
            if (n_cycles_since_rst == 4) reset_pc |= int'(c_dat);
        end
        if (n_cycles_since_rst == 5) begin
            check(c_rd && c_adr == reset_pc, n_sys_resets > 1 ? "g2_reset_state" : "g2_pass_pc",
                  $sformatf("first fetch %s, reset PC $%06h", where, reset_pc));
            if (n_sys_resets > 1)
                $display("[ng_gate2_tb] check g2_reset_state: rebooted through the BIOS vectors to $%06h after a %0d-clock reset",
                         reset_pc, last_rst_len);
        end

        // Interrupt acknowledge: the level on A3-A1 is the highest pending.
        if (c_fc == 3'b111) begin
            lvl = (c_adr >> 1) & 7;
            check(lvl == highest(m_pend) && lvl != 0, "g2_iack",
                  $sformatf("acknowledge of level %0d with levels %b pending", lvl, m_pend));
            n_iack[lvl & 3]++;
            return;
        end

        if (c_rd) begin
            mask = {{8{c_be[1]}}, {8{c_be[0]}}};
            if (e.region == R_IO) begin
                want = ref_io_dat(e.dadr, p1_n, p2_n, start_n, select_n, status_a, reply);
                check((c_dat & mask) === (want & mask), "g2_io_read",
                      $sformatf("%s: read %h, want %h", where, c_dat, want));
                n_io_rd++;
            end
            if (e.region == R_SYS)
                check((c_dat & mask) === (16'hFFFF & mask), "g2_io_read",
                      $sformatf("%s: read %h, want FFFF", where, c_dat));
        end else begin
            w = written(c_be, c_dat);
            // ng_io's registers
            if (e.region == R_IO && c_be[1] && c_adr >= 'h320000 && c_adr <= 'h33FFFF)
                want_cmds.push_back(c_dat[15:8]);
            if (e.region == R_IO && c_be[0] && c_adr >= 'h380000) begin
                if (((c_adr >> 4) & 7) == 0) m_pout = c_dat[5:0];
                if (((c_adr >> 4) & 7) == 1) m_crd  = c_dat[2:0];
                n_out_wr++;
            end
            if (e.region == R_SYS) begin
                m_latch[(c_adr >> 1) & 7] = (c_adr & 'h10) != 0;
                if (((c_adr >> 1) & 7) == 1) m_bv = (c_adr & 'h10) == 0;
                n_latch_wr++;
            end
            // REG_IRQACK
            if (e.region == R_LSPC && e.dadr == 6) m_pend &= ~{w[0], w[1], w[2]};
            // The bench port
            case (c_adr)
                BENCH_TEST: begin
                    check(int'(c_dat) == test_id + 1, "g2_pass_pc",
                          $sformatf("test %0d after test %0d", c_dat, test_id));
                    if (test_id > 0)
                        $display("[ng_gate2_tb] check rom_%s (test %0d) passed, %0d bus cycles",
                                 TEST_NAME[test_id], test_id, test_cycles[test_id]);
                    test_id = int'(c_dat);
                end
                BENCH_FAIL: check(0, "rom_test", $sformatf("the program failed test %0d (%s)",
                                  c_dat, (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
                BENCH_IN0: begin p1_n = c_dat[15:8]; p2_n = c_dat[7:0]; end
                BENCH_IN1: status_a = c_dat[15:8];
                BENCH_IN2: begin start_n = {c_dat[2], c_dat[0]}; select_n = {c_dat[3], c_dat[1]}; end
                BENCH_IRQ: begin irq_req_v = c_dat[0]; irq_req_t = c_dat[1]; end
                default: ;
            endcase
        end

        check({p2_out, p1_out} == m_pout && crdbank == m_crd, "g2_outputs",
              $sformatf("%s: outputs %h bank %0d, want %h bank %0d", where, {p2_out, p1_out},
                        crdbank, m_pout, m_crd));
        check(sys_latch == m_latch, "g2_latch",
              $sformatf("%s: latch %b, want %b", where, sys_latch, m_latch));
        check(bios_vec == m_bv && sys_latch[1] == !bios_vec, "g2_latch",
              $sformatf("%s: vector latch %0d, want %0d", where, bios_vec, m_bv));
        check(irq_pend == m_pend, "g2_irq_pending",
              $sformatf("%s: pending %b, want %b", where, irq_pend, m_pend));
        if (n_sys_resets > 1 && n_cycles_since_rst == 5)
            check(m_latch == 0 && m_pout == 0 && m_crd == 0 && m_pend == 3'b100 && m_bv,
                  "g2_reset_state", "the model did not reset");

        if (c_rd && c_fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "g2_pass_pc",
                  $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(!halted, "g2_pass_pc", "the 68000 halted");
        check(passed, "g2_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[ng_gate2_tb] check g2_pass_pc: PASS_PC $%06h fetched after test %0d, %0d clocks",
                     PASS_PC, test_id, clocks);

        $display("[ng_gate2_tb] check g2_io_read: %0d I/O reads", n_io_rd);
        check(n_io_rd >= 78, "g2_io_read", "fewer than the program's 6 x 13 I/O reads");
        $display("[ng_gate2_tb] check g2_outputs: %0d writes to the $380000 outputs", n_out_wr);
        check(want_cmds.size() == N_CMDS && got_cmds.size() == N_CMDS,
              "g2_sound", $sformatf("%0d commands on the bus, %0d from ng_io, want %0d",
                                    want_cmds.size(), got_cmds.size(), N_CMDS));
        foreach (SND_CMDS[i])
            if (i < want_cmds.size() && i < got_cmds.size())
                check(want_cmds[i] == SND_CMDS[i] && got_cmds[i] == SND_CMDS[i], "g2_sound",
                      $sformatf("command %0d: bus %h, ng_io %h, want %h", i, want_cmds[i],
                                got_cmds[i], SND_CMDS[i]));
        $display("[ng_gate2_tb] check g2_sound: %0d commands", got_cmds.size());
        $display("[ng_gate2_tb] check g2_latch: %0d latch writes", n_latch_wr);
        $display("[ng_gate2_tb] check g2_iack: level 1 %0d, level 2 %0d, level 3 %0d",
                 n_iack[1], n_iack[2], n_iack[3]);
        check(n_iack[1] > 0 && n_iack[2] > 0 && n_iack[3] > 1, "g2_iack", "a level was never taken");
        check(n_fires == 1, "g2_watchdog", $sformatf("%0d watchdog resets, want 1", n_fires));
        check(last_rst_len == RST_CLOCKS, "g2_watchdog",
              $sformatf("watchdog reset of %0d clocks, want %0d", last_rst_len, RST_CLOCKS));
        $display("[ng_gate2_tb] check g2_watchdog: %0d kicks, reset %0d clocks after the last, %0d clocks long",
                 n_kicks, PERIOD, last_rst_len);
        check(n_sys_resets == 2, "g2_reset_state",
              $sformatf("%0d system resets, want 2 (board, watchdog)", n_sys_resets));

        if (failures != 0) $fatal(1, "[ng_gate2_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate2_tb] PASS: g2_io_read, g2_outputs, g2_sound, g2_latch, g2_irq_pending, g2_iack, g2_watchdog, g2_reset_state, g2_pass_pc, rom tests 1-13");
        $finish;
    end : RUN

endmodule : ng_gate2_tb
`default_nettype wire
