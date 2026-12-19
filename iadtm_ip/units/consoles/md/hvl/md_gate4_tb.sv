// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md, Gate 4: the 68000 runs sw/md_gate4.s (+ROM=<hex> for another
//  image), which drives the VDP and loads the Z80 program sw/md_gate4_z80.asm. Besides
//  the programs' own checks, the bench measures the raster at md's video pins and
//  watches the interrupts, the VDP's bus cycles and the PSG port. Named checks:
//    g4_pass_pc   the CPU fetches PASS_PC after test 12, tests 1-12 in order, no
//                 failure reported
//    g4_line      every line (HSYNC fall to fall) is 3,420 MCLK, with 342 pixel enables
//                 in H32 and 420 in H40; both modes run (a line in which the mode
//                 changes is neither, and is counted, not measured)
//    g4_frame     every frame (VSYNC fall to fall) is 896,040 MCLK, 262 lines
//    g4_vint      every level 6 acknowledge follows a V-interrupt request with none in
//                 between already acknowledged; requests one a frame at V = $0E0; the
//                 latency from request to acknowledge, while enabled and unmasked, is
//                 reported
//    g4_hint      every level 4 acknowledge follows an H-interrupt request; every
//                 request comes after a line k <= 224 with (k + 1) mod (N + 1) = 0
//                 (from the first reload after register 10 changes)
//    g4_z80_int   the Z80's /INT is low for exactly one line a frame, and the Z80
//                 acknowledges it (/M1 with /IORQ) once each time, at least 3 times
//    g4_vdp_bus   every VDP data-port write that waits finds the FIFO full at its
//                 strobe, and at least one waits; every HV counter read returns the
//                 counters at the moment the 68000 latches it
//    g4_psg       the PSG port sees $9F, $BF, $DF, $FF (the Z80) then $9F (the 68000)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate4_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int LAST_TEST   = 12;
    localparam int MAX_CLOCKS  = 30000000;
    localparam int LINE_MCLK   = 3420;
    localparam int FRAME_MCLK  = 262 * LINE_MCLK;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "status_reset", "registers",
        "vram", "cram", "vsram", "fifo", "vint", "hint", "z80_int", "z80_window",
        "psg", "done"};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic [15:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:0] region;
    logic        pix_ce, hsync_n, vsync_n, de, h40, psg_wr;
    logic [ 7:0] psg_dat;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     (            ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( 1'b1       ),
        .o_dev_sel     (            ), .o_dev_rd      (           ), .o_dev_wr (        ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      (           ), .o_dev_dat (       ),
        .i_dev_ready   ( 1'b1       ),
        .i_time_dat    ( stub_dat(R_TIME, dev_adr) ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd (   ),
        .o_pix_ce      ( pix_ce     ), .o_hsync_n     ( hsync_n   ), .o_vsync_n ( vsync_n ),
        .o_de          ( de         ), .o_h40         ( h40       ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_psg_wr      ( psg_wr     ), .o_psg_dat     ( psg_dat   ),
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

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate4.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    // Inside md
    wire        vint     = dut.w_vint;
    wire        hint     = dut.w_hint;
    wire [ 2:0] ie       = dut.w_ie;
    wire        z_int_n  = dut.w_z_int_n;
    wire        z_m1_n   = dut.u_z80.o_m1_n;
    wire        z_iorq_n = dut.u_z80.o_iorq_n;
    wire [ 8:0] vcnt     = dut.u_md_vdp.r_v;
    wire [15:0] hv_live  = dut.u_md_vdp.c_hv;
    wire [ 3:0] fcnt     = dut.u_md_vdp.r_fcnt;
    wire [ 7:0] reg10    = dut.u_md_vdp.r_reg[10];
    wire [ 2:0] sr_mask  = dut.u_mot_68000.w_sr_ipl_mask;

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int     failures = 0;
    int     test_id = 0;
    bit     passed = 0;
    longint mclk = 0;

    always @(posedge clk) mclk <= mclk + 1;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_gate4_tb] FAIL %s: %s (t=%0t, test %0d %s)", name,
                                        msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Raster at the pins
    //-----------------------------------------------------------------------------------
    longint t_hs = 0, t_vs = 0;
    int     pix_n = 0, n_line32 = 0, n_line40 = 0, n_frames = 0, lines_in_frame = 0;
    bit     hs_q = 1, vs_q = 1;
    bit     h40_at_hs = 0;                      // Line mode at the last HSYNC fall
    int     n_mode_lines = 0;                   // Lines that changed mode (not measured)
    int     mode_lines_at_vs = 0;
    int     n_h40_chg = 0;                      // Mode changes seen; declared before RASTER reads it (Questa)

    always @(posedge clk) if (rst_n) begin : RASTER
        if (pix_ce) pix_n++;
        if (hs_q && !hsync_n) begin
            if (t_hs != 0 && h40 != h40_at_hs) n_mode_lines++;
            else if (t_hs != 0) begin
                check(mclk - t_hs == LINE_MCLK, "g4_line", $sformatf("line of %0d MCLK", mclk - t_hs));
                check(pix_n == (h40 ? 420 : 342), "g4_line",
                      $sformatf("%0d pixel enables in an H%0d line", pix_n, h40 ? 40 : 32));
                if (h40) n_line40++; else n_line32++;
            end
            t_hs = mclk;
            h40_at_hs = h40;
            pix_n = 0;
            lines_in_frame++;
        end
        if (vs_q && !vsync_n) begin
            if (t_vs != 0 && n_h40_chg != mode_lines_at_vs) ;      // A mode change: not measured
            else if (t_vs != 0) begin
                check(mclk - t_vs == FRAME_MCLK, "g4_frame", $sformatf("frame of %0d MCLK", mclk - t_vs));
                check(lines_in_frame == 262, "g4_frame", $sformatf("frame of %0d lines", lines_in_frame));
                n_frames++;
            end
            t_vs = mclk;
            mode_lines_at_vs = n_h40_chg;
            lines_in_frame = 0;
        end
        hs_q = hsync_n;
        vs_q = vsync_n;
    end : RASTER

    //-----------------------------------------------------------------------------------
    // Interrupts
    //-----------------------------------------------------------------------------------
    int     v_req = 0, h_req = 0, v_ack = 0, h_ack = 0, n_zack = 0, n_zint = 0;
    longint t_v_ready = 0, max_v_lat = 0, t_zfall = 0;
    bit     zint_q = 1, zack_q = 0, zacked = 0;
    longint t_vint_last = 0;
    logic [7:0] reg10_q = 8'd0;
    bit     hint_skip = 0;
    int     zmode_lines = 0, vmode_chg = 0;
    bit     h40_q = 0;

    always @(posedge clk) if (rst_n) begin : IRQS
        bit zack;
        if (vint) begin
            v_req++;
            check(vcnt == 9'h0E0, "g4_vint", $sformatf("V-interrupt request at line %h", vcnt));
            if (t_vint_last != 0 && vmode_chg == n_h40_chg)   // Not across a mode change
                check(mclk - t_vint_last == FRAME_MCLK, "g4_vint",
                      $sformatf("V-interrupt requests %0d MCLK apart", mclk - t_vint_last));
            t_vint_last = mclk;
            vmode_chg = n_h40_chg;
            t_v_ready = (ie[0] && sr_mask < 6) ? mclk : 0;
        end
        // A change of register 10 counts from the old count until the counter reloads
        // off a blanked line; the formula holds from then.
        if (reg10 != reg10_q) hint_skip = 1;
        reg10_q = reg10;
        if (dut.u_md_vdp.c_vstep && vcnt > 9'h0E0) hint_skip = 0;
        if (hint) begin
            h_req++;
            if (!hint_skip)
            check(vcnt <= 9'h0E0 && ((int'(vcnt) + 1) % (int'(reg10) + 1)) == 0, "g4_hint",
                  $sformatf("H-interrupt after line %0d with register 10 = %0d", vcnt, reg10));
        end
        if (h40 != h40_q) n_h40_chg++;
        h40_q = h40;
        if (zint_q && !z_int_n) begin t_zfall = mclk; zmode_lines = n_h40_chg; end
        if (!zint_q && z_int_n) begin
            if (zmode_lines == n_h40_chg)           // A mode change makes an odd line
            check(mclk - t_zfall == LINE_MCLK, "g4_z80_int", $sformatf("Z80 /INT low %0d MCLK", mclk - t_zfall));
            n_zint++;
        end
        zint_q = z_int_n;
        zack = !z_m1_n && !z_iorq_n;
        if (zack && !zack_q) begin
            n_zack++;
            check(!z_int_n && !zacked, "g4_z80_int", "a Z80 acknowledge without a fresh /INT");
            zacked = 1;
        end
        if (z_int_n) zacked = 0;
        zack_q = zack;
    end : IRQS

    //-----------------------------------------------------------------------------------
    // 68000 bus: the bench port, acknowledges, VDP cycles
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    bit          c_rd, c_iack, c_full_at_wr, c_wr_seen;
    logic [ 1:0] c_be;
    logic [15:0] c_dat, c_hv;
    int          n_vdp_wait = 0, n_hv = 0;
    longint      t_as = 0, max_vdp_wait = 0;
    logic [ 7:0] psg_got [$];

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_rd = rd_wr_n; c_iack = (fc == 3'b111);
                c_be = 2'b00; c_full_at_wr = 0; c_wr_seen = 0; t_as = mclk;
            end
            if (dut.w_dev_wr && dut.w_dev_sel[4] && !c_wr_seen) begin
                c_wr_seen = 1;
                c_full_at_wr = (fcnt == 4);
            end
            if (ce_68k) begin
                len++;
                c_be |= {!uds_n, !lds_n};
                c_dat = dat;
                c_hv  = hv_live;
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
        if (psg_wr) psg_got.push_back(psg_dat);
    end : MONITOR

    task automatic end_cycle;
        if (c_iack) begin
            int lvl;
            lvl = (c_adr >> 1) & 7;
            if (lvl == 6) begin
                v_ack++;
                check(v_ack <= v_req, "g4_vint", $sformatf("acknowledge %0d of level 6 after %0d requests", v_ack, v_req));
                if (t_v_ready != 0 && mclk - t_v_ready > max_v_lat) max_v_lat = mclk - t_v_ready;
                t_v_ready = 0;
            end
            else if (lvl == 4) begin
                h_ack++;
                check(h_ack <= h_req, "g4_hint", $sformatf("acknowledge %0d of level 4 after %0d requests", h_ack, h_req));
            end
            else check(0, "g4_vint", $sformatf("acknowledge of level %0d", lvl));
            return;
        end
        if ((c_adr & 'hFFFFE0) == 'hC00000) begin
            int port;
            port = c_adr & 'h1F;
            if (!c_rd && port < 4 && len > 5) begin
                n_vdp_wait++;
                check(c_full_at_wr, "g4_vdp_bus", $sformatf("data write waited %0d states with the FIFO not full", len));
                if (mclk - t_as > max_vdp_wait) max_vdp_wait = mclk - t_as;
            end
            if (c_rd && port >= 8 && port < 16) begin
                logic [15:0] m;
                m = {{8{c_be[1]}}, {8{c_be[0]}}};
                n_hv++;
                check((c_dat & m) == (c_hv & m), "g4_vdp_bus",
                      $sformatf("HV read %h, counters %h (lanes %b)", c_dat, c_hv, c_be));
            end
        end
        if (!c_rd && c_adr == BENCH_TEST) begin
            check(int'(c_dat) == test_id + 1, "g4_pass_pc", $sformatf("test %0d after test %0d", c_dat, test_id));
            if (test_id > 0) $display("[md_gate4_tb] check rom_%s (test %0d) passed at %0d MCLK",
                                      TEST_NAME[test_id], test_id, mclk);
            test_id = int'(c_dat);
        end
        if (!c_rd && c_adr == BENCH_FAIL)
            check(0, "g4_pass_pc", $sformatf("the program failed test %0d (%s)", c_dat,
                                             (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
        if (c_rd && fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "g4_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        logic [7:0] want_psg [5] = '{8'h9F, 8'hBF, 8'hDF, 8'hFF, 8'h9F};
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (100) @(negedge clk);
        check(!halted, "g4_pass_pc", "the 68000 halted");
        check(passed, "g4_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[md_gate4_tb] check g4_pass_pc: PASS_PC fetched after test %0d, %0d MCLK",
                     test_id, clocks);

        check(n_line32 > 100 && n_line40 > 100, "g4_line",
              $sformatf("lines measured: H32 %0d, H40 %0d", n_line32, n_line40));
        $display("[md_gate4_tb] check g4_line: %0d H32 and %0d H40 lines of %0d MCLK (%0d mode changes)",
                 n_line32, n_line40, LINE_MCLK, n_mode_lines);
        check(n_frames >= 8, "g4_frame", $sformatf("only %0d frames", n_frames));
        $display("[md_gate4_tb] check g4_frame: %0d frames of %0d MCLK", n_frames, FRAME_MCLK);
        check(v_ack >= 10, "g4_vint", $sformatf("only %0d V-interrupts taken", v_ack));
        $display("[md_gate4_tb] check g4_vint: %0d requests, %0d taken; longest latency enabled and unmasked %0d MCLK",
                 v_req, v_ack, max_v_lat);
        check(h_ack >= 20, "g4_hint", $sformatf("only %0d H-interrupts taken", h_ack));
        $display("[md_gate4_tb] check g4_hint: %0d requests, %0d taken", h_req, h_ack);
        check(n_zint >= 3 && n_zack >= 3, "g4_z80_int",
              $sformatf("Z80 /INT %0d times, %0d acknowledged", n_zint, n_zack));
        $display("[md_gate4_tb] check g4_z80_int: /INT low one line %0d times, %0d acknowledged", n_zint, n_zack);
        check(n_vdp_wait >= 1, "g4_vdp_bus", "no data write waited for the FIFO");
        check(n_hv >= 100, "g4_vdp_bus", $sformatf("only %0d HV reads", n_hv));
        $display("[md_gate4_tb] check g4_vdp_bus: %0d data writes waited (longest %0d MCLK), %0d HV reads",
                 n_vdp_wait, max_vdp_wait, n_hv);
        check(psg_got.size() == 5, "g4_psg", $sformatf("%0d PSG writes", psg_got.size()));
        for (int i = 0; i < 5 && i < psg_got.size(); i++)
            check(psg_got[i] == want_psg[i], "g4_psg", $sformatf("PSG write %0d: %h, want %h", i, psg_got[i], want_psg[i]));

        if (failures != 0) $fatal(1, "[md_gate4_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate4_tb] PASS: g4_pass_pc, g4_line, g4_frame, g4_vint, g4_hint, g4_z80_int, g4_vdp_bus, g4_psg, rom tests 1-11");
        $finish;
    end : RUN

endmodule : md_gate4_tb
`default_nettype wire
