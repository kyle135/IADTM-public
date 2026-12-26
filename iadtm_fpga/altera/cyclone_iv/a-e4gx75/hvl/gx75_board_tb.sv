//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_board_tb.sv
//  Module:      gx75_board_tb
//
//  Description:
//      Board bench for the A-E4GX gx75_bringup_top (VER-068), built from the Quartus
//      project's source list, with stand-ins for what is not RTL in the repository:
//        hvl/altera_mf_model.sv         altpll, altddio_out/bidir, dcfifo, altsyncram
//        hvl/gx75_pcie_model.sv         the generated PCIe system (gx75_pcie) and the
//                                       transceiver reconfiguration block
//        ../qmtech_ep4cgx150/hvl/sld_virtual_jtag_model.sv   (idle)
//      and ../../../hvl/ddr2_sodimm_model.sv for the 1 GiB module (two ranks, 14 row
//      bits, 4 banks; BA2 ignored). Its round trip, 6.4 ns, puts the firmware's
//      calibration near the board's result (phase 45-47, slot 6 on every lane). The boot ROM is the board's own firmware,
//      sw/fw/boot_rom.hex, read through gx75_ahb_ram's INIT_FILE "../sw/fw/..." (the
//      Makefile runs the bench from build/).
//
//      Checks, in order:
//        G1 the PLLs lock; the transceiver block finishes offset cancellation, the
//           link comes up (BAR0 0x1010 reads LTSSM L0, LED5 lit).
//        G2 BAR0 registers: ID; scratch RAM with byte-enable writes and pipelined
//           reads; the general-purpose register; 0xDEADBEEF for an unmapped offset;
//           the access counters equal the accesses the host made.
//        G3 the boot firmware: magic and version in the mailbox; DDR2 capture
//           calibration over the 64 phases done with a window, every lane at the same
//           slot; its 64 KiB DDR2 test with no errors; the loader idle.
//        G4 BAR2: each of the four pages (both ranks) written with byte enables and
//           read back pipelined, against a shadow copy and against the DRAM model
//           (checks the page register and the 1 GiB rank/row/bank/column split).
//        G4b page changes (BAR2's top word) inside a stream of BAR2 writes that
//           stalls the port: each write lands in the page that was current when the
//           host sent it; the page reads back through BAR2 (after earlier reads) and
//           BAR0 0x2030, which ignores writes.
//        G5 a CPU DDR2 test over the mailbox (CMD_TEST, 8 KiB) while the host writes
//           and reads BAR2 at the same time (the HW-030 traffic pattern); its words
//           checked in the DRAM model as well.
//        G5b both cores (mips32_1x2): sw/fw/smp.hex, written into DDR2
//           through BAR2 and started by the loader, lets core 1 run, gives it a
//           function through the park loop, and both cores add to one counter with
//           LL/SC and write alternate words of shared cache lines; no update lost,
//           every word read back right, CPUNum 0 and 1; the loader idle again.
//        G5c IPIs through mips32_1x2's interrupt controller: sw/fw/ipi.hex, loaded the
//           same way, moves both cores' vectors into the program and plays IPI
//           ping-pong (16 each way) while each core counts in its own loop; every
//           IPI taken once, with the right message, none spurious or left pending;
//           the loader idle and core 1 parked again.
//        G5d the host doorbell (mailbox word 48, hw_irq[0]): sw/fw/dbell.hex, loaded the
//           same way, takes Cause.IP2 on core 0; 8 rings, each after the handler's echo
//           of the last; every ring taken once, none spurious or left pending, the
//           doorbell low again, the loader idle and core 1 parked.
//        G6 transceiver settings (HW-030): after the core leaves reset the block has
//           written VOD 4, pre-emphasis 0 (BAR0 0x2040); a host write of other values
//           and a read-back; a link down restores the generated values and the board
//           writes 4 / 0 again once the link is back.
//        G7 after the link down, BAR0 and BAR2 still work.
//        G8 BAR0 0x2038 = 0 holds the CPU in reset (the loader's heartbeat stops);
//           1 lets it boot again.
//        G9 no model saw a protocol or timing error.
//      +OPS=n sets the random accesses per BAR2 page in G4 (default 64); +SEED=n.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module gx75_board_tb;
    //-----------------------------------------------------------------------------------
    // Clocks, reset, board nets
    //-----------------------------------------------------------------------------------
    logic clk25 = 1'b0, clk_j10 = 1'b0, refclk = 1'b0, perst_n = 1'b0;
    always #20.0 clk25 = ~clk25;                          // Y3, on M21 and AA12
    initial begin #3.1; forever #5.0 clk_j10 = ~clk_j10; end   // Y2, measured 100 MHz
    initial begin #1.3; forever #5.0 refclk = ~refclk; end     // the slot's 100 MHz

    wire [3:0]  pcie_tx;
    wire [13:0] ddr2_a;
    wire [2:0]  ddr2_ba;
    wire        ddr2_ras_n, ddr2_cas_n, ddr2_we_n;
    wire [1:0]  ddr2_cs_n, ddr2_cke, ddr2_odt, ddr2_ck, ddr2_ck_n;
    wire [7:0]  ddr2_dm, ddr2_dqs, ddr2_dqs_n;
    wire [63:0] ddr2_dq;
    wire        led4, led5, led6, led7;

    gx75_bringup_top dut
    (   .I_CLK_25M_M21 ( clk25 ), .I_CLK_25M_AA12 ( clk25 ), .I_CLK_J10 ( clk_j10 ),
        .I_CLK_USER ( 1'b0 ), .I_REFCLK ( refclk ), .I_PCIE_RST ( perst_n ), .I_PCIE_RX ( 4'b0 ),
        .O_PCIE_TX ( pcie_tx ),
        .O_DDR2_A ( ddr2_a ), .O_DDR2_BA ( ddr2_ba ), .O_DDR2_RAS_N ( ddr2_ras_n ),
        .O_DDR2_CAS_N ( ddr2_cas_n ), .O_DDR2_WE_N ( ddr2_we_n ), .O_DDR2_CS_N ( ddr2_cs_n ),
        .O_DDR2_CKE ( ddr2_cke ), .O_DDR2_ODT ( ddr2_odt ), .O_DDR2_CK ( ddr2_ck ),
        .O_DDR2_CK_N ( ddr2_ck_n ), .O_DDR2_DM ( ddr2_dm ), .IO_DDR2_DQ ( ddr2_dq ),
        .IO_DDR2_DQS ( ddr2_dqs ),
        .I_K2 ( 1'b1 ), .I_K3 ( 1'b1 ), .O_LED4 ( led4 ), .O_LED5 ( led5 ), .O_LED6 ( led6 ),
        .O_LED7 ( led7 ));

    ddr2_sodimm_model #(.NAME("ddr2"), .RANKS(2), .A_BITS(14), .BA_BITS(3), .BANKS(4),
                        .ROW_BITS(14), .COL_BITS(10), .T_AC(6.4)) u_ddr2
    (   .ck ( ddr2_ck[0] ), .cke ( ddr2_cke ), .cs_n ( ddr2_cs_n ), .odt ( ddr2_odt ),
        .ras_n ( ddr2_ras_n ), .cas_n ( ddr2_cas_n ), .we_n ( ddr2_we_n ), .ba ( ddr2_ba ),
        .a ( ddr2_a ), .dm ( ddr2_dm ), .dq ( ddr2_dq ), .dqs ( ddr2_dqs ), .dqs_n ( ddr2_dqs_n ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int errors = 0;
    int ops    = 64;
    int seed   = 1;
    task automatic check(input bit cond, input string what);
        if (!cond) begin errors++; $display("[FAIL] %s (t=%0t)", what, $time); end
    endtask
    task automatic note(input string what);
        $display("[gx75_board_tb] %s (t=%0t)", what, $time);
    endtask

    // Clocks BAR2 held a request (its request FIFO full)
    int bar2_holds = 0;
    always @(posedge dut.w_core_clk)
        if ((dut.w_bar2_write || dut.w_bar2_read) && dut.w_bar2_waitrequest) bar2_holds++;

    initial begin
        #200ms;
        $display("[TIMEOUT] gx75_board_tb: still running at %0t", $time);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Host access (the generated PCIe system's BAR bridges, in the model)
    //-----------------------------------------------------------------------------------
    task automatic b0_wr(input logic [15:0] a, input logic [63:0] d, input logic [7:0] be);
        dut.u_pcie.write_q(0, 28'(a), d, be);
    endtask
    task automatic b0_rd(input logic [15:0] a, output logic [63:0] d);
        dut.u_pcie.read_q(0, 28'(a), d);
    endtask
    task automatic b2_wr(input logic [27:0] a, input logic [63:0] d, input logic [7:0] be);
        dut.u_pcie.write_q(2, a, d, be);
    endtask
    // Mailbox: word k at BAR0 0x3000 + 8k, bits [31:0]
    task automatic mb_rd(input int k, output logic [31:0] v);
        logic [63:0] d;
        b0_rd(16'h3000 + 16'(8 * k), d);
        v = d[31:0];
    endtask
    task automatic mb_wr(input int k, input logic [31:0] v);
        b0_wr(16'h3000 + 16'(8 * k), {32'd0, v}, 8'h0F);
    endtask
    task automatic quiet(input int us);
        repeat (us * 125) @(posedge dut.w_core_clk);
    endtask
    task automatic b2_drain();
        while (!dut.u_pcie.idle()) @(posedge dut.w_core_clk);
        while (dut.w_host_valid) @(posedge dut.w_core_clk);   // the port's request FIFO
        quiet(2);                               // posted writes reach the DRAM
    endtask

    localparam logic [31:0] MAGIC = 32'h4758_3735;
    localparam int MB_MAGIC = 0, MB_VERSION = 1, MB_HEARTBEAT = 2, MB_STATE = 3, MB_TEST_ERRORS = 4,
                   MB_TEST_ADDR = 5, MB_TEST_GOT = 6, MB_TEST_WORDS = 7, MB_ACK = 8, MB_CAL = 9,
                   MB_CAL_SLOTS = 10, MB_CAL_START = 11, MB_CMD_SEQ = 32, MB_CMD = 33, MB_ARG0 = 34,
                   MB_ARG1 = 35;
    localparam logic [31:0] ST_BOOT = 1, ST_TEST = 2, ST_IDLE = 3, CMD_TEST = 1, CMD_LOAD_GO = 2;
    localparam int MB_APP = 16, MB_ARG2 = 36, MB_C1_STATE = 40;
    localparam logic [31:0] SMP_DONE = 32'h534D_5031, C1_IDLE = 32'h4331_0003;
    localparam logic [31:0] IPI_DONE = 32'h4950_4931;   // "IPI1" (sw/fw/src/ipi.c)
    localparam logic [31:0] DBL_RUN  = 32'h4442_4C30;   // "DBL0" (sw/fw/src/dbell.c)
    localparam logic [31:0] DBL_DONE = 32'h4442_4C31;   // "DBL1"
    localparam int          MB_DOORBELL = 48;

    // Wait until a mailbox word has a value (polling every 20 us)
    task automatic mb_wait(input int k, input logic [31:0] want, input int max_us, output logic [31:0] v);
        int t = 0;
        do begin mb_rd(k, v); if (v != want) quiet(20); t += 20; end
        while (v != want && t < max_us);
    endtask

    //-----------------------------------------------------------------------------------
    // BAR2 with a shadow
    //-----------------------------------------------------------------------------------
    logic [7:0] sh [longint];                   // by 30-bit DDR2 address
    function automatic logic [63:0] backdoor(input longint a);
        // 1 GiB map: [12:3] column, [14:13] bank, [28:15] row, [29] rank
        return u_ddr2.peek(int'(a[29]), int'(a[14:13]), int'(a[28:15]), int'(a[12:3]));
    endfunction

    // The BAR2 page register: BAR2's top word (gx75_ddr2_port), ordered with BAR2's data
    localparam logic [27:0] PAGE_REG = 28'hFFF_FFF8;
    task automatic set_page(input int page);
        b2_wr(PAGE_REG, 64'(page), 8'h01);
    endtask

    task automatic page_ops(input int page, input logic [27:0] lo, input int n);
        int bad = 0, bad_bd = 0;
        logic [63:0] q [$];
        longint base = longint'(page) << 28;
        set_page(page);
        // fill, then random byte-enable writes, then read everything back pipelined
        for (int i = 0; i < 64; i++) begin
            logic [63:0] d = {$urandom, $urandom};
            b2_wr(lo + 28'(8 * i), d, 8'hFF);
            for (int b = 0; b < 8; b++) sh[base + lo + 8 * i + b] = d[8*b +: 8];
        end
        for (int k = 0; k < n; k++) begin
            int          i  = $urandom_range(63);
            logic [7:0]  be = 8'($urandom_range(1, 255));
            logic [63:0] d  = {$urandom, $urandom};
            b2_wr(lo + 28'(8 * i), d, be);
            for (int b = 0; b < 8; b++) if (be[b]) sh[base + lo + 8 * i + b] = d[8*b +: 8];
        end
        dut.u_pcie.read_burst(2, lo, 64, q);
        for (int i = 0; i < 64; i++) begin
            logic [63:0] e;
            for (int b = 0; b < 8; b++) e[8*b +: 8] = sh[base + lo + 8 * i + b];
            if (q[i] !== e) begin
                if (bad < 4) $display("[FAIL] G4 page %0d +%h: read %h, want %h", page, lo + 8 * i, q[i], e);
                bad++;
            end
            if (backdoor(base + lo + 8 * i) !== e) begin
                if (bad_bd < 4) $display("[FAIL] G4 page %0d +%h: DRAM holds %h, want %h", page, lo + 8 * i,
                                         backdoor(base + lo + 8 * i), e);
                bad_bd++;
            end
        end
        if (bad || bad_bd) errors++;
    endtask

    //-----------------------------------------------------------------------------------
    // Sequence
    //-----------------------------------------------------------------------------------
    function automatic logic [31:0] cpu_pattern(input logic [31:0] a);
        return (a * 32'h9E37_79B1) ^ 32'h5A5A_0F0F;   // boot.c pattern()
    endfunction

    initial begin
        logic [63:0] d, e;
        logic [63:0] q [$];
        logic [31:0] v, seq, hb0, hb1;
        logic [7:0]  sh0 [512][8];

        void'($value$plusargs("OPS=%d", ops));
        void'($value$plusargs("SEED=%d", seed));
        void'($urandom(seed));
        $display("[gx75_board_tb] OPS=%0d SEED=%0d", ops, seed);

        #2us perst_n = 1'b1;

        // G1
        wait (dut.w_pll_locked && dut.w_ddr_locked);
        note("G1 PLLs locked");
        wait (dut.w_core_rst_n);
        note("G1 link up");
        b0_rd(16'h1010, d);
        check(d[4:0] == 5'h0F, $sformatf("G1 LTSSM %h (L0)", d[4:0]));
        repeat (8) @(posedge clk_j10);
        check(led5, "G1 LED5 shows L0");

        // G2 BAR0 registers
        b0_rd(16'h1000, d);
        check(d == 64'h0002_0000_4758_3735, $sformatf("G2 ID %h", d));
        for (int i = 0; i < 512; i++) begin
            d = {$urandom, $urandom};
            b0_wr(16'(8 * i), d, 8'hFF);
            for (int b = 0; b < 8; b++) sh0[i][b] = d[8*b +: 8];
        end
        for (int k = 0; k < 256; k++) begin
            automatic int         i  = $urandom_range(511);
            automatic logic [7:0] be = 8'(1 << $urandom_range(7));   // 8-bit partial writes
            d = {$urandom, $urandom};
            b0_wr(16'(8 * i), d, be);
            for (int b = 0; b < 8; b++) if (be[b]) sh0[i][b] = d[8*b +: 8];
        end
        begin
            automatic int bad = 0;
            for (int blk = 0; blk < 512; blk += 64) begin
                dut.u_pcie.read_burst(0, 28'(8 * blk), 64, q);
                for (int i = 0; i < 64; i++) begin
                    for (int b = 0; b < 8; b++) e[8*b +: 8] = sh0[blk + i][b];
                    if (q[i] !== e) begin
                        if (bad < 4) $display("[FAIL] G2 scratch +%h: %h, want %h", 8 * (blk + i), q[i], e);
                        bad++;
                    end
                end
            end
            if (bad) errors++;
        end
        b0_wr(16'h1020, 64'h0123_4567_89AB_CDEF, 8'hFF);
        b0_wr(16'h1020, 64'hFFFF_FFFF_FFFF_FFFF, 8'h0F);
        b0_rd(16'h1020, d);
        check(d == 64'h0123_4567_FFFF_FFFF, $sformatf("G2 general-purpose register %h", d));
        b0_rd(16'h1F00, d);
        check(d == 64'hDEAD_BEEF_DEAD_BEEF, $sformatf("G2 unmapped offset reads %h", d));
        b0_rd(16'h1018, d);
        check(d[31:0] == 32'(dut.u_pcie.u_bar0.n_writes) && d[63:32] == 32'(dut.u_pcie.u_bar0.n_reads - 1),
              $sformatf("G2 access counters: %0d writes, %0d reads; the host made %0d and %0d",
                        d[31:0], d[63:32], dut.u_pcie.u_bar0.n_writes, dut.u_pcie.u_bar0.n_reads - 1));
        note("G2 BAR0 registers done");

        // G3 the boot firmware
        mb_wait(MB_MAGIC, MAGIC, 2000, v);
        check(v == MAGIC, $sformatf("G3 firmware magic %h", v));
        mb_rd(MB_VERSION, v);
        check(v == 32'h0001_0200, $sformatf("G3 firmware version %h", v));
        note("G3 firmware running; waiting for calibration and its DDR2 test");
        mb_wait(MB_STATE, ST_IDLE, 150000, v);
        check(v == ST_IDLE, $sformatf("G3 loader state %0d (idle)", v));
        mb_rd(MB_CAL, v);
        begin
            logic [31:0] slots, start;
            mb_rd(MB_CAL_SLOTS, slots);
            mb_rd(MB_CAL_START, start);
            note($sformatf("G3 calibration: phase %0d, window %0d steps from %0d, slots %h",
                           v[5:0], v[14:8], start, slots));
            check(v[16] && !v[17], $sformatf("G3 calibration done without failing (%h)", v));
            check(v[14:8] >= 7'd16, $sformatf("G3 calibration window %0d steps", v[14:8]));
            check(slots == {8{slots[3:0]}}, $sformatf("G3 every lane at one slot (%h)", slots));
        end
        mb_rd(MB_TEST_WORDS, v);
        check(v == 32'd16384, $sformatf("G3 DDR2 test words %0d (64 KiB)", v));
        mb_rd(MB_TEST_ERRORS, v);
        check(v == 32'd0, $sformatf("G3 DDR2 test errors %0d", v));
        b0_rd(16'h2028, d);
        check(d[3] && d[0], $sformatf("G3 the CPU's calibration applies, DDR2 initialized (%h)", d[15:0]));
        note("G3 boot firmware done");

        // G4 BAR2, every page
        for (int p = 0; p < 4; p++) page_ops(p, 28'h0123_4000 + 28'(p * 28'h40), ops);
        b2_drain();
        note("G4 BAR2 pages done");

        // G4b page writes in a stream of BAR2 writes, with no read-back: BAR2 writes sent
        // before a page write land in the old page, those after it in the new one, even
        // while gx75_ddr2_port is stalling BAR2 (48 writes fill its request FIFO). With
        // the page register in BAR0 (before VER-068) the last writes before each page
        // change landed in the next page.
        begin
            automatic int bad = 0;
            automatic int stalls0 = bar2_holds;
            for (int r = 0; r < 4; r++) begin
                set_page(r);
                for (int i = 0; i < 48; i++)
                    b2_wr(28'h0555_0000 + 28'(8 * i), {8'hB0 | 8'(r), 24'd0, 32'(i)}, 8'hFF);
            end
            b2_drain();
            for (int r = 0; r < 4; r++)
                for (int i = 0; i < 48; i++) begin
                    automatic longint a = (longint'(r) << 28) + 64'h0555_0000 + 8 * i;
                    if (backdoor(a) !== {8'hB0 | 8'(r), 24'd0, 32'(i)}) begin
                        if (bad < 4) $display("[FAIL] G4b page %0d word %0d: DRAM holds %h", r, i, backdoor(a));
                        bad++;
                    end
                end
            check(bad == 0, $sformatf("G4b %0d BAR2 writes landed in the wrong page", bad));
            check(bar2_holds > stalls0, "G4b BAR2 was stalled during the stream (the case is exercised)");
            dut.u_pcie.read_q(2, PAGE_REG, d);
            check(d == 64'd3, $sformatf("G4b the page register reads %0d through BAR2 (want 3)", d));
            b0_rd(16'h2030, d);
            check(d == 64'd3, $sformatf("G4b BAR0 0x2030 shows page %0d (want 3)", d));
            b0_wr(16'h2030, 64'd1, 8'h01);      // read-only now
            b0_rd(16'h2030, d);
            check(d == 64'd3, "G4b BAR0 0x2030 ignores writes");
            begin                               // a page read waits for earlier reads
                automatic logic [63:0] q [$];
                automatic logic [63:0] pg;
                dut.u_pcie.read_burst(2, 28'h0555_0000, 6, q);
                fork
                    dut.u_pcie.read_burst(2, 28'h0555_0000, 6, q);
                    begin repeat (2) @(posedge dut.w_core_clk); dut.u_pcie.read_q(2, PAGE_REG, pg); end
                join
                check(pg == 64'd3 && q.size() == 6 && q[5] == {8'hB3, 24'd0, 32'd5},
                      $sformatf("G4b a page read among DDR2 reads: page %0d, last word %h", pg, q[5]));
            end
            note($sformatf("G4b page ordering done (BAR2 stalled %0d clocks)", bar2_holds - stalls0));
        end

        // G5 a CPU test through the mailbox, with BAR2 traffic alongside
        mb_rd(MB_ACK, seq);
        mb_wr(MB_ARG0, 32'h0200_0000);
        mb_wr(MB_ARG1, 32'h0000_2000);
        mb_wr(MB_CMD, CMD_TEST);
        mb_wr(MB_CMD_SEQ, seq + 1);
        fork
            begin
                for (int r = 0; r < 4; r++) page_ops(1 + r % 3, 28'h0345_6000 + 28'(r * 28'h200), 32);
            end
        join
        mb_wait(MB_ACK, seq + 1, 50000, v);
        check(v == seq + 1, $sformatf("G5 the CPU acknowledged the command (%0d)", v));
        mb_rd(MB_TEST_WORDS, v);
        check(v == 32'd2048, $sformatf("G5 CPU test words %0d", v));
        mb_rd(MB_TEST_ERRORS, v);
        check(v == 32'd0, $sformatf("G5 CPU test errors %0d", v));
        begin
            automatic int bad = 0;
            for (int i = 0; i < 2048; i += 61) begin
                automatic logic [31:0] a  = 32'h0200_0000 + 32'(4 * i);
                automatic logic [63:0] bt = backdoor(longint'(a));
                automatic logic [31:0] w  = a[2] ? bt[63:32] : bt[31:0];
                if (w !== cpu_pattern(32'hA800_0000 + a)) bad++;
            end
            check(bad == 0, $sformatf("G5 %0d CPU-written words wrong in the DRAM", bad));
        end
        note("G5 CPU test with host traffic done");

        // G5b the second core: the two-core check from DDR2 offset 16 MiB
        begin
            automatic logic [31:0] img [0:4095];
            automatic int n = 0;
            automatic logic [31:0] r, c0, c1, cnt, want;
            for (int i = 0; i < 4096; i++) img[i] = 32'hxxxx_xxxx;
            $readmemh("../sw/fw/smp.hex", img);
            while (n < 4096 && !$isunknown(img[n])) n++;
            n = (n + 1) & ~1;                   // whole 64-bit beats
            check(n > 0, $sformatf("G5b smp.hex read (%0d words)", n));
            set_page(0);
            for (int i = 0; i < n; i += 2)
                b2_wr(28'h100_0000 + 28'(4 * i), {img[i + 1], img[i]}, 8'hFF);
            b2_drain();
            mb_wr(MB_APP + 12, 32'd64);         // LL/SC adds per core
            mb_wr(MB_APP + 13, 32'd3);          // coherency passes
            mb_rd(MB_ACK, seq);
            mb_wr(MB_ARG0, 32'h0100_0000);
            mb_wr(MB_ARG1, 32'(4 * n));
            mb_wr(MB_ARG2, 32'h8000_0000);
            mb_wr(MB_CMD, CMD_LOAD_GO);
            mb_wr(MB_CMD_SEQ, seq + 1);
            mb_wait(MB_APP, SMP_DONE, 20000, v);
            check(v == SMP_DONE, $sformatf("G5b the check finished (word 16 %h)", v));
            mb_rd(MB_APP + 1, r);
            mb_rd(MB_APP + 3, c0);
            mb_rd(MB_APP + 2, c1);
            mb_rd(MB_APP + 4, cnt);
            mb_rd(MB_APP + 5, want);
            note($sformatf("G5b result %0d: CPUNum %0d and %0d, counter %0d of %0d", r, c0, c1, cnt, want));
            check(r == 32'd1, $sformatf("G5b two-core check passes (result %0d)", r));
            check(c0 == 32'd0 && c1 == 32'd1, $sformatf("G5b CPUNum %0d and %0d", c0, c1));
            check(cnt == 32'd128 && want == 32'd128, $sformatf("G5b LL/SC counter %0d of %0d", cnt, want));
            mb_rd(MB_APP + 8, v);
            mb_rd(MB_APP + 9, r);
            check(v == 0 && r == 0, $sformatf("G5b coherency errors %0d and %0d", v, r));
            mb_wait(MB_STATE, ST_IDLE, 2000, v);
            check(v == ST_IDLE, $sformatf("G5b loader idle again (state %0d)", v));
            mb_rd(MB_C1_STATE, v);
            check(v == C1_IDLE, $sformatf("G5b core 1 back in its park loop (%h)", v));
        end
        note("G5b two cores done");

        // G5c IPI ping-pong through the interrupt controller, from DDR2 offset 16 MiB
        begin
            automatic logic [31:0] img [0:4095];
            automatic int n = 0;
            automatic logic [31:0] r, c0, c1, m0, m1;
            for (int i = 0; i < 4096; i++) img[i] = 32'hxxxx_xxxx;
            $readmemh("../sw/fw/ipi.hex", img);
            while (n < 4096 && !$isunknown(img[n])) n++;
            n = (n + 1) & ~1;
            check(n > 0, $sformatf("G5c ipi.hex read (%0d words)", n));
            set_page(0);
            for (int i = 0; i < n; i += 2)
                b2_wr(28'h100_0000 + 28'(4 * i), {img[i + 1], img[i]}, 8'hFF);
            b2_drain();
            mb_wr(MB_APP, 32'd0);
            mb_wr(MB_APP + 12, 32'd16);         // IPIs core 1 takes
            mb_rd(MB_ACK, seq);
            mb_wr(MB_ARG0, 32'h0100_0000);
            mb_wr(MB_ARG1, 32'(4 * n));
            mb_wr(MB_ARG2, 32'h8000_0000);
            mb_wr(MB_CMD, CMD_LOAD_GO);
            mb_wr(MB_CMD_SEQ, seq + 1);
            mb_wait(MB_APP, IPI_DONE, 20000, v);
            check(v == IPI_DONE, $sformatf("G5c the program finished (word 16 %h)", v));
            mb_rd(MB_APP + 1, r);
            mb_rd(MB_APP + 2, c0);
            mb_rd(MB_APP + 3, c1);
            mb_rd(MB_APP + 4, m0);
            mb_rd(MB_APP + 5, m1);
            note($sformatf("G5c result %0d: IPIs %0d and %0d, messages %h and %h", r, c0, c1, m0, m1));
            check(r == 32'd1, $sformatf("G5c IPI check passes (result %0d)", r));
            check(c0 == 32'd15 && c1 == 32'd16, $sformatf("G5c IPIs taken %0d and %0d", c0, c1));
            check(m0 == 32'd2 && m1 == 32'd1, $sformatf("G5c messages %h and %h", m0, m1));
            mb_rd(MB_APP + 6, v);
            mb_rd(MB_APP + 7, r);
            check(v == 0 && r == 0, $sformatf("G5c spurious %0d, left pending %h", v, r));
            mb_rd(MB_APP + 9, c0);
            mb_rd(MB_APP + 10, c1);
            check(c0 != 0 && c1 != 0, $sformatf("G5c own loops ran (%0d and %0d)", c0, c1));
            mb_wait(MB_STATE, ST_IDLE, 2000, v);
            check(v == ST_IDLE, $sformatf("G5c loader idle again (state %0d)", v));
            mb_wait(MB_C1_STATE, C1_IDLE, 2000, v);
            check(v == C1_IDLE, $sformatf("G5c core 1 back in its park loop (%h)", v));
        end
        note("G5c IPIs done");

        // G5d the host doorbell, from DDR2 offset 16 MiB
        begin
            automatic logic [31:0] img [0:4095];
            automatic int n = 0;
            automatic logic [31:0] r, c0, c1;
            for (int i = 0; i < 4096; i++) img[i] = 32'hxxxx_xxxx;
            $readmemh("../sw/fw/dbell.hex", img);
            while (n < 4096 && !$isunknown(img[n])) n++;
            n = (n + 1) & ~1;
            check(n > 0, $sformatf("G5d dbell.hex read (%0d words)", n));
            set_page(0);
            for (int i = 0; i < n; i += 2)
                b2_wr(28'h100_0000 + 28'(4 * i), {img[i + 1], img[i]}, 8'hFF);
            b2_drain();
            mb_wr(MB_APP, 32'd0);
            mb_wr(MB_APP + 12, 32'd0);          // stop word
            mb_rd(MB_ACK, seq);
            mb_wr(MB_ARG0, 32'h0100_0000);
            mb_wr(MB_ARG1, 32'(4 * n));
            mb_wr(MB_ARG2, 32'h8000_0000);
            mb_wr(MB_CMD, CMD_LOAD_GO);
            mb_wr(MB_CMD_SEQ, seq + 1);
            mb_wait(MB_APP, DBL_RUN, 20000, v);
            check(v == DBL_RUN, $sformatf("G5d the program started (word 16 %h)", v));
            for (int k = 1; k <= 8; k++) begin
                mb_wr(MB_DOORBELL, 32'hDB00_0000 | 32'(k));
                mb_wait(MB_APP + 2, 32'hDB00_0000 | 32'(k), 2000, v);
                check(v == (32'hDB00_0000 | 32'(k)), $sformatf("G5d ring %0d answered (echo %h)", k, v));
            end
            mb_wr(MB_APP + 12, 32'd1);          // stop
            mb_wait(MB_APP, DBL_DONE, 2000, v);
            check(v == DBL_DONE, $sformatf("G5d the program finished (word 16 %h)", v));
            mb_rd(MB_APP + 1, r);
            mb_rd(MB_APP + 3, c0);
            mb_rd(MB_APP + 4, c1);
            note($sformatf("G5d result %0d: rings taken %0d, spurious %0d", r, c0, c1));
            check(r == 32'd1, $sformatf("G5d doorbell check passes (result %0d)", r));
            check(c0 == 32'd8 && c1 == 32'd0, $sformatf("G5d rings taken %0d (want 8), spurious %0d", c0, c1));
            mb_rd(MB_APP + 5, c0);
            mb_rd(MB_APP + 6, c1);
            check(c0 != 0 && c1 == 0, $sformatf("G5d own loop ran (%0d), left pending %0d", c0, c1));
            check(!dut.w_doorbell, "G5d the doorbell is low");
            mb_wait(MB_STATE, ST_IDLE, 2000, v);
            check(v == ST_IDLE, $sformatf("G5d loader idle again (state %0d)", v));
            mb_wait(MB_C1_STATE, C1_IDLE, 2000, v);
            check(v == C1_IDLE, $sformatf("G5d core 1 still in its park loop (%h)", v));
        end
        note("G5d doorbell done");

        // G6 transceiver settings
        b0_rd(16'h2040, d);
        check(!d[0], "G6 transceiver block idle");
        for (int c = 0; c < 4; c++)
            check(d[8 + 3*c +: 3] == 3'd4 && d[20 + 5*c +: 5] == 5'd0,
                  $sformatf("G6 lane %0d: VOD %0d, pre-emphasis %0d after the core left reset (want 4, 0)",
                            c, d[8 + 3*c +: 3], d[20 + 5*c +: 5]));
        check(dut.u_gxb_analog.u_reconfig.vod == {4{3'd4}} && dut.u_gxb_analog.u_reconfig.preemp == 20'd0,
              "G6 the transceivers hold VOD 4, pre-emphasis 0");
        b0_wr(16'h2040, 64'h0000_0000_0001_0905, 8'h07);    // VOD 5, pre-emphasis 9, apply
        quiet(4);
        // Apply again, so BAR0's write toggle is back at 0: its reset by the link down
        // below must not look like a request, and only the block's own write after the
        // core leaves reset may restore 4 / 0.
        b0_wr(16'h2040, 64'h0000_0000_0001_0905, 8'h07);
        quiet(4);
        b0_wr(16'h2040, 64'h0000_0000_0002_0905, 8'h07);    // read back
        quiet(4);
        b0_rd(16'h2040, d);
        for (int c = 0; c < 4; c++)
            check(d[8 + 3*c +: 3] == 3'd5 && d[20 + 5*c +: 5] == 5'd9,
                  $sformatf("G6 lane %0d read back VOD %0d, pre-emphasis %0d (want 5, 9)", c,
                            d[8 + 3*c +: 3], d[20 + 5*c +: 5]));
        // link down: the transceivers return to the generated values (pre-emphasis 1)
        b2_drain();
        begin
            automatic int w0 = dut.u_gxb_analog.u_reconfig.n_writes;
            dut.u_gxb_analog.u_reconfig.restore_generated();
            dut.u_pcie.link_reset(500);
            quiet(4);
            check(dut.u_gxb_analog.u_reconfig.vod == {4{3'd4}} && dut.u_gxb_analog.u_reconfig.preemp == 20'd0,
                  $sformatf("G6 after the link down: VOD %h, pre-emphasis %h written again (want 4s, 0s)",
                            dut.u_gxb_analog.u_reconfig.vod, dut.u_gxb_analog.u_reconfig.preemp));
            check(dut.u_gxb_analog.u_reconfig.n_writes == w0 + 1,
                  $sformatf("G6 one write after the link down (%0d)", dut.u_gxb_analog.u_reconfig.n_writes - w0));
        end
        note("G6 transceiver settings done");

        // G7 after the link down
        b0_rd(16'h1000, d);
        check(d == 64'h0002_0000_4758_3735, "G7 BAR0 ID after the link down");
        page_ops(3, 28'h0777_7000, 16);
        mb_rd(MB_MAGIC, v);
        check(v == MAGIC, "G7 the CPU kept running through the link down");
        note("G7 link down done");

        // G8 CPU run control
        mb_rd(MB_HEARTBEAT, hb0);
        quiet(20);
        mb_rd(MB_HEARTBEAT, hb1);
        check(hb1 != hb0, "G8 the loader's heartbeat runs");
        b0_wr(16'h2038, 64'd0, 8'h01);
        quiet(2);
        mb_rd(MB_HEARTBEAT, hb0);
        quiet(20);
        mb_rd(MB_HEARTBEAT, hb1);
        check(hb1 == hb0 && !dut.w_cpu_rst_n, "G8 BAR0 0x2038 = 0 holds the CPU in reset");
        mb_wr(MB_STATE, 32'hFFFF_FFFF);         // the host writes the CPU's half here only to see it change
        b0_wr(16'h2038, 64'd1, 8'h01);
        mb_wait(MB_STATE, ST_BOOT, 2000, v);
        if (v != ST_BOOT) mb_rd(MB_STATE, v);
        check(v == ST_BOOT || v == ST_TEST || v == ST_IDLE, $sformatf("G8 the CPU boots again (state %0d)", v));
        note("G8 CPU run control done");

        // G9
        b2_drain();
        check(u_ddr2.errors == 0, $sformatf("G9 DDR2 model: %0d errors", u_ddr2.errors));
        check(dut.u_pcie.u_bar0.errors == 0 && dut.u_pcie.u_bar2.errors == 0, "G9 PCIe BAR bridges: no errors");
        check(dut.u_gxb_analog.u_reconfig.errors == 0, "G9 transceiver block: no errors");
        check(dut.u_ddr2_port.u_req.errors == 0 && dut.u_ddr2_port.u_rsp.errors == 0, "G9 BAR2 FIFOs: no errors");
        check(dut.u_ddr2_pll.u_pll.errors == 0 && dut.u_pcie_pll.u_pll.errors == 0, "G9 PLLs: no errors");
        note($sformatf("G9 DDR2 model %0d ACT %0d RD %0d WR %0d REF; BAR0 %0d writes %0d reads; BAR2 %0d writes %0d reads",
                       u_ddr2.n_act, u_ddr2.n_rd, u_ddr2.n_wr, u_ddr2.n_ref, dut.u_pcie.u_bar0.n_writes,
                       dut.u_pcie.u_bar0.n_reads, dut.u_pcie.u_bar2.n_writes, dut.u_pcie.u_bar2.n_reads));

        if (errors == 0) $display("[gx75_board_tb] SIMULATION PASS");
        else             $display("[gx75_board_tb] SIMULATION FAIL: %0d errors", errors);
        $finish;
    end
endmodule : gx75_board_tb
`default_nettype wire
