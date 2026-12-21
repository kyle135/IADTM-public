// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 7: a BIOS boots and hands off to a cartridge. The system
//  ROM is an outside image, +SROM=<hex> (make bios_boot_check NGDEVKIT=<dir> gives it
//  ngdevkit's nullbios, built outside this repository); the P ROM is sw/ng_boot_cart.s
//  (+PROM=<hex>), answered after 1 to 4 clocks; the Z80 runs the idle program; ROMWAIT
//  and PWAIT are 1. The LSPC's own VBlank interrupt drives the frames. Named checks:
//    boot_reset    the first fetch after the vectors is at the image's reset PC, in
//                  the system ROM
//    boot_swprom   reads of $000000-$00007F come from the system ROM until the BIOS
//                  writes REG_SWPROM, and from the P ROM after it (o_mon_bios_vec
//                  likewise); the write comes between the two USER calls
//    boot_user     USER ($000122) entered twice: once before REG_SWPROM, once after
//    boot_vblank   at least 3 level 1 acknowledges, all after REG_SWPROM, each followed
//                  by a fetch of the cartridge's VBlank handler (its level 1 vector);
//                  SYSTEM_IO ($C0044A) entered from it; no watchdog reset
//    boot_prom     every P ROM read gives the CPU the image's word, on its byte lanes
//    boot_pass_pc  tests 1-6 in order, then PASS_PC
//  plus the cartridge's own tests (names in TEST_NAME). Failures accumulate; a nonzero
//  count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_boot_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'h001000;
    localparam int USER_PC    = 'h000122;
    localparam int SYSTEM_IO  = 'hC0044A;
    localparam int SWPROM     = 'h3A0013;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 6;
    localparam int VBL_MIN    = 3;
    localparam int MAX_LAT    = 4;
    localparam int MAX_CLOCKS = 4000000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "system_init", "game_entry",
        "vblank", "fix_clear", "lsp_1st", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        srom_rd, mrom_req;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [15:0] prom_dat = '0, srom_dat;
    logic [ 7:0] mrom_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, bios_vec, wdog_fired, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;

    always #20.69 clk = ~clk;

    logic        prom_req, prom_ack = 1'b0;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      (          ), .o_ce_z80 (        ),
        .i_romwait     ( 1'b1     ), .i_pwait       ( 2'd1     ),
        .o_prom_rd     (          ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    (          ),
        .i_cart_type   ( 3'd0 ), .i_fix_banked ( 1'b0 ),
        .o_srom_rd     ( srom_rd  ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     ( dev_sel  ), .o_dev_rd      ( dev_rd   ), .o_dev_wr   ( dev_wr   ),
        .o_dev_adr     ( dev_adr  ), .o_dev_be      (          ), .o_dev_dat  (          ),
        .i_mcard_dat   ( stub_dat(R_MCARD, dev_adr) ),
        .i_p1_n        ( 8'hFF    ), .i_p2_n        ( 8'hFF    ),
        .i_start_n     ( 2'b11    ), .i_select_n    ( 2'b11    ), .i_status_a ( 8'hFF    ),
        .o_p1_out      (          ), .o_p2_out      (          ), .o_crdbank  (          ),
        .o_sys_latch   (          ),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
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
        .i_irq_vblank  ( 1'b0     ), .i_irq_timer   ( 1'b0     ),
        .o_mon_as_n    ( as_n     ), .o_mon_rd_wr_n ( rd_wr_n  ),
        .o_mon_uds_n   ( uds_n    ), .o_mon_lds_n   ( lds_n    ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n  ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
        .o_mon_bios_vec( bios_vec ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired ( wdog_fired ),
        .o_mon_line    (          ), .o_mon_hcnt    (          ), .o_mon_frame_start (  ),
        .o_mon_lspc_vblank (      ), .o_mon_lspc_timer (       ), .o_mon_auto_anim (    ),
        .o_mon_snd_cmd_wr (       ), .o_mon_snd_cmd (          ),
        .o_zmon_adr    (          ), .o_zmon_rdat   (          ), .o_zmon_wdat (         ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n (       ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   (          ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .o_halted      ( halted   )
    );

    ng_rom_model #(.AW(16), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_idle_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat ));
    always_ff @(posedge clk) mrom_ack <= mrom_req;    // M ROM: ack 1 clock after

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    int          test_id = 0;
    bit          passed = 0;
    longint      clk_n = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_boot_tb] FAIL %s: %s (t=%0t, test %0d %s)",
                                        name, msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // P ROM: the first MiB from the image ($FFFF past its end), each request answered
    // after 1-4 clocks
    //-----------------------------------------------------------------------------------
    logic [15:0] r_prom [0:(1<<19)-1];
    string       prom_file;

    initial begin
        for (int i = 0; i < (1 << 19); i++) r_prom[i] = 16'hFFFF;
        if ($value$plusargs("PROM=%s", prom_file)) $readmemh(prom_file, r_prom);
        else $fatal(1, "[ng_boot_tb] FAIL: no +PROM=<hex> cartridge image");
    end

    function automatic logic [15:0] promw(input logic [22:0] i);
        return (i[22:19] == 4'd0) ? r_prom[i[18:0]] : 16'hFFFF;
    endfunction

    bit          pend = 1'b0;
    int          cnt = 0;
    logic [22:0] lat_adr;
    int          n_req = 0;

    always @(posedge clk) begin : PROM
        int l;
        prom_ack <= 1'b0;
        if (pend) begin
            if (cnt == 1) begin
                prom_ack <= 1'b1;
                prom_dat <= promw(lat_adr);
                pend     <= 1'b0;
            end
            cnt <= cnt - 1;
        end
        if (rst_n && prom_req) begin
            check(!pend, "boot_prom", "a request while one is outstanding");
            l = $urandom_range(1, MAX_LAT);
            n_req++;
            if (l == 1) begin
                prom_ack <= 1'b1;
                prom_dat <= promw(prom_adr[23:1]);
            end else begin
                pend    <= 1'b1;
                cnt     <= l - 1;
                lat_adr <= prom_adr[23:1];
            end
        end
    end : PROM

    //-----------------------------------------------------------------------------------
    // 68000 monitor: one record per bus cycle
    //-----------------------------------------------------------------------------------
    int          len = 0, n_cyc_req = 0, n_cyc_srom = 0;
    int          a68;
    bit          rd68, vec68, bios68;
    logic [15:0] d68;
    logic [ 1:0] be68;
    logic [ 2:0] fc68;
    logic [22:0] w68;
    bit          after_vec = 0, first_fetch_seen = 0, swprom_seen = 0, want_handler = 0;
    longint      swprom_at = -1;
    int          reset_pc, vbl_handler;
    int          n_prom_cyc = 0, n_data = 0, n_vec_srom = 0, n_vec_prom = 0;
    int          n_user = 0, n_user_before = 0, n_iack1 = 0, n_handler = 0, n_sysio = 0;

    always @(negedge clk) begin : M68K_MONITOR
        clk_n++;
        if (rst_n && wdog_fired) check(0, "boot_vblank", "the watchdog fired");
        if (rst_n && !as_n) begin
            if (len == 0) begin
                a68 = {adr, 1'b0}; rd68 = rd_wr_n; be68 = 2'b00; fc68 = fc;
                w68 = {4'd0, adr[19:1]};
                vec68  = rd68 && fc68 != 3'b111 && a68 < 'h80;
                bios68 = bios_vec;
                n_cyc_req = 0; n_cyc_srom = 0;
            end
            len++;
            be68 |= {!uds_n, !lds_n};
            d68 = dat;
            if (prom_req) n_cyc_req++;
            if (srom_rd)  n_cyc_srom++;
        end else if (len > 0) begin
            end_cycle();
            len = 0;
        end
    end : M68K_MONITOR

    task automatic end_cycle;
        logic [15:0] w;
        bit          fetch;
        fetch = rd68 && fc68 == 3'b110;
        // boot_reset: the first cycle past the reset vectors is the fetch at the reset PC.
        if (!first_fetch_seen && !(rd68 && a68 < 8)) begin
            first_fetch_seen = 1;
            check(fetch && a68 == reset_pc && n_cyc_srom > 0 && reset_pc >= 'hC00000 &&
                  reset_pc < 'hC20000, "boot_reset",
                  $sformatf("first cycle past the vectors at $%06h (fc %b), reset PC $%06h",
                            a68, fc68, reset_pc));
        end
        // boot_swprom: vector-area reads from the system ROM, then from the P ROM.
        if (vec68) begin
            check(bios68 == !swprom_seen, "boot_swprom",
                  $sformatf("o_mon_bios_vec %0d at $%06h, REG_SWPROM written %0d", bios68, a68,
                            swprom_seen));
            if (!swprom_seen) begin
                n_vec_srom++;
                check(n_cyc_srom > 0 && n_cyc_req == 0, "boot_swprom",
                      $sformatf("read of $%06h before REG_SWPROM not from the system ROM", a68));
            end else begin
                n_vec_prom++;
                check(n_cyc_srom == 0 && n_cyc_req == 1, "boot_swprom",
                      $sformatf("read of $%06h after REG_SWPROM not from the P ROM", a68));
            end
        end
        if (!rd68 && fc68 != 3'b111 && a68 == (SWPROM & ~1) && be68[0]) begin   // odd byte
            check(!swprom_seen && n_user == 1, "boot_swprom",
                  $sformatf("REG_SWPROM written after %0d USER calls (again: %0d)", n_user,
                            swprom_seen));
            swprom_seen = 1;
            swprom_at = clk_n;
        end
        // boot_prom: P ROM reads (the vector area only once mapped to the cartridge).
        if (rd68 && fc68 != 3'b111 && a68 < 'h100000 && !(vec68 && bios68)) begin
            n_prom_cyc++;
            w = promw(w68);
            check(n_cyc_req == 1, "boot_prom",
                  $sformatf("%0d requests in the read of $%06h", n_cyc_req, a68));
            if ((!be68[1] || d68[15:8] == w[15:8]) && (!be68[0] || d68[7:0] == w[7:0]))
                n_data++;
            else
                check(0, "boot_prom", $sformatf("read of $%06h gave %h, want %h (lanes %b)",
                                                a68, d68, w, be68));
        end
        // boot_user, boot_vblank
        if (fetch && a68 == USER_PC) begin
            n_user++;
            if (!swprom_seen) n_user_before++;
        end
        if (fc68 == 3'b111 && a68[3:1] == 3'd1) begin
            n_iack1++;
            check(swprom_seen, "boot_vblank", "a level 1 acknowledge before REG_SWPROM");
            check(!want_handler, "boot_vblank", "two acknowledges without the handler between");
            want_handler = 1;
        end
        if (fetch && a68 == vbl_handler) begin
            check(want_handler, "boot_vblank", "the VBlank handler fetched without an interrupt");
            want_handler = 0;
            n_handler++;
        end
        if (fetch && a68 == SYSTEM_IO) n_sysio++;
        // Bench port
        if (!rd68 && a68 == BENCH_TEST) begin
            check(int'(d68) == test_id + 1, "boot_pass_pc", $sformatf("test %0d after %0d", d68, test_id));
            if (test_id > 0) $display("[ng_boot_tb] check cart_%s (test %0d) passed at clock %0d",
                                      TEST_NAME[test_id], test_id, clk_n);
            test_id = int'(d68);
        end
        if (!rd68 && a68 == BENCH_FAIL)
            check(0, "cart_test", $sformatf("the cartridge failed test %0d (%s)", d68,
                  (d68 <= LAST_TEST) ? TEST_NAME[d68] : (d68 == 'hE1) ? "USER request" :
                  "exception"));
        if (fetch && a68 == PASS_PC) begin
            check(test_id == LAST_TEST, "boot_pass_pc", "PASS_PC fetched early");
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        void'($urandom(32'h4E47_0708));
        repeat (2) @(negedge clk);
        reset_pc    = int'({u_srom.r_mem[2], u_srom.r_mem[3]});
        vbl_handler = int'({r_prom['h32], r_prom['h33]});
        $display("[ng_boot_tb] system ROM reset PC $%06h; cartridge VBlank handler $%06h",
                 reset_pc, vbl_handler);
        repeat (6) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(!halted, "boot_pass_pc", "the 68000 halted");
        check(passed, "boot_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s)",
                                                clocks, test_id, TEST_NAME[test_id]));
        if (passed) $display("[ng_boot_tb] check boot_pass_pc: PASS_PC fetched after test %0d, %0d clocks",
                             test_id, clocks);
        $display("[ng_boot_tb] check boot_swprom: REG_SWPROM at clock %0d; %0d vector reads from the system ROM, %0d from the P ROM",
                 swprom_at, n_vec_srom, n_vec_prom);
        $display("[ng_boot_tb] check boot_user: %0d USER calls, %0d before REG_SWPROM", n_user, n_user_before);
        $display("[ng_boot_tb] check boot_vblank: %0d level 1 acknowledges, %0d handler entries, %0d SYSTEM_IO calls",
                 n_iack1, n_handler, n_sysio);
        $display("[ng_boot_tb] check boot_prom: %0d requests, %0d P ROM reads right of %0d", n_req,
                 n_data, n_prom_cyc);
        check(swprom_seen && n_vec_srom >= 4 && n_vec_prom >= VBL_MIN, "boot_swprom",
              "REG_SWPROM not written, or too few vector-area reads on either side");
        check(n_user == 2 && n_user_before == 1, "boot_user", "USER not entered once on each side of REG_SWPROM");
        check(n_iack1 >= VBL_MIN && n_handler >= n_iack1 - 1 && n_sysio >= VBL_MIN, "boot_vblank",
              "too few VBlank interrupts, handler entries or SYSTEM_IO calls");
        check(n_req == n_prom_cyc && n_prom_cyc > 500, "boot_prom", "requests and reads differ, or too few");
        if (failures != 0) $fatal(1, "[ng_boot_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_boot_tb] PASS: boot_reset, boot_swprom, boot_user, boot_vblank, boot_prom, boot_pass_pc, cartridge tests 1-5");
        $finish;
    end : RUN

endmodule : ng_boot_tb
`default_nettype wire
