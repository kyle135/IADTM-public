//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  System bench for md, Gate 7: the 68000 runs sw/md_gate7.s (+ROM=<hex> for another
//  image), which moves data by DMA and reads it back, then uploads Gate 6's five screens
//  by DMA for the bench to compare with the same reference frames. In tests 1 to 3 the
//  cartridge is slow: i_cart_ready comes 1 to 40 MCLK into each read, with junk on the
//  data until then. Named checks:
//    g7_pass_pc   the CPU fetches PASS_PC after the last test, tests in order, no failure
//                 reported
//    g7_frames    all five frames, uploaded by DMA, match the reference pixel for pixel
//    g7_ahead     every pixel shown was drawn for its own line
//    g7_bus       around every transfer: the 68000 starts no bus cycle between the write
//                 that starts it and the VDP taking the bus, stays off the bus until the
//                 VDP gives it back, and the Z80's window never has it at the same time;
//                 the Z80 waited out at least one transfer
//    g7_stall     with the FIFO empty at the start, the bus goes back within 8 MCLK of
//                 the external slot that pops word N - 4; rates and the longest stall
//                 are reported
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate7_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int BENCH_SHOT  = 'hBFFFF8;
    localparam int NSCREENS    = 5;
    localparam int FIRST_SCREEN = 9;            // Test id of screen 0
    localparam int LAST_TEST   = FIRST_SCREEN + NSCREENS;
    localparam int MAX_CLOCKS  = 45000000;
    localparam int LINES       = 224;
    localparam int MAX_PIX     = 320 * LINES;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic        cart_rd, cart_ready;
    logic [15:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic [ 3:0] region;
    logic        pix_ce, de, h40, bd;
    logic [ 3:0] r, g, b;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     ( cart_rd    ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_ready ? cart_dat : 16'hDEAD ),
        .i_cart_ready  ( cart_ready ),
        .o_dev_sel     (            ), .o_dev_rd      (           ), .o_dev_wr (        ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      (           ), .o_dev_dat (       ),
        .i_dev_ready   ( 1'b1       ),
        .i_time_dat    ( stub_dat(R_TIME, dev_adr) ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd ( bd ),
        .o_pix_ce      ( pix_ce     ), .o_hsync_n     (           ), .o_vsync_n (         ),
        .o_de          ( de         ), .o_h40         ( h40       ),
        .o_r           ( r          ), .o_g           ( g         ), .o_b       ( b       ),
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

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate7.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    // Inside the VDP
    wire        vstep    = dut.u_md_vdp.c_vstep;
    wire [ 8:0] v_next   = dut.u_md_vdp.c_v_next;
    wire [ 8:0] vcnt     = dut.u_md_vdp.r_v;
    wire [ 8:0] hcnt     = dut.u_md_vdp.r_h;
    wire        rstart   = dut.u_md_vdp.c_rstart;
    wire        r_idle   = (dut.u_md_vdp.r_rs == 4'd0);
    wire        lb_we    = dut.u_md_vdp.c_lb_we;
    wire        lb_a     = dut.u_md_vdp.c_lb_a;
    wire [ 8:0] lb_x     = dut.u_md_vdp.c_lb_x;
    wire        r_hsa    = (dut.u_md_vdp.r_rs == 5'd1);   // Sprites done, planes begin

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
            if (failures < 40) $display("[md_gate7_tb] FAIL %s: %s (t=%0t, test %0d)", name,
                                        msg, $time, test_id);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Reference frames
    //-----------------------------------------------------------------------------------
    logic [12:0] ref_frame [NSCREENS][1 + MAX_PIX];

    logic [12:0] ref_load [1 + MAX_PIX];

    initial begin : LOAD
        for (int n = 0; n < NSCREENS; n++) begin
            for (int i = 0; i <= MAX_PIX; i++) ref_load[i] = 13'h1FFF;
            $readmemh($sformatf("sw/out/md_gate6_frame%0d.hex", n), ref_load);
            for (int i = 0; i <= MAX_PIX; i++) ref_frame[n][i] = ref_load[i];
        end
    end : LOAD

    //-----------------------------------------------------------------------------------
    // Frame capture: armed by a shot, from the V step to line 0 to the end of line 223
    //-----------------------------------------------------------------------------------
    int  armed = -1, capturing = -1;
    int  cap_pix = 0, cap_bad = 0, cap_w = 0;
    bit  done_frame [NSCREENS];
    int  n_frames_ok = 0;

    always @(posedge clk) if (rst_n) begin : CAPTURE
        if (vstep && v_next == 9'd0 && armed >= 0) begin
            capturing = armed;
            armed = -1;
            cap_pix = 0;
            cap_bad = 0;
            cap_w = int'(ref_frame[capturing][0]);
            check(cap_w == (h40 ? 320 : 256), "g7_frames",
                  $sformatf("frame %0d: the reference is %0d wide, the VDP H%0d", capturing,
                            cap_w, h40 ? 40 : 32));
        end
        if (capturing >= 0 && pix_ce && de) begin
            int i;
            logic [12:0] want, got;
            i = int'(vcnt) * cap_w + int'(hcnt);
            want = ref_frame[capturing][1 + i];
            got = {bd, r, g, b};
            if (i != cap_pix)
                check(0, "g7_frames", $sformatf("frame %0d: pixel %0d (%0d, %0d) out of order",
                                                capturing, cap_pix, hcnt, vcnt));
            if (got != want) begin
                cap_bad++;
                if (cap_bad <= 8)
                    check(0, "g7_frames", $sformatf("frame %0d pixel (%0d, %0d): %h, reference %h",
                                                    capturing, hcnt, vcnt, got, want));
            end
            cap_pix++;
            if (cap_pix == cap_w * LINES) begin
                if (cap_bad == 0) n_frames_ok++;
                else check(0, "g7_frames", $sformatf("frame %0d: %0d of %0d pixels differ",
                                                     capturing, cap_bad, cap_pix));
                $display("[md_gate7_tb] frame %0d (H%0d): %0d pixels, %0d differ, at %0d MCLK",
                         capturing, cap_w == 320 ? 40 : 32, cap_pix, cap_bad, mclk);
                done_frame[capturing] = 1;
                capturing = -1;
            end
        end
    end : CAPTURE

    //-----------------------------------------------------------------------------------
    // The tile engine stays ahead: each buffer entry shown was written since this
    // line's V step
    //-----------------------------------------------------------------------------------
    int     line_id = 0;
    int     wr_a [320], wr_b [320];
    longint t_rstart = 0, max_draw = 0;
    int     n_ahead = 0;
    int     spr_done = -1;                      // The line whose sprites are drawn
    bit     drawing = 0;

    initial for (int i = 0; i < 320; i++) begin wr_a[i] = -1; wr_b[i] = -1; end

    always @(posedge clk) if (rst_n) begin : AHEAD
        if (rstart) begin
            line_id++;
            t_rstart = mclk;
            drawing = 1;
        end
        else if (drawing && r_idle) begin
            drawing = 0;
            if (mclk - t_rstart > max_draw) max_draw = mclk - t_rstart;
        end
        if (r_hsa) spr_done = line_id;
        if (lb_we) begin
            if (lb_a) wr_a[lb_x] = line_id;
            else      wr_b[lb_x] = line_id;
        end
        // From the first V step on (the frame out of reset starts at line 0 undrawn).
        if (pix_ce && de && line_id > 0) begin
            n_ahead++;
            if (spr_done != line_id)
                check(0, "g7_ahead", $sformatf("pixel (%0d, %0d) shown before the line's sprites were drawn",
                                               hcnt, vcnt));
            if (wr_a[hcnt] != line_id || wr_b[hcnt] != line_id)
                check(0, "g7_ahead", $sformatf("pixel (%0d, %0d) shown before it was drawn (A line %0d, B line %0d, now %0d)",
                                               hcnt, vcnt, wr_a[hcnt], wr_b[hcnt], line_id));
        end
    end : AHEAD

    //-----------------------------------------------------------------------------------
    // The slow cartridge (tests 1 to 3)
    //-----------------------------------------------------------------------------------
    int  rd_len = 0, rd_need = 0;
    wire slow = (test_id >= 1) && (test_id <= 3);
    assign cart_ready = !slow || (rd_len >= rd_need);
    always @(posedge clk) begin
        rd_len <= cart_rd ? rd_len + 1 : 0;
        if (!cart_rd) rd_need <= $urandom_range(1, 40);
    end

    //-----------------------------------------------------------------------------------
    // DMA: who has the bus, and for how long
    //-----------------------------------------------------------------------------------
    wire         v_br_n   = dut.w_v_br_n;
    wire         v_own    = dut.w_v_own;
    wire         z_own    = dut.w_m_own;
    wire         z_wait_n = dut.w_z_wait_n;
    wire         cpu_as_n = dut.w_cpu_as_n;
    wire         cpu_off  = dut.w_cpu_off;
    wire         dma_rd   = dut.w_dma_rd;
    wire         slot     = dut.u_md_vdp.o_slot;
    wire         slot_ext = dut.u_md_vdp.o_slot_ext;
    bit          br_l = 1, own_l = 0, as_l = 1, rd_l = 0, ref_q = 0;
    int          n_dma = 0, n_timed = 0, n_as = 0, n_zwait = 0, d_len = 0, d_slots = 0, d_need = 0;
    bit          d_empty = 0, d_two = 0, d_z = 0, d_slow = 0;
    longint      t_br = 0, t_own = 0, t_first = 0, t_last_rd = 0, t_slot = 0, max_stall = 0, max_late = 0;
    int          max_len = 0;

    always @(posedge clk) if (rst_n) begin : DMA_BUS
        if (br_l && !v_br_n) begin
            n_as = 0;
            t_br = mclk;
        end
        if (!v_br_n && as_l && !cpu_as_n) n_as++;
        if (!own_l && v_own) begin              // Taken
            n_dma++;
            check(n_as == 0, "g7_bus", $sformatf("%0d 68000 cycles between the command and the transfer", n_as));
            t_own   = mclk;
            t_first = 0;
            d_len   = int'({dut.u_md_vdp.r_reg[20], dut.u_md_vdp.r_reg[19]});
            d_two   = (dut.u_md_vdp.r_code[2:1] == 2'b00);
            d_empty = (dut.u_md_vdp.r_fcnt == 0);
            d_need  = (d_len - 4) * (d_two ? 2 : 1);
            d_slots = 0;
            d_z     = 0;
            d_slow  = slow;
        end
        if (v_own) begin
            check(cpu_off && cpu_as_n, "g7_bus", "the 68000 on the bus during a transfer");
            check(!z_own, "g7_bus", "the Z80's window on the bus during a transfer");
            if (!z_wait_n) d_z = 1;
            if (rd_l && !dma_rd) begin t_last_rd = mclk; if (t_first == 0) t_first = mclk; end
            if (slot_ext && t_first != 0 && mclk > t_first && !(ref_q && !d_two)) begin
                d_slots++;
                if (d_slots == d_need) t_slot = mclk;
            end
        end
        if (own_l && !v_own) begin              // Given back
            if (d_z) n_zwait++;
            if (d_empty && !d_slow && d_len > 4) begin
                longint want;
                want = (t_slot > t_last_rd) ? t_slot : t_last_rd;
                n_timed++;
                check(d_slots >= d_need && mclk - want <= 8, "g7_stall",
                      $sformatf("%0d words: bus back %0d MCLK after its slot (%0d slots, want %0d)",
                                d_len, mclk - want, d_slots, d_need));
                if (mclk - want > max_late) max_late = mclk - want;
                if (mclk - t_br > max_stall) begin max_stall = mclk - t_br; max_len = d_len; end
            end
        end
        if (slot) ref_q = !slot_ext && (vcnt >= 9'h0E0 || !dut.u_md_vdp.r_reg[1][6]);
        br_l = v_br_n; own_l = v_own; as_l = cpu_as_n; rd_l = dma_rd;
    end : DMA_BUS

    //-----------------------------------------------------------------------------------
    // 68000 bus: the bench port
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr;
    bit          c_rd;
    logic [15:0] c_dat;

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_rd = rd_wr_n;
            end
            if (ce_68k) begin
                len++;
                c_dat = dat;
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        if (fc == 3'b111) return;
        if (!c_rd && c_adr == BENCH_TEST) begin
            check(int'(c_dat) == test_id + 1, "g7_pass_pc", $sformatf("test %0d after test %0d", c_dat, test_id));
            if (test_id > 0 && test_id < FIRST_SCREEN)
                $display("[md_gate7_tb] check rom test %0d passed at %0d MCLK", test_id, mclk);
            test_id = int'(c_dat);
        end
        if (!c_rd && c_adr == BENCH_SHOT) begin
            check(int'(c_dat) == test_id - FIRST_SCREEN && armed < 0 && capturing < 0, "g7_frames",
                  $sformatf("shot %0d during test %0d (armed %0d, capturing %0d)", c_dat, test_id,
                            armed, capturing));
            if (int'(c_dat) < NSCREENS) begin
                check(!done_frame[c_dat], "g7_frames", $sformatf("frame %0d asked for twice", c_dat));
                armed = int'(c_dat);
            end
        end
        if (!c_rd && c_adr == BENCH_FAIL)
            check(0, "g7_pass_pc", $sformatf("the program failed test %0d", c_dat));
        if (c_rd && fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "g7_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int clocks;
        repeat (16) @(negedge clk);
        rst_n = 1'b1;
        clocks = 0;
        while (!passed && failures == 0 && !halted && clocks < MAX_CLOCKS) begin
            @(negedge clk);
            clocks++;
        end
        repeat (100) @(negedge clk);
        check(!halted, "g7_pass_pc", "the 68000 halted");
        check(passed, "g7_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d)",
                                              clocks, test_id));
        if (passed)
            $display("[md_gate7_tb] check g7_pass_pc: PASS_PC fetched after test %0d, %0d MCLK",
                     test_id, clocks);
        check(n_frames_ok == NSCREENS, "g7_frames", $sformatf("%0d of %0d frames matched",
                                                              n_frames_ok, NSCREENS));
        $display("[md_gate7_tb] check g7_frames: %0d of %0d frames match the reference", n_frames_ok, NSCREENS);
        check(n_ahead > 5 * 256 * LINES, "g7_ahead", $sformatf("only %0d pixels checked", n_ahead));
        $display("[md_gate7_tb] check g7_ahead: %0d pixels shown after they were drawn; longest line %0d MCLK to draw",
                 n_ahead, max_draw);
        check(n_dma >= 60 && n_zwait >= 1, "g7_bus", $sformatf("%0d transfers, the Z80 waited in %0d", n_dma, n_zwait));
        $display("[md_gate7_tb] check g7_bus: %0d transfers; the Z80's window waited out %0d of them", n_dma, n_zwait);
        check(n_timed >= 40, "g7_stall", $sformatf("only %0d transfers timed", n_timed));
        $display("[md_gate7_tb] check g7_stall: %0d transfers timed, bus back at most %0d MCLK after its slot; longest stall %0d MCLK (%0d words)",
                 n_timed, max_late, max_stall, max_len);

        if (failures != 0) $fatal(1, "[md_gate7_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate7_tb] PASS: g7_pass_pc, g7_frames, g7_ahead, g7_bus, g7_stall");
        $finish;
    end : RUN

endmodule : md_gate7_tb
`default_nettype wire
