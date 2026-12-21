// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 7, first step: ng_cart's P ROM bank latch and its request
//  and acknowledge port. The 68000 boots sw/ng_gate7.s (+SROM=<hex> overrides it) with
//  ROMWAIT = 1 and PWAIT = 2; the Z80 runs the idle program. The bench's P ROM is 16 MiB
//  computed from the address (word index i holds i[15:0] ^ (i[22:16] << 9)) and answers
//  each request after 1 to 16 clocks, 1 in about a third of them. Named checks:
//    g7_request   one request in every P ROM read cycle, in its first state, and none
//                 elsewhere; never a request while one is outstanding
//    g7_address   every request's word address: A19-A1 in the fixed MiB, and MiB
//                 bank + 1 in the window, the bank modeled from the bus (D2-D0 of a
//                 write to $2FFFF0-$2FFFFF, 0 after reset); o_mon_pbank equals the model
//    g7_dtack     /DTACK in a P ROM read only after the acknowledge and after the wait
//                 states (4 bus states in the fixed MiB with ROMWAIT, 6 in the window
//                 with PWAIT = 2); acknowledges of every delay from 1 to 16 seen
//    g7_data      every P ROM read gives the CPU the requested word, on its byte lanes
//    g7_pass_pc   tests 1-8 in order, then PASS_PC
//  plus the program's own tests (names in TEST_NAME). Failures accumulate; a nonzero
//  count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate7_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 8;
    localparam int ROMWAIT    = 1;
    localparam int PWAIT      = 2;
    localparam int MAX_LAT    = 16;
    localparam int MAX_CLOCKS = 400000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "reset_bank", "every_bank",
        "byte_writes", "ignored_writes", "long_movem", "byte_reads", "fixed_bank", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        prom_rd, srom_rd, mrom_req, pbank_wr;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [15:0] prom_dat = '0, srom_dat;
    logic [ 7:0] mrom_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 2:0] pbank;

    always #20.69 clk = ~clk;

    logic        prom_req, prom_ack = 1'b0;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      (          ), .o_ce_z80 (        ),
        .i_romwait     ( 1'(ROMWAIT) ), .i_pwait    ( 2'(PWAIT) ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    ( pbank_wr ),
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
        .o_mon_pbank   ( pbank    ), .o_mon_fix_late ( ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired (       ),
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

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate7.hex"), .PLUSARG("SROM")) u_srom (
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
            if (failures < 40) $display("[ng_gate7_tb] FAIL %s: %s (t=%0t, test %0d %s)",
                                        name, msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    function automatic logic [15:0] promw(input logic [22:0] i);
        return i[15:0] ^ {i[22:16], 9'd0};
    endfunction

    //-----------------------------------------------------------------------------------
    // P ROM: each request answered after 1-16 clocks
    //-----------------------------------------------------------------------------------
    bit          pend = 1'b0;
    int          cnt = 0;
    logic [22:0] lat_adr;
    int          n_req = 0, n_lat [MAX_LAT+1];

    initial for (int i = 0; i <= MAX_LAT; i++) n_lat[i] = 0;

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
            check(!pend, "g7_request", "a request while one is outstanding");
            l = ($urandom_range(0, 2) == 0) ? 1 : int'($urandom_range(2, MAX_LAT));
            n_lat[l]++;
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
    // 68000 monitor: every clock of each /AS assertion, and one record per cycle
    //-----------------------------------------------------------------------------------
    int          len = 0, n_cyc_req = 0, ack_at = -1, n_prom_cyc = 0, n_data = 0;
    int          a68;
    bit          rd68, prom68, win68;
    logic [15:0] d68;
    logic [ 1:0] be68;
    logic [ 2:0] fc68;
    logic [ 2:0] m_bank = 3'd0;                 // The bank latch, from the bus
    logic [22:0] want_w;                        // The cycle's word index
    int          n_writes_latch = 0;

    always @(negedge clk) begin : M68K_MONITOR
        clk_n++;
        if (rst_n && !as_n) begin
            if (len == 0) begin
                a68 = {adr, 1'b0}; rd68 = rd_wr_n; be68 = 2'b00; fc68 = fc;
                win68  = (a68 >= 'h200000 && a68 < 'h300000);
                prom68 = rd68 && fc68 != 3'b111 && (a68 < 'h100000 || win68) &&
                         !(a68 < 'h80 && dut.o_mon_bios_vec);
                want_w = win68 ? {4'({1'b0, m_bank} + 4'd1), adr[19:1]} : {4'd0, adr[19:1]};
                n_cyc_req = 0; ack_at = -1;
            end
            len++;
            be68 |= {!uds_n, !lds_n};
            d68 = dat;
            if (prom_req) begin
                n_cyc_req++;
                check(prom68 && len == 1, "g7_request",
                      $sformatf("a request in state %0d of a cycle at $%06h", len, a68));
                check(prom_adr[23:1] == want_w, "g7_address",
                      $sformatf("request $%06h for $%06h, want $%06h (bank %0d)",
                                {prom_adr, 1'b0}, a68, {want_w, 1'b0}, m_bank));
            end
            if (prom_ack && ack_at < 0) ack_at = len;
            if (prom68 && !dtack_n) begin
                check(ack_at > 0 && ack_at < len, "g7_dtack",
                      $sformatf("/DTACK in state %0d, acknowledge in state %0d", len, ack_at));
                check(len - 1 >= 2 + 2 * (win68 ? PWAIT : ROMWAIT), "g7_dtack",
                      $sformatf("/DTACK in state %0d at $%06h, before the wait states", len, a68));
            end
        end else if (len > 0) begin
            end_cycle();
            len = 0;
        end else if (rst_n) begin
            check(!prom_req, "g7_request", "a request between cycles");
            // Between cycles, so a latch write has reached both ng_cart and the model.
            check(pbank === m_bank, "g7_address", $sformatf("o_mon_pbank %0d, model %0d", pbank, m_bank));
        end
    end : M68K_MONITOR

    task automatic end_cycle;
        logic [15:0] w;
        if (prom68) begin
            n_prom_cyc++;
            check(n_cyc_req == 1, "g7_request", $sformatf("%0d requests in the read of $%06h", n_cyc_req, a68));
            w = promw(want_w);
            if ((!be68[1] || d68[15:8] == w[15:8]) && (!be68[0] || d68[7:0] == w[7:0]))
                n_data++;
            else
                check(0, "g7_data", $sformatf("read of $%06h gave %h, want %h (lanes %b)", a68, d68, w, be68));
        end
        if (!rd68 && fc68 != 3'b111 && a68 >= 'h2FFFF0 && a68 <= 'h2FFFFF) begin
            m_bank = d68[2:0];
            n_writes_latch++;
        end
        // Bench port
        if (!rd68 && a68 == BENCH_TEST) begin
            check(int'(d68) == test_id + 1, "g7_pass_pc", $sformatf("test %0d after %0d", d68, test_id));
            if (test_id > 0) $display("[ng_gate7_tb] check rom_%s (test %0d) passed at clock %0d",
                                      TEST_NAME[test_id], test_id, clk_n);
            test_id = int'(d68);
        end
        if (!rd68 && a68 == BENCH_FAIL)
            check(0, "rom_test", $sformatf("the program failed test %0d (%s)", d68,
                  (d68 <= LAST_TEST) ? TEST_NAME[d68] : "exception"));
        if (rd68 && fc68 == 3'b110 && a68 == PASS_PC) begin
            check(test_id == LAST_TEST, "g7_pass_pc", "PASS_PC fetched early");
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks, n_lat_seen;
        void'($urandom(32'h4E47_0707));
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(passed, "g7_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed) $display("[ng_gate7_tb] check g7_pass_pc: PASS_PC fetched after test %0d, %0d clocks",
                             test_id, clocks);
        n_lat_seen = 0;
        for (int i = 1; i <= MAX_LAT; i++) if (n_lat[i] > 0) n_lat_seen++;
        $display("[ng_gate7_tb] check g7_request: %0d requests in %0d P ROM reads", n_req, n_prom_cyc);
        $display("[ng_gate7_tb] check g7_address: %0d bank latch writes", n_writes_latch);
        $display("[ng_gate7_tb] check g7_dtack: %0d of %0d delays seen (%0d at 1 clock)", n_lat_seen,
                 MAX_LAT, n_lat[1]);
        $display("[ng_gate7_tb] check g7_data: %0d reads right", n_data);
        check(n_req == n_prom_cyc && n_prom_cyc > 250, "g7_request", "requests and reads differ, or too few");
        check(n_lat_seen == MAX_LAT, "g7_dtack", "not every delay seen");
        check(n_writes_latch >= 14, "g7_address", "too few bank latch writes");
        if (failures != 0) $fatal(1, "[ng_gate7_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate7_tb] PASS: g7_request, g7_address, g7_dtack, g7_data, g7_pass_pc, rom tests 1-7");
        $finish;
    end : RUN

endmodule : ng_gate7_tb
`default_nettype wire
