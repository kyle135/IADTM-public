// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 4: the LSPC registers and VRAM, the raster counter, the
//  V-blank and timer interrupts, auto-animation, and the palette. The 68000 boots
//  sw/ng_gate4.s (+SROM=<hex> overrides it) on an ng in the 264-line mode; the Z80 runs
//  the idle program. The bench models VRAM and the palette from the 68000's bus cycles
//  and times the LSPC's pulses in master clocks. Named checks:
//    g4_vram        every VRAM read (REG_VRAMADDR, REG_VRAMRW and their mirrors at
//                   offsets 4 and 5) returns the model's word at the model's address;
//                   every modulo read returns the modulo
//    g4_lspcmode    every REG_LSPCMODE read: the line counter and auto-animation counter
//                   ng shows at that moment, the 264-line mode bit, bits 6-4 zero
//    g4_palette     every palette read returns the model's word in the selected bank
//                   (the video port is inside ng since Gate 5: ng_palette_tb checks it,
//                   and ng_gate5_tb through the pixels)
//    g4_frame       frame starts 264 x 384 x 4 = 405,504 master clocks apart; each
//                   V-blank at the first pixel of line $1F0, one per frame
//    g4_timer       in test 5 timer events exactly 4 x 384 x 4 = 6,144 master clocks
//                   apart; in test 6 each event 36,864 master clocks (24 lines) after a
//                   frame start, from the once-a-frame reload in line $1F0
//    g4_iack        each interrupt acknowledge is for the highest pending level; levels
//                   1 and 2 both taken
//    g4_pass_pc     tests 1-10 in order, then PASS_PC
//  plus the program's own tests (names in TEST_NAME). Failures accumulate; a nonzero
//  count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate4_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 10;
    localparam int FRAME_CLK  = 264 * 384 * 4;
    localparam int TIMER5_CLK = 4 * 384 * 4;
    localparam int TIMER6_CLK = 24 * 384 * 4;
    localparam int MAX_CLOCKS = 12000000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "vram_modulo_1", "vram_modulo",
        "line_counter", "vblank_auto_anim", "timer_repeat", "timer_frame_reload",
        "auto_anim_speed", "palette", "timer_stop_mirrors", "done"};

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
    logic [15:0] prom_dat, srom_dat;
    logic [ 7:0] mrom_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:1] irq_pend;
    logic [ 7:0] sys_latch;
    logic [ 8:0] line, hcnt;
    logic        frame_start, lspc_vblank, lspc_timer;
    logic [ 2:0] auto_anim;

    always #20.69 clk = ~clk;

    // P ROM port: acknowledge one clock after each request, the registered read of
    // ng_rom_model, which keeps the bus timing of Gates 1-6.
    logic        prom_req, prom_ack = 1'b0;
    always @(posedge clk) prom_ack <= prom_req;

    // C ROM (Gate 6): no sprite graphics; each row is answered one clock later, blank.
    logic        crom_req, crom_ack = 1'b0;
    always_ff @(posedge clk) crom_ack <= crom_req;

    ng dut (
        .i_clk         ( clk      ), .i_rst_n       ( rst_n    ),
        .o_ce_ym       (          ), .o_ce_pix      (          ), .o_ce_z80 (        ),
        .i_romwait     ( 1'b0     ), .i_pwait       ( 2'd0     ),
        .o_prom_rd     ( prom_rd  ), .o_prom_adr    ( prom_adr ), .i_prom_dat ( prom_dat ),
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
        .o_sys_latch   ( sys_latch),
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
        .o_mon_dtack_n (          ), .o_mon_region  (          ),
        .o_mon_pbank   (          ), .o_mon_fix_late ( ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
        .o_mon_bios_vec(          ), .o_mon_ipl_n   (          ), .o_mon_irq_pend ( irq_pend ),
        .o_mon_rst_n   (          ), .o_mon_wdog_fired (       ),
        .o_mon_line    ( line     ), .o_mon_hcnt    ( hcnt     ), .o_mon_frame_start ( frame_start ),
        .o_mon_lspc_vblank ( lspc_vblank ), .o_mon_lspc_timer ( lspc_timer ),
        .o_mon_auto_anim ( auto_anim ),
        .o_mon_snd_cmd_wr (       ), .o_mon_snd_cmd (          ),
        .o_zmon_adr    (          ), .o_zmon_rdat   (          ), .o_zmon_wdat (         ),
        .o_zmon_m1_n   (          ), .o_zmon_mreq_n (          ), .o_zmon_iorq_n (       ),
        .o_zmon_rd_n   (          ), .o_zmon_wr_n   (          ), .o_zmon_nmi_n (        ),
        .o_zmon_int_n  (          ), .o_zmon_halt_n (          ),
        .o_zmon_wait_n (          ), .o_zmon_reply (        ),
        .o_zmon_banks  (          ), .o_zmon_ym_flags (        ), .o_zmon_ym_tick (      ),
        .o_halted      ( halted   )
    );

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate4.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_idle_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat ));
    always_ff @(posedge clk) mrom_ack <= mrom_req;    // M ROM: ack 1 clock after

    //-----------------------------------------------------------------------------------
    // Models and bookkeeping
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    int          test_id = 0;
    bit          passed = 0;
    longint      clk_n = 0;
    logic [15:0] vram [0:65535];
    bit          vram_ok [0:65535];
    logic [15:0] m_vadr = 0, m_vmod = 0;
    logic [15:0] pal [2][4096];
    bit          pal_ok [2][4096];
    bit          m_latch7 = 0;                  // System latch bit 7 (0: bank 1)
    int          n_vram_rd = 0, n_mode_rd = 0, n_pal_rd = 0, n_iack [4];
    longint      last_fs = -1, last_vb = -1, last_te = -1;
    int          n_frames = 0, n_vb = 0, n_te5 = 0, n_te6 = 0, fs_seen = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_gate4_tb] FAIL %s: %s (t=%0t, test %0d %s)",
                                        name, msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    function automatic int phys(input logic [15:0] a);
        return a[15] ? ('h8000 + int'(a[10:0])) : int'(a[14:0]);
    endfunction

    function automatic int highest(input logic [3:1] p);
        return p[3] ? 3 : (p[2] ? 2 : (p[1] ? 1 : 0));
    endfunction

    //-----------------------------------------------------------------------------------
    // Raster and timer pulses, and the palette video port, every negedge
    //-----------------------------------------------------------------------------------

    always @(negedge clk) begin : VIDEO_MONITOR
        clk_n++;
        if (rst_n) begin
            // The first frame start is the one reset gives; spacing counts from the next.
            if (frame_start) begin
                fs_seen++;
                if (fs_seen > 2) begin
                    check(clk_n - last_fs == FRAME_CLK, "g4_frame",
                          $sformatf("frame of %0d master clocks, want %0d", clk_n - last_fs, FRAME_CLK));
                    n_frames++;
                end
                check(line == 9'h0F8 && hcnt == 0, "g4_frame", "frame start off line $F8");
                last_fs = clk_n;
            end
            if (lspc_vblank) begin
                check(line == 9'h1F0 && hcnt == 0, "g4_frame",
                      $sformatf("V-blank at line $%03h pixel %0d", line, hcnt));
                if (last_vb >= 0) check(clk_n - last_vb == FRAME_CLK, "g4_frame", "V-blank spacing");
                last_vb = clk_n; n_vb++;
            end
            if (lspc_timer) begin
                if (test_id == 5 && last_te >= 0 && n_te5 < 4) begin
                    check(clk_n - last_te == TIMER5_CLK, "g4_timer",
                          $sformatf("timer events %0d clocks apart, want %0d", clk_n - last_te, TIMER5_CLK));
                    n_te5++;
                end
                if (test_id == 6) begin
                    check(clk_n - last_fs == TIMER6_CLK, "g4_timer",
                          $sformatf("timer event %0d clocks after frame start, want %0d",
                                    clk_n - last_fs, TIMER6_CLK));
                    n_te6++;
                end
                last_te = clk_n;
            end
        end
    end : VIDEO_MONITOR

    //-----------------------------------------------------------------------------------
    // 68000 monitor: one record per /AS assertion
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          a68;
    bit          rd68;
    logic [15:0] d68;
    logic [ 1:0] be68;
    logic [ 2:0] fc68;
    logic [ 8:0] line68;
    logic [ 2:0] aa68;

    always @(negedge clk) begin : M68K_MONITOR
        if (rst_n && !as_n) begin
            if (len == 0) begin
                a68 = {adr, 1'b0}; rd68 = rd_wr_n; be68 = 2'b00; fc68 = fc;
            end
            len++;
            be68 |= {!uds_n, !lds_n};
            d68 = dat;
            line68 = line; aa68 = auto_anim;
        end else if (len > 0) begin
            len = 0;
            end_cycle();
        end
    end : M68K_MONITOR

    task automatic end_cycle;
        int          off, w, b, lvl;
        logic [15:0] want;
        if (fc68 == 3'b111) begin
            lvl = (a68 >> 1) & 7;
            check(lvl == highest(irq_pend) && lvl != 0, "g4_iack",
                  $sformatf("acknowledge of level %0d with %b pending", lvl, irq_pend));
            n_iack[lvl & 3]++;
            return;
        end
        // LSPC
        if (a68 >= 'h3C0000 && a68 <= 'h3C000F) begin
            off = (a68 >> 1) & 7;
            if (rd68) begin
                case (off & 3)
                    0, 1: begin
                        if (vram_ok[phys(m_vadr)])
                            check(d68 == vram[phys(m_vadr)], "g4_vram",
                                  $sformatf("VRAM $%04h (offset %0d) reads %h, want %h", m_vadr, off,
                                            d68, vram[phys(m_vadr)]));
                        n_vram_rd++;
                    end
                    2: check(d68 == m_vmod, "g4_vram", $sformatf("modulo reads %h, want %h", d68, m_vmod));
                    default: begin
                        check(d68 == {line68, 3'd0, 1'b0, aa68}, "g4_lspcmode",
                              $sformatf("REG_LSPCMODE %h, want %h", d68, {line68, 3'd0, 1'b0, aa68}));
                        n_mode_rd++;
                    end
                endcase
            end else begin
                case (off)
                    0: m_vadr = d68;
                    1: begin
                        vram[phys(m_vadr)] = d68; vram_ok[phys(m_vadr)] = 1;
                        m_vadr = {m_vadr[15], 15'(m_vadr[14:0] + m_vmod[14:0])};
                    end
                    2: m_vmod = d68;
                    default: ;
                endcase
            end
        end
        // System latch bit 7 (palette bank)
        if (!rd68 && a68 >= 'h3A0000 && a68 <= 'h3A001F && ((a68 >> 1) & 7) == 7)
            m_latch7 = (a68 & 'h10) != 0;
        // Palette
        if (a68 >= 'h400000 && a68 < 'h800000) begin
            w = ((a68 - 'h400000) % 'h2000) >> 1;
            b = !m_latch7;
            if (rd68) begin
                if (pal_ok[b][w])
                    check(d68 == pal[b][w], "g4_palette",
                          $sformatf("palette bank %0d $%03h reads %h, want %h", b, w, d68, pal[b][w]));
                n_pal_rd++;
            end else begin
                if (be68[1]) pal[b][w][15:8] = d68[15:8];
                if (be68[0]) pal[b][w][7:0]  = d68[7:0];
                if (be68 == 2'b11) pal_ok[b][w] = 1;
            end
        end
        // Bench port
        if (!rd68 && a68 == BENCH_TEST) begin
            check(int'(d68) == test_id + 1, "g4_pass_pc", $sformatf("test %0d after %0d", d68, test_id));
            if (test_id > 0) $display("[ng_gate4_tb] check rom_%s (test %0d) passed at clock %0d",
                                      TEST_NAME[test_id], test_id, clk_n);
            test_id = int'(d68);
        end
        if (!rd68 && a68 == BENCH_FAIL)
            check(0, "rom_test", $sformatf("the program failed test %0d (%s)", d68,
                  (d68 <= LAST_TEST) ? TEST_NAME[d68] : "exception"));
        if (rd68 && fc68 == 3'b110 && a68 == PASS_PC) begin
            check(test_id == LAST_TEST, "g4_pass_pc", "PASS_PC fetched early");
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        void'($urandom(32'h4E47_0007));
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(passed, "g4_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed) $display("[ng_gate4_tb] check g4_pass_pc: PASS_PC fetched after test %0d, %0d clocks",
                             test_id, clocks);
        $display("[ng_gate4_tb] check g4_vram: %0d VRAM reads", n_vram_rd);
        $display("[ng_gate4_tb] check g4_lspcmode: %0d REG_LSPCMODE reads", n_mode_rd);
        $display("[ng_gate4_tb] check g4_palette: %0d palette reads", n_pal_rd);
        $display("[ng_gate4_tb] check g4_frame: %0d frames of %0d clocks, %0d V-blanks", n_frames,
                 FRAME_CLK, n_vb);
        $display("[ng_gate4_tb] check g4_timer: %0d repeat periods, %0d frame-start events", n_te5, n_te6);
        $display("[ng_gate4_tb] check g4_iack: level 1 %0d, level 2 %0d, level 3 %0d", n_iack[1],
                 n_iack[2], n_iack[3]);
        check(n_vram_rd > 1000 && n_mode_rd > 1000 && n_pal_rd >= 8, "g4_pass_pc",
              "too few reads");
        check(n_frames >= 8 && n_te5 == 4 && n_te6 == 2, "g4_timer", "too few frames or timer events");
        check(n_iack[1] >= 11 && n_iack[2] >= 7, "g4_iack", "too few interrupts");
        if (failures != 0) $fatal(1, "[ng_gate4_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate4_tb] PASS: g4_vram, g4_lspcmode, g4_palette, g4_frame, g4_timer, g4_iack, g4_pass_pc, rom tests 1-9");
        $finish;
    end : RUN

endmodule : ng_gate4_tb
`default_nettype wire
