// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for md, Gate 2: the 68000 runs sw/md_gate2.s (+ROM=<hex> for another
//  image) with a 3-button pad on port 1 and a 6-button pad on port 2. The V- and
//  H-interrupts and the enables are md_vdp's (Gate 4), set up by the program. The
//  bench stands in for the controllers and a light gun through a bench port in
//  unmapped space ($BFFFF0 test, $BFFFF4 fail, $BFFFF6 light gun, $BFFFF8/A buttons,
//  $BFFFFC pad types; see the program's header). Named checks:
//    g2_pass_pc   the CPU fetches PASS_PC after test 10, with tests 1-10 in order and
//                 no failure reported
//    g2_io_bus    every I/O cycle has region IO, no device select or strobe on md's
//                 device port, and no wait (/AS low 5 bus states)
//    g2_iack      every interrupt acknowledge cycle acknowledges the level md_irq
//                 presents on /IPL, finishes on /VPA without /DTACK, and the
//                 acknowledges come in the order the program expects: 6 (test 5),
//                 6 then 4 (test 6), 4 (test 7), 6 (test 8), 2 (test 9)
//    g2_ipl       /IPL never presents a level whose source the VDP has not enabled
//  plus the program's own tests 1-9 (names in TEST_NAME). Failures accumulate; a
//  nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_gate2_tb;

    `include "md_map_ref.svh"

    localparam int PASS_PC     = 'h000200;
    localparam int BENCH_TEST  = 'hBFFFF0;
    localparam int BENCH_FAIL  = 'hBFFFF4;
    localparam int BENCH_IRQ   = 'hBFFFF6;
    localparam int BENCH_PAD1  = 'hBFFFF8;
    localparam int BENCH_PAD2  = 'hBFFFFA;
    localparam int BENCH_TYPES = 'hBFFFFC;
    localparam int LAST_TEST   = 10;
    localparam int MAX_CLOCKS  = 16000000;
    localparam string TEST_NAME [LAST_TEST+1] = '{"(none)", "version", "pad3", "pad6",
        "no_pad", "vint_mask", "v_then_h", "hint_mask", "latch_enable", "th_int", "done"};
    localparam int WANT_ACK [8] = '{0, 0, 1, 0, 2, 0, 3, 0};
    localparam int ACK_ORDER [6] = '{6, 6, 4, 4, 6, 2};

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce_68k;
    logic [21:1] cart_adr;
    logic [15:0] cart_dat;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [15:1] dev_adr;
    logic        as_n, rd_wr_n, uds_n, lds_n, dtack_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc, ipl_n;
    logic [15:0] dat;
    logic [ 3:0] region;
    wire  [ 2:0] ie = dut.w_ie;                 // The VDP's enables {IE2, IE1 H, IE0 V}
    logic [ 1:0] pad1_type = 2'd1, pad2_type = 2'd2;
    logic [11:0] pad1 = 12'h000, pad2 = 12'h000;
    logic [ 2:0] th = 3'b111;

    always #9.312 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     (            ), .o_cart_wr     (           ),
        .o_cart_adr    ( cart_adr   ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( 1'b1       ),
        .o_dev_sel     ( dev_sel    ), .o_dev_rd      ( dev_rd    ), .o_dev_wr ( dev_wr ),
        .o_dev_adr     ( dev_adr    ), .o_dev_be      (           ), .o_dev_dat (       ),
        .i_dev_ready   ( 1'b1       ),
        .i_time_dat    ( stub_dat(R_TIME, dev_adr) ),
        .i_exp_mem_en  ( 1'b0       ), .i_exp_reg_en  ( 1'b0      ),
        .o_exp_rd      (            ), .o_exp_wr      (           ), .o_exp_adr ( ),
        .i_exp_dat     ( 16'hFFFF   ), .i_exp_ready   ( 1'b1      ), .o_bd (   ),
        .o_pix_ce      (            ), .o_hsync_n     (           ), .o_vsync_n ( ),
        .o_de          (            ), .o_h40         (           ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_psg_wr      (            ), .o_psg_dat     (           ),
        .o_snd_tick    (            ), .o_snd_l       (           ), .o_snd_r ( ),
        .i_pad1_type   ( pad1_type  ), .i_pad1        ( pad1      ),
        .i_pad2_type   ( pad2_type  ), .i_pad2        ( pad2      ), .i_th ( th ),
        .o_mon_as_n    ( as_n       ), .o_mon_rd_wr_n ( rd_wr_n   ),
        .o_mon_uds_n   ( uds_n      ), .o_mon_lds_n   ( lds_n     ),
        .o_mon_adr     ( adr        ), .o_mon_fc      ( fc        ), .o_mon_dat ( dat ),
        .o_mon_dtack_n ( dtack_n    ), .o_mon_region  ( region    ),
        .o_mon_ipl_n   ( ipl_n      ),
        .o_halted      ( halted     )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    md_rom_model #(.AW(21), .INIT_FILE("sw/out/md_gate2.hex"), .PLUSARG("ROM")) u_rom (
        .i_clk ( clk ), .i_adr ( cart_adr ), .o_dat ( cart_dat ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int  failures = 0;
    int  test_id = 0;
    int  n_io = 0;
    int  n_ack [8];
    int  n_acks = 0;
    bit  passed = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_gate2_tb] FAIL %s: %s (t=%0t, test %0d %s)", name,
                                        msg, $time, test_id, TEST_NAME[test_id]);
        end
    endtask

    // /IPL only for an enabled source.
    always @(negedge clk) if (rst_n) begin : IPL_CHECK
        logic [2:0] l;
        l = ~ipl_n;
        check(l == 0 || (l == 6 && ie[0]) || (l == 4 && ie[1]) || (l == 2 && ie[2]), "g2_ipl",
              $sformatf("level %0d with enables %b", l, ie));
    end : IPL_CHECK

    //-----------------------------------------------------------------------------------
    // Bus monitor, one record per /AS assertion, sampled on enabled MCLK edges.
    //-----------------------------------------------------------------------------------
    int          len = 0;
    int          c_adr, c_lvl;
    bit          c_rd, c_iack, c_dtack, c_sel, c_strb, c_reg_ok, c_ipl_ok;
    logic [15:0] c_dat;

    always @(posedge clk) begin : MONITOR
        if (rst_n && !as_n) begin
            if (len == 0 && ce_68k) begin
                c_adr = {adr, 1'b0}; c_rd = rd_wr_n; c_iack = (fc == 3'b111);
                c_lvl = int'(adr[3:1]);
                c_ipl_ok = (~ipl_n == adr[3:1]);
                c_dtack = 0; c_sel = 0; c_strb = 0; c_reg_ok = 1;
            end
            c_strb |= dev_rd || dev_wr;
            if (ce_68k) begin
                len++;
                c_dat = dat;
                c_dtack |= !dtack_n;
                c_sel |= (dev_sel != 0);
                if (c_iack) c_reg_ok &= (region == 4'(R_IACK));
                else if (ref_decode(c_adr).region == R_IO) c_reg_ok &= (region == 4'(R_IO));
            end
        end
        else if (rst_n && len > 0 && ce_68k) begin
            end_cycle();
            len = 0;
        end
    end : MONITOR

    task automatic end_cycle;
        if (c_iack) begin
            check(c_lvl == 2 || c_lvl == 4 || c_lvl == 6, "g2_iack",
                  $sformatf("acknowledge of level %0d", c_lvl));
            check(c_ipl_ok, "g2_iack", $sformatf("level %0d acknowledged, /IPL differs", c_lvl));
            check(!c_dtack && c_reg_ok, "g2_iack", $sformatf("level %0d: /DTACK or region", c_lvl));
            n_ack[c_lvl]++;
            check(n_acks < 6 && c_lvl == ACK_ORDER[n_acks < 6 ? n_acks : 5], "g2_iack",
                  $sformatf("acknowledge %0d is level %0d, want %s", n_acks + 1, c_lvl,
                            n_acks < 6 ? $sformatf("%0d", ACK_ORDER[n_acks]) : "none"));
            n_acks++;
            return;
        end
        if (ref_decode(c_adr).region == R_IO) begin
            n_io++;
            check(c_reg_ok && !c_sel && !c_strb, "g2_io_bus",
                  $sformatf("$%06h: region, select or strobe on the device port", c_adr));
            check(len == 5, "g2_io_bus", $sformatf("$%06h: /AS low %0d states, want 5", c_adr, len));
        end
        if (!c_rd) begin
            case (c_adr)
                BENCH_TEST: begin
                    check(int'(c_dat) == test_id + 1, "g2_pass_pc",
                          $sformatf("test %0d after test %0d", c_dat, test_id));
                    if (test_id > 0)
                        $display("[md_gate2_tb] check rom_%s (test %0d) passed", TEST_NAME[test_id], test_id);
                    test_id = int'(c_dat);
                end
                BENCH_FAIL:
                    check(0, "rom_test", $sformatf("the program failed test %0d (%s)", c_dat,
                                                   (c_dat <= LAST_TEST) ? TEST_NAME[c_dat] : "exception"));
                BENCH_PAD1:  pad1 = c_dat[11:0];
                BENCH_PAD2:  pad2 = c_dat[11:0];
                BENCH_TYPES: begin pad1_type = c_dat[1:0]; pad2_type = c_dat[5:4]; end
                default: ;
            endcase
        end
        if (c_rd && c_adr == PASS_PC && fc == 3'b110) begin
            check(test_id == LAST_TEST, "g2_pass_pc", $sformatf("PASS_PC fetched during test %0d", test_id));
            passed = 1;
        end
    endtask

    // The light-gun command acts at the write's data strobe.
    logic irq_done = 1'b0;
    always @(posedge clk) begin : IRQ_PORT
        if (as_n) irq_done <= 1'b0;
        else if (ce_68k && !rd_wr_n && !lds_n && !irq_done && {adr, 1'b0} == 24'(BENCH_IRQ)) begin
            irq_done <= 1'b1;
            th[1]    <= !dat[6];
        end
    end : IRQ_PORT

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
        check(!halted, "g2_pass_pc", "the 68000 halted");
        check(passed, "g2_pass_pc", $sformatf("PASS_PC not reached in %0d MCLK (test %0d %s)",
                                              clocks, test_id, TEST_NAME[test_id]));
        if (passed)
            $display("[md_gate2_tb] check g2_pass_pc: PASS_PC fetched after test %0d, %0d MCLK",
                     test_id, clocks);
        check(n_io > 100, "g2_io_bus", $sformatf("only %0d I/O cycles", n_io));
        $display("[md_gate2_tb] check g2_io_bus: %0d I/O cycles", n_io);
        for (int l = 0; l < 8; l++)
            check(n_ack[l] == WANT_ACK[l], "g2_iack",
                  $sformatf("%0d acknowledges of level %0d, want %0d", n_ack[l], l, WANT_ACK[l]));
        $display("[md_gate2_tb] check g2_iack: level 6 %0d, level 4 %0d, level 2 %0d",
                 n_ack[6], n_ack[4], n_ack[2]);

        if (failures != 0) $fatal(1, "[md_gate2_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_gate2_tb] PASS: g2_pass_pc, g2_io_bus, g2_iack, g2_ipl, rom tests 1-9");
        $finish;
    end : RUN

endmodule : md_gate2_tb
`default_nettype wire
