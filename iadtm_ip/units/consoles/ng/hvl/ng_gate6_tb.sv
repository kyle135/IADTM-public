// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 6: sprites in the whole system. The 68000 boots
//  sw/ng_gate6.s (+SROM=<hex> overrides it), which loads 128 sprites of random control
//  blocks and a band of fix tiles, then runs frames with auto-animation
//  running and stopped. The C ROM answers each row after a random 1-12 clocks (the
//  budget) and the S ROM after 1-29, both from hashed images (the S ROM blank below tile
//  $100), with junk on their buses otherwise. For every active pixel of every frame
//  that starts and ends within test 2 or test 3, the bench draws the fix layer and the
//  sprites from the VRAM it reads out of ng_lspc (the sprite reference is
//  ng_spr_ref.svh, as in ng_sprite_tb) and compares the palette index ng_vout picks:
//  the fix pixel if opaque, else the sprite pixel, else the backdrop ($FFF). Named
//  checks:
//    g6_pixels   every checked pixel's palette index, at least one whole frame with
//                auto-animation running and one with it stopped
//    g6_late     no sprite line late (o_mon_spr_late) and no fix row late
//                (o_mon_fix_late) while the fix layer and the sprites share the slow
//                VRAM port
//    g6_pass_pc  tests 1-4 in order, then PASS_PC
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate6_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC      = 'hC00100;
    localparam int BENCH_TEST   = 'hFFFFF0;
    localparam int BENCH_FAIL   = 'hFFFFF4;
    localparam int LAST_TEST    = 4;
    localparam int MAX_CLOCKS   = 8000000;
    localparam int CROM_MAX_LAT = 12;
    localparam int FIX_MAX_LAT  = 29;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        prom_rd, srom_rd, mrom_req;
    logic [23:1] prom_adr;
    logic [16:1] srom_adr;
    logic [18:0] mrom_adr;
    logic        mrom_ack = 1'b0;
    logic [16:0] fix_adr;
    logic        fix_req, fix_ack = 1'b0;
    logic [31:0] fix_dat = '0;
    logic        fix_late, spr_late;
    logic        crom_req, crom_ack = 1'b0;
    logic [23:0] crom_adr;
    logic [63:0] crom_dat = '0;
    logic [15:0] prom_dat, srom_dat;
    logic [ 7:0] mrom_dat;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, halted, ce_pix;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 8:0] line, hcnt;
    logic [ 2:0] auto_anim;

    always #20.69 clk = ~clk;

    // P ROM port: acknowledge one clock after each request.
    logic        prom_req, prom_ack = 1'b0;
    always @(posedge clk) prom_ack <= prom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      ( ce_pix   ), .o_ce_z80 (        ),
        .i_romwait     ( 1'b0     ), .i_pwait       ( 2'd0     ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
        .o_prom_req    ( prom_req ), .i_prom_ack    ( prom_ack ),
        .o_pbank_wr    (          ),
        .i_cart_type   ( 2'd0 ), .i_fix_banked ( 1'b0 ),
        .o_srom_rd     ( srom_rd  ), .o_srom_adr    ( srom_adr ), .i_srom_dat ( srom_dat ),
        .o_dev_sel     (          ), .o_dev_rd      (          ), .o_dev_wr   (          ),
        .o_dev_adr     ( dev_adr  ), .o_dev_be      (          ), .o_dev_dat  (          ),
        .i_mcard_dat   ( stub_dat(R_MCARD, dev_adr) ),
        .i_p1_n        ( 8'hFF    ), .i_p2_n        ( 8'hFF    ),
        .i_start_n     ( 2'b11    ), .i_select_n    ( 2'b11    ), .i_status_a ( 8'hFF    ),
        .o_p1_out      (          ), .o_p2_out      (          ), .o_crdbank  (          ),
        .o_sys_latch   (          ),
        .o_mrom_req    ( mrom_req ), .o_mrom_adr    ( mrom_adr ), .i_mrom_ack ( mrom_ack ),
        .i_mrom_dat    ( mrom_dat ),
        .i_pal         ( 1'b0     ), .o_fixrom_req ( fix_req ), .o_fixrom_adr  ( fix_adr  ),
        .i_fixrom_ack  ( fix_ack  ), .i_fixrom_dat ( fix_dat ),
        .o_crom_req    ( crom_req ), .o_crom_adr ( crom_adr ), .i_crom_ack ( crom_ack ),
        .i_crom_dat    ( crom_dat ),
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
        .o_mon_uds_n   (          ), .o_mon_lds_n   (          ),
        .o_mon_adr     ( adr      ), .o_mon_fc      ( fc       ), .o_mon_dat ( dat ),
        .o_mon_dtack_n (          ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( fix_late ), .o_mon_spr_late ( spr_late ),
        .o_mon_vrom_late ( ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend (      ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired (       ),
        .o_mon_line    ( line     ), .o_mon_hcnt    ( hcnt     ), .o_mon_frame_start (  ),
        .o_mon_lspc_vblank (      ), .o_mon_lspc_timer (       ), .o_mon_auto_anim ( auto_anim ),
        .o_mon_snd_cmd_wr (       ), .o_mon_snd_cmd (          ),
        .o_zmon_adr    (          ), .o_zmon_rdat   (          ), .o_zmon_wdat (         ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n (       ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   (          ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .o_halted      ( halted   )
    );

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate6.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));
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

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_gate6_tb] FAIL %s: %s (t=%0t, test %0d)", name, msg,
                                        $time, test_id);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom; a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    //-----------------------------------------------------------------------------------
    // Sprite reference, reading ng_lspc's VRAM
    //-----------------------------------------------------------------------------------
    `define NG_SPR_SLOW(a) dut.u_ng_lspc.u_slow_vram.mem[a]
    `define NG_SPR_FAST(a) dut.u_ng_lspc.u_fast_vram.mem[a]
    `define NG_SPR_AA      auto_anim
    `define NG_SPR_AA_OFF  dut.w_auto_anim_off
    `include "ng_spr_ref.svh"

    // S ROM image: hashed bytes, blank below tile $100.
    function automatic logic [7:0] srom_byte(input logic [16:0] b);
        logic [31:0] h;
        h = mix({15'd0, b} ^ 32'h5A5A_0F0F);
        return (b[16:5] < 12'h100) ? 8'h00 : h[7:0];
    endfunction

    // The fix row ng_fix takes: tile bytes $10, $18, $00 and $08 plus the row.
    function automatic logic [31:0] fix_row(input logic [14:0] a);
        logic [16:0] b;
        b = {a[14:3], 5'd0} + 17'(a[2:0]);
        return {srom_byte(b + 17'h08), srom_byte(b + 17'h00), srom_byte(b + 17'h18), srom_byte(b + 17'h10)};
    endfunction

    //-----------------------------------------------------------------------------------
    // C ROM and S ROM ports: random latencies, junk on the bus except at the acknowledge
    //-----------------------------------------------------------------------------------
    int          crom_left = 0, fix_left = 0, n_crom = 0, n_fix = 0, n_spr_late = 0, n_fix_late = 0;
    logic [63:0] crom_q;
    logic [31:0] fix_q;
    bit          crom_seen [1:CROM_MAX_LAT];

    always @(posedge clk) begin : ROM_PORTS
        int lat;
        bit c_ack, f_ack;
        logic [63:0] c_dat;
        logic [31:0] f_dat;
        c_ack = 1'b0; f_ack = 1'b0;
        c_dat = {urand(), urand()};
        f_dat = urand();
        if (rst_n) begin
            if (crom_req) begin
                check(crom_left == 0, "g6_late", "a C ROM request before the last one's acknowledge");
                lat = (urand() % 3 == 0) ? 1 : $urandom_range(1, CROM_MAX_LAT);
                crom_seen[lat] = 1;
                crom_left = lat;
                crom_q = crom_row(crom_adr);
                n_crom++;
            end
            if (crom_left != 0) begin
                crom_left--;
                if (crom_left == 0) begin c_ack = 1'b1; c_dat = crom_q; end
            end
            if (fix_req) begin
                check(fix_left == 0, "g6_late", "an S ROM request before the last one's acknowledge");
                fix_left = (urand() % 3 == 0) ? 1 : $urandom_range(1, FIX_MAX_LAT);
                fix_q = fix_row(fix_adr[14:0]);
                n_fix++;
            end
            if (fix_left != 0) begin
                fix_left--;
                if (fix_left == 0) begin f_ack = 1'b1; f_dat = fix_q; end
            end
            if (spr_late) begin n_spr_late++; check(0, "g6_late", "a sprite line late"); end
            if (fix_late) begin n_fix_late++; check(0, "g6_late", "a fix row late"); end
        end
        crom_ack <= c_ack;
        crom_dat <= c_dat;
        fix_ack  <= f_ack;
        fix_dat  <= f_dat;
    end : ROM_PORTS

    //-----------------------------------------------------------------------------------
    // Pixel check. Frames are checked whole: a frame is checked when the test at its
    // start is 2 or 3 and was already running at the previous frame start.
    //-----------------------------------------------------------------------------------
    int          frame_test = 0, prev_test = 0, frames_checked = 0;
    int          frames_by_test [0:LAST_TEST] = '{default: 0};
    bit          checking = 0;
    int          n_pix = 0, n_spr = 0, n_fixp = 0, bad = 0;
    logic [8:0]  q_line, q_hcnt;
    bit          q_v = 0;
    logic [11:0] fix_buf [320];

    task automatic fix_line(input int s);
        logic [15:0] ent;
        logic [16:0] b;
        logic [7:0]  byt;
        logic [3:0]  nib;
        int          pair_off [4] = '{'h10, 'h18, 'h00, 'h08};
        for (int x = 0; x < 320; x++) begin
            ent = `NG_SPR_SLOW(15'h7000 + 32 * (x / 8) + s / 8);
            b   = {ent[11:0], 5'd0} + 17'(pair_off[(x % 8) / 2]) + 17'(s % 8);
            byt = srom_byte(b);
            nib = (x % 2) ? byt[7:4] : byt[3:0];
            fix_buf[x] = (nib == 4'd0) ? 12'd0 : {4'd0, ent[15:12], nib};
        end
    endtask

    always @(posedge clk) begin : SAMPLE_POS
        q_v    <= rst_n && ce_pix;
        q_line <= line;
        q_hcnt <= hcnt;
    end : SAMPLE_POS

    always @(negedge clk) begin : PIX_CHECK
        bit exp_de;
        logic [11:0] want;
        int x;
        if (q_v) begin
            if (q_line == 9'h0F8 && q_hcnt == 9'd0) begin
                if (checking) begin
                    frames_checked++;
                    frames_by_test[frame_test]++;
                end
                frame_test = test_id;
                checking   = (test_id == 2 || test_id == 3) && (test_id == prev_test);
                prev_test  = test_id;
            end
            if (q_hcnt == 9'd0 && q_line >= 9'h110 && q_line <= 9'h1EF && checking) begin
                ref_line(int'(q_line) - 'h100);
                fix_line(int'(q_line) - 'h100);
            end
            exp_de = (q_line >= 9'h110) && (q_line <= 9'h1EF) && (q_hcnt >= 9'd30) && (q_hcnt <= 9'd349);
            if (checking && exp_de) begin
                x = int'(q_hcnt) - 30;
                want = (fix_buf[x] != 12'd0) ? fix_buf[x] : (ref_buf[x] != 12'd0) ? ref_buf[x] : 12'hFFF;
                n_pix++;
                if (fix_buf[x] != 12'd0) n_fixp++;
                else if (ref_buf[x] != 12'd0) n_spr++;
                if (dut.u_ng_vout.o_pal_idx !== want) begin
                    bad++;
                    if (bad <= 12)
                        check(0, "g6_pixels", $sformatf("line %h x %0d: index %h, want %h (fix %h, sprite %h)",
                              q_line, x, dut.u_ng_vout.o_pal_idx, want, fix_buf[x], ref_buf[x]));
                    else failures++;
                end
            end
        end
    end : PIX_CHECK

    //-----------------------------------------------------------------------------------
    // 68000 monitor: the bench port and PASS_PC
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          a68;
    bit          rd68;
    logic [15:0] d68;
    logic [ 2:0] fc68;

    always @(negedge clk) begin : M68K_MONITOR
        if (rst_n && !as_n) begin
            if (len == 0) begin a68 = {adr, 1'b0}; rd68 = rd_wr_n; fc68 = fc; end
            len++;
            d68 = dat;
        end else if (len > 0) begin
            len = 0;
            if (!rd68 && a68 == BENCH_TEST) begin
                check(int'(d68) == test_id + 1, "g6_pass_pc", $sformatf("test %0d after %0d", d68, test_id));
                test_id = int'(d68);
                $display("[ng_gate6_tb] test %0d", test_id);
            end
            if (!rd68 && a68 == BENCH_FAIL)
                check(0, "rom_test", $sformatf("the program failed test %0d", d68));
            if (rd68 && fc68 == 3'b110 && a68 == PASS_PC) begin
                check(test_id == LAST_TEST, "g6_pass_pc", "PASS_PC fetched early");
                passed = 1;
            end
        end
    end : M68K_MONITOR

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks, seen;
        void'($urandom(32'h4E47_0606));
        build_lo();
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures < 40 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(passed, "g6_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d)", clocks, test_id));
        check(frames_by_test[2] >= 1 && frames_by_test[3] >= 1, "g6_pixels",
              $sformatf("%0d whole frames checked in test 2 and %0d in test 3", frames_by_test[2], frames_by_test[3]));
        check(n_spr > 10000 && n_fixp > 1000, "g6_pixels", "too few sprite or fix pixels seen");
        seen = 0;
        for (int l = 1; l <= CROM_MAX_LAT; l++) if (crom_seen[l]) seen++;
        $display("[ng_gate6_tb] check g6_pixels: %0d frames (%0d auto-animation running, %0d stopped), %0d pixels (%0d fix, %0d sprite), %0d wrong",
                 frames_checked, frames_by_test[2], frames_by_test[3], n_pix, n_fixp, n_spr, bad);
        $display("[ng_gate6_tb] check g6_late: %0d C ROM requests (%0d of %0d latencies seen), %0d S ROM requests, %0d sprite lines and %0d fix rows late",
                 n_crom, seen, CROM_MAX_LAT, n_fix, n_spr_late, n_fix_late);
        $display("[ng_gate6_tb] check g6_pass_pc: PASS_PC after test %0d, %0d clocks", test_id, clocks);
        if (failures != 0) $fatal(1, "[ng_gate6_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate6_tb] PASS: g6_pixels, g6_late, g6_pass_pc");
        $finish;
    end : RUN

    `undef NG_SPR_SLOW
    `undef NG_SPR_FAST
    `undef NG_SPR_AA
    `undef NG_SPR_AA_OFF

endmodule : ng_gate6_tb
`default_nettype wire
