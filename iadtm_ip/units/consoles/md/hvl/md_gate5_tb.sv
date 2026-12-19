// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md, Gate 5: the 68000 runs sw/md_gate5.s (+ROM=<hex> for another
//  image), which sets up five screens from sw/md_gate5_gen.py's data and asks for each
//  to be compared. The bench captures md's RGB and backdrop pins and compares each whole frame with
//  the frame the generator's reference drew (sw/out/md_gate5_frame<n>.hex). Named
//  checks:
//    g5_pass_pc   the CPU fetches PASS_PC after the last screen, screens in order, no
//                 failure reported
//    g5_frames    every screen asked for is captured once, the frame after the request
//                 (line 0 to 223), at the frame's width, and matches the reference pixel
//                 for pixel; all five are
//    g5_ahead     every pixel shown was drawn into both line buffers for its own line
//                 (since the V step to it), so the tile engine stays ahead of the
//                 display; the longest line's drawing time is reported
//    g5_raster    while the ROM's RASTER flag is set, each whole frame has two
//                 H-interrupts, and the split writes have left the FIFO by the V step
//                 to the line they are for (112 and 223)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate5_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int BENCH_SHOT  = 'hBFFFF8;
    localparam int RASTER_FLAG = 'hFF0002;      // The ROM's RASTER word
    localparam int NSCREENS    = 5;
    localparam int LAST_TEST   = NSCREENS + 1;
    localparam int MAX_CLOCKS  = 30000000;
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
        .o_cart_rd     (            ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( 1'b1       ),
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

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate5.hex"), .PLUSARG("ROM")) u_rom (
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
    wire        hint     = dut.w_hint;
    wire [ 3:0] fcnt     = dut.u_md_vdp.r_fcnt;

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
            if (failures < 40) $display("[md_gate5_tb] FAIL %s: %s (t=%0t, test %0d)", name,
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
            $readmemh($sformatf("sw/out/md_gate5_frame%0d.hex", n), ref_load);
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
            check(cap_w == (h40 ? 320 : 256), "g5_frames",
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
                check(0, "g5_frames", $sformatf("frame %0d: pixel %0d (%0d, %0d) out of order",
                                                capturing, cap_pix, hcnt, vcnt));
            if (got != want) begin
                cap_bad++;
                if (cap_bad <= 8)
                    check(0, "g5_frames", $sformatf("frame %0d pixel (%0d, %0d): %h, reference %h",
                                                    capturing, hcnt, vcnt, got, want));
            end
            cap_pix++;
            if (cap_pix == cap_w * LINES) begin
                if (cap_bad == 0) n_frames_ok++;
                else check(0, "g5_frames", $sformatf("frame %0d: %0d of %0d pixels differ",
                                                     capturing, cap_bad, cap_pix));
                $display("[md_gate5_tb] frame %0d (H%0d): %0d pixels, %0d differ, at %0d MCLK",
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
        if (lb_we) begin
            if (lb_a) wr_a[lb_x] = line_id;
            else      wr_b[lb_x] = line_id;
        end
        // From the first V step on (the frame out of reset starts at line 0 undrawn).
        if (pix_ce && de && line_id > 0) begin
            n_ahead++;
            if (wr_a[hcnt] != line_id || wr_b[hcnt] != line_id)
                check(0, "g5_ahead", $sformatf("pixel (%0d, %0d) shown before it was drawn (A line %0d, B line %0d, now %0d)",
                                               hcnt, vcnt, wr_a[hcnt], wr_b[hcnt], line_id));
        end
    end : AHEAD

    //-----------------------------------------------------------------------------------
    // Raster screen: H-interrupts and when the split writes land
    //-----------------------------------------------------------------------------------
    int  n_hint_frame = 0, n_raster_frames = 0, n_late = 0;
    bit  raster_on = 0, raster_full = 0;     // raster_full: this frame began on it
    int  split_writes = 0;

    always @(posedge clk) if (rst_n) begin : RASTER_W
        if (!raster_on) raster_full = 0;
        // A frame's H-interrupts all come before line 224, where the ROM may end the
        // screen: count from line 0 to the V step to line 224.
        if (raster_on && vstep && v_next == 9'd0) begin
            raster_full = 1;
            n_hint_frame = 0;
        end
        if (raster_full && vstep && v_next == 9'h0E0) begin
            check(n_hint_frame == 2, "g5_raster", $sformatf("%0d H-interrupts in a frame", n_hint_frame));
            n_raster_frames++;
            raster_full = 0;
        end
        if (raster_on && hint) n_hint_frame++;
        // The split writes must have reached the VDP (the FIFO empty) by the V step to
        // the line they are for: 112 and 223.
        if (raster_on && vstep && (v_next == 9'd112 || v_next == 9'd223) && n_hint_frame > 0)
            if (fcnt != 0) begin
                n_late++;
                check(0, "g5_raster", $sformatf("FIFO holds %0d at the V step to line %0d", fcnt, v_next));
            end
    end : RASTER_W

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
            check(int'(c_dat) == test_id + 1, "g5_pass_pc", $sformatf("test %0d after test %0d", c_dat, test_id));
            test_id = int'(c_dat);
        end
        if (!c_rd && c_adr == BENCH_SHOT) begin
            check(int'(c_dat) == test_id - 1 && armed < 0 && capturing < 0, "g5_frames",
                  $sformatf("shot %0d during test %0d (armed %0d, capturing %0d)", c_dat, test_id,
                            armed, capturing));
            if (int'(c_dat) < NSCREENS) begin
                check(!done_frame[c_dat], "g5_frames", $sformatf("frame %0d asked for twice", c_dat));
                armed = int'(c_dat);
            end
        end
        if (!c_rd && c_adr == RASTER_FLAG) raster_on = (c_dat != 0);
        if (!c_rd && c_adr == BENCH_FAIL)
            check(0, "g5_pass_pc", $sformatf("the program failed test %0d", c_dat));
        if (c_rd && fc == 3'b110 && c_adr == PASS_PC) begin
            check(test_id == LAST_TEST, "g5_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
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
        check(!halted, "g5_pass_pc", "the 68000 halted");
        check(passed, "g5_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d)",
                                              clocks, test_id));
        if (passed)
            $display("[md_gate5_tb] check g5_pass_pc: PASS_PC fetched after test %0d, %0d MCLK",
                     test_id, clocks);
        check(n_frames_ok == NSCREENS, "g5_frames", $sformatf("%0d of %0d frames matched",
                                                              n_frames_ok, NSCREENS));
        $display("[md_gate5_tb] check g5_frames: %0d of %0d frames match the reference", n_frames_ok, NSCREENS);
        check(n_ahead > 5 * 256 * LINES, "g5_ahead", $sformatf("only %0d pixels checked", n_ahead));
        $display("[md_gate5_tb] check g5_ahead: %0d pixels shown after they were drawn; longest line %0d MCLK to draw",
                 n_ahead, max_draw);
        check(n_raster_frames >= 2, "g5_raster", $sformatf("only %0d raster frames", n_raster_frames));
        $display("[md_gate5_tb] check g5_raster: %0d frames with both H-interrupts, %0d late writes",
                 n_raster_frames, n_late);

        if (failures != 0) $fatal(1, "[md_gate5_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate5_tb] PASS: g5_pass_pc, g5_frames, g5_ahead, g5_raster");
        $finish;
    end : RUN

endmodule : md_gate5_tb
`default_nettype wire
