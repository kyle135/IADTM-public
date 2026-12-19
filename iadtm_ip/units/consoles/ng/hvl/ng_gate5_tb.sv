// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for ng, Gate 5: the fix layer and video output. The 68000 boots
//  sw/ng_gate5.s (+SROM=<hex> overrides it), which loads a palette and a text screen
//  into the fix map; the S ROM model holds sw/out/ng_gate5_srom.hex and answers each
//  row request after 1 to FIX_MAX_LAT clocks (+FIX_MAX_LAT=<n>, default 29, the most
//  ng_fix allows), 1 in about a third of them. Both images, and the two pictures this
//  bench expects, come from sw/ng_gate5_gen.py, which decodes the fix layer with its
//  own code. Named checks:
//    g5_frame_plain  the first frame that starts in test 2 matches
//                    sw/out/ng_gate5_frame0.hex pixel for pixel (320 x 224, 24-bit RGB)
//    g5_frame_shadow the first frame that starts in test 3 (REG_SHADOW set) matches
//                    sw/out/ng_gate5_frame1.hex pixel for pixel
//    g5_sync         every frame from the second on: 264 lines (one horizontal sync pulse
//                    each, 29 pixels wide); vertical sync for the first 8 lines; the
//                    active picture on lines 24-247 after vertical sync starts, pixels
//                    30-349 after horizontal sync starts; RGB 0 outside it
//    g5_pass_pc      tests 1-4 in order, then PASS_PC
//    g5_fix_port     every S ROM request answered with its row's four bytes; never two
//                    outstanding; no late row (o_mon_fix_late); every delay from 1 to
//                    FIX_MAX_LAT seen
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_gate5_tb;

    `include "ng_map_ref.svh"

    localparam int PASS_PC    = 'hC00100;
    localparam int BENCH_TEST = 'hFFFFF0;
    localparam int BENCH_FAIL = 'hFFFFF4;
    localparam int LAST_TEST  = 4;
    localparam int WIDTH      = 320;
    localparam int HEIGHT     = 224;
    localparam int LINE_PIX   = 384;
    localparam int MAX_CLOCKS = 4000000;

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
    logic        fix_late;
    logic [15:0] prom_dat, srom_dat;
    logic [ 7:0] mrom_dat, fix_byte_unused;
    logic [21:1] dev_adr;
    logic        as_n, rd_wr_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic        vce, vde, vhs, vvs;
    logic [ 7:0] vr, vg, vb;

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
        .o_crom_req    ( crom_req ), .o_crom_adr ( ), .i_crom_ack ( crom_ack ), .i_crom_dat ( 64'h0 ),
        .o_vid_ce      ( vce      ), .o_vid_de      ( vde      ), .o_vid_hs   ( vhs      ),
        .o_vid_vs      ( vvs      ), .o_vid_r       ( vr       ), .o_vid_g    ( vg       ),
        .o_vid_b       ( vb       ),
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
        .o_mon_pbank   (          ), .o_mon_fix_late ( fix_late ), .o_mon_spr_late ( ), .o_mon_vrom_late ( ),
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

    ng_rom_model #(.AW(16), .INIT_FILE("sw/out/ng_gate5.hex"), .PLUSARG("SROM")) u_srom (
        .i_clk ( clk ), .i_adr ( srom_adr ), .o_dat ( srom_dat ));
    ng_rom_model #(.AW(20), .PLUSARG("PROM"), .PATTERN(1'b1)) u_prom (
        .i_clk ( clk ), .i_adr ( prom_adr[20:1] ), .o_dat ( prom_dat ));
    ng_rom_model #(.AW(19), .DW(8), .INIT_FILE("sw/out/ng_idle_z80.hex"), .PLUSARG("MROM"),
                   .PATTERN(1'b1)) u_mrom (
        .i_clk ( clk ), .i_adr ( mrom_adr ), .o_dat ( mrom_dat ));
    always_ff @(posedge clk) mrom_ack <= mrom_req;    // M ROM: ack 1 clock after
    ng_rom_model #(.AW(17), .DW(8), .INIT_FILE("sw/out/ng_gate5_srom.hex"), .PLUSARG("FIXROM"))
        u_fixrom (.i_clk ( clk ), .i_adr ( 17'd0 ), .o_dat ( fix_byte_unused ));

    //-----------------------------------------------------------------------------------
    // Expected pictures and bookkeeping
    //-----------------------------------------------------------------------------------
    logic [23:0] want0 [0:WIDTH*HEIGHT-1];     // Plain
    logic [23:0] want1 [0:WIDTH*HEIGHT-1];     // Shadow
    int          failures = 0;
    int          test_id = 0;
    bit          passed = 0;

    initial begin
        $readmemh("sw/out/ng_gate5_frame0.hex", want0);
        $readmemh("sw/out/ng_gate5_frame1.hex", want1);
    end

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_gate5_tb] FAIL %s: %s (t=%0t, test %0d)", name, msg,
                                        $time, test_id);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // S ROM: each row request answered after 1 to FIX_MAX_LAT clocks with the bytes at
    // tile offsets $10, $18, $00 and $08 plus the row (u_fixrom holds the image)
    //-----------------------------------------------------------------------------------
    int          fix_max_lat = 29;
    initial void'($value$plusargs("FIX_MAX_LAT=%d", fix_max_lat));

    function automatic logic [31:0] fix_row(input logic [14:0] a);
        logic [16:0] b;
        b = {a[14:3], 5'd0} + 17'(a[2:0]);
        return {u_fixrom.r_mem[b + 17'h08], u_fixrom.r_mem[b + 17'h00],
                u_fixrom.r_mem[b + 17'h18], u_fixrom.r_mem[b + 17'h10]};
    endfunction

    bit          fix_pend = 1'b0;
    int          fix_cnt = 0, n_fix_req = 0, n_fix_late = 0;
    int          n_fix_lat [1:64];
    logic [14:0] fix_lat_adr;
    initial for (int i = 1; i <= 64; i++) n_fix_lat[i] = 0;

    always @(posedge clk) begin : FIX_ROM
        int l;
        fix_ack <= 1'b0;
        if (fix_pend) begin
            if (fix_cnt == 1) begin
                fix_ack  <= 1'b1;
                fix_dat  <= fix_row(fix_lat_adr);
                fix_pend <= 1'b0;
            end
            fix_cnt <= fix_cnt - 1;
        end
        if (rst_n && fix_req) begin
            check(!fix_pend, "g5_fix_port", "an S ROM request while one is outstanding");
            l = ($urandom_range(0, 2) == 0) ? 1 : int'($urandom_range(2, fix_max_lat));
            n_fix_lat[l]++;
            n_fix_req++;
            if (l == 1) begin
                fix_ack <= 1'b1;
                fix_dat <= fix_row(fix_adr[14:0]);
            end else begin
                fix_pend    <= 1'b1;
                fix_cnt     <= l - 1;
                fix_lat_adr <= fix_adr[14:0];
            end
        end
        if (rst_n && fix_late) begin
            n_fix_late++;
            check(0, "g5_fix_port", "a row came too late (o_mon_fix_late)");
        end
    end : FIX_ROM

    //-----------------------------------------------------------------------------------
    // Video monitor: one sample per o_vid_ce. Positions count from the rising edges of
    // the syncs, so they check the outputs against each other, as a display would.
    //-----------------------------------------------------------------------------------
    int  px_in_line = -1, line_in_frame = -1, frames = 0;
    int  hs_len = 0, vs_lines = 0, de_in_line = 0, de_lines = 0, lines_seen = 0;
    bit  p_hs = 0, p_vs = 0, p_de = 0;
    int  cap = -1;                              // Frame being captured: 0, 1, or none
    int  cap_arm = -1;                          // Capture the next frame as this
    int  cap_n = 0, cap_bad = 0;
    bit  cap_done [2];

    always @(posedge clk) begin : VIDEO_MONITOR
        if (rst_n && vce) begin
            #1;
            // Horizontal: a line starts at the rising edge of o_hs.
            if (vhs && !p_hs) begin
                if (line_in_frame >= 0 && frames >= 1) begin
                    check(px_in_line == LINE_PIX, "g5_sync", $sformatf("line of %0d pixels", px_in_line));
                    check(de_in_line == 0 || de_in_line == WIDTH, "g5_sync",
                          $sformatf("%0d active pixels in a line", de_in_line));
                end
                if (de_in_line == WIDTH) de_lines++;
                px_in_line = 0; de_in_line = 0;
                if (line_in_frame >= 0) line_in_frame++;
                lines_seen++;
                hs_len = 0;
            end
            // Vertical: a frame starts at the rising edge of o_vs (with the line).
            if (vvs && !p_vs) begin
                if (frames >= 1) begin
                    check(line_in_frame == 264, "g5_sync", $sformatf("frame of %0d lines", line_in_frame));
                    check(vs_lines == 8, "g5_sync", $sformatf("vertical sync of %0d lines", vs_lines));
                    check(de_lines == HEIGHT, "g5_sync", $sformatf("%0d active lines", de_lines));
                end
                if (cap >= 0) begin
                    check(cap_n == WIDTH * HEIGHT, cap ? "g5_frame_shadow" : "g5_frame_plain",
                          $sformatf("captured %0d pixels", cap_n));
                    $display("[ng_gate5_tb] check %s: %0d pixels, %0d differ",
                             cap ? "g5_frame_shadow" : "g5_frame_plain", cap_n, cap_bad);
                    cap_done[cap] = (cap_bad == 0 && cap_n == WIDTH * HEIGHT);
                    cap = -1;
                end
                if (cap_arm >= 0) begin cap = cap_arm; cap_arm = -1; cap_n = 0; cap_bad = 0; end
                frames++;
                line_in_frame = 0; vs_lines = 0; de_lines = 0;
            end
            if (vhs) hs_len++;
            if (!vhs && p_hs && frames >= 1)
                check(hs_len == 29, "g5_sync", $sformatf("horizontal sync of %0d pixels", hs_len));
            if (vvs && vhs && !p_hs) vs_lines++;

            if (px_in_line >= 0) begin
                if (vde) begin
                    if (frames >= 1) begin
                        check(px_in_line >= 30 && px_in_line <= 349, "g5_sync",
                              $sformatf("active pixel at %0d after horizontal sync", px_in_line));
                        check(line_in_frame >= 24 && line_in_frame <= 247, "g5_sync",
                              $sformatf("active line %0d after vertical sync", line_in_frame));
                    end
                    de_in_line++;
                    if (cap >= 0 && cap_n < WIDTH * HEIGHT) begin
                        if ({vr, vg, vb} !== (cap ? want1[cap_n] : want0[cap_n])) begin
                            cap_bad++;
                            if (cap_bad <= 10)
                                check(0, cap ? "g5_frame_shadow" : "g5_frame_plain",
                                      $sformatf("pixel (%0d, %0d): %06h, want %06h", cap_n % WIDTH,
                                                cap_n / WIDTH, {vr, vg, vb}, (cap ? want1[cap_n] : want0[cap_n])));
                        end
                        cap_n++;
                    end
                end else if (frames >= 1)
                    check({vr, vg, vb} == 24'h0, "g5_sync", "RGB outside the active picture");
                px_in_line++;
            end
            p_hs = vhs; p_vs = vvs; p_de = vde;
        end
    end : VIDEO_MONITOR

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
                check(int'(d68) == test_id + 1, "g5_pass_pc", $sformatf("test %0d after %0d", d68, test_id));
                test_id = int'(d68);
                if (test_id == 2) cap_arm = 0;
                if (test_id == 3) cap_arm = 1;
                $display("[ng_gate5_tb] test %0d", test_id);
            end
            if (!rd68 && a68 == BENCH_FAIL)
                check(0, "rom_test", $sformatf("the program failed test %0d", d68));
            if (rd68 && fc68 == 3'b110 && a68 == PASS_PC) begin
                check(test_id == LAST_TEST, "g5_pass_pc", "PASS_PC fetched early");
                passed = 1;
            end
        end
    end : M68K_MONITOR

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        void'($urandom(32'h4E47_0505));
        repeat (8) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures < 40 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (40) @(negedge clk);
        check(passed, "g5_pass_pc", $sformatf("PASS_PC not reached in %0d clocks (test %0d)", clocks, test_id));
        check(cap_done[0], "g5_frame_plain", "the plain frame was not captured whole and equal");
        check(cap_done[1], "g5_frame_shadow", "the shadow frame was not captured whole and equal");
        $display("[ng_gate5_tb] check g5_sync: %0d frames, %0d lines", frames, lines_seen);
        begin
            int seen = 0;
            for (int i = 1; i <= fix_max_lat; i++) if (n_fix_lat[i] > 0) seen++;
            $display("[ng_gate5_tb] check g5_fix_port: %0d S ROM requests, %0d of %0d delays seen (%0d at 1 clock), %0d late",
                     n_fix_req, seen, fix_max_lat, n_fix_lat[1], n_fix_late);
            check(seen == fix_max_lat && n_fix_req > 10000, "g5_fix_port", "not every delay seen, or too few requests");
        end
        if (failures != 0) $fatal(1, "[ng_gate5_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_gate5_tb] PASS: g5_frame_plain, g5_frame_shadow, g5_sync, g5_pass_pc, g5_fix_port");
        $finish;
    end : RUN

endmodule : ng_gate5_tb
`default_nettype wire
