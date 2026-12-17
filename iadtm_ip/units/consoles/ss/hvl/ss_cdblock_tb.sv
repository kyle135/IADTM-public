//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_cdblock_tb.sv
//  Module:      ss_cdblock_tb
//  Description:
//      Self-checking testbench for ss_cdblock alone (Saturn Gate 3 step 3,
//      doc/SS_GATE3.md): the host registers of a drive with no disc, driven as the SH-2
//      does through ss_cbus (the request held until ready, then dropped). i_ce comes
//      every fourth clock; PERIOD is 100 and CMD_CLOCKS 10, so reports and commands are
//      short. The expected responses are written out here from the libyaul and Yabause
//      reading recorded in doc/SS_GATE3.md, not taken from the DUT.
//
//      Named checks:
//        cdb_reset   after reset CR1-CR4 read "CDBLOCK", HIRQ and HMASK H'FFFF, o_irq 1;
//                    DTR reads H'FFFF
//        cdb_sig     the signature stays through three report periods while CR4 is
//                    unread (decision M); once CR4 is read, a report follows
//        cdb_hirq    a HIRQ write ANDs; HMASK reads back (also written on the low half);
//                    o_irq = |(HIRQ & HMASK)
//        cdb_cmd     each command: CMOK clears at the CR4 write and sets CMD_CLOCKS i_ce
//                    later, not before; CR1-CR4 and the command's own HIRQ flags then
//        cdb_pend    no status report from a CR1 write until the CR4 read: the response
//                    stays in CR1-CR4
//        cdb_period  with nothing pending, a report every PERIOD i_ce: CR1 H'27FF,
//                    CR2-CR4 H'FFFF, SCDQ
//        cdb_off     CDOFF holds the reset values and answers at once
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_cdblock_tb;
    localparam int PERIOD = 100, CMD = 10;
    localparam logic [19:0] DTR = 20'h90000, HIRQ = 20'h90008, HMASK = 20'h9000C;
    localparam logic [19:0] CR1 = 20'h90018, CR2 = 20'h9001C, CR3 = 20'h90020;
    localparam logic [19:0] CR4 = 20'h90024;
    localparam logic [15:0] CMOK = 16'h0001, DRDY = 16'h0002, ESEL = 16'h0040;
    localparam logic [15:0] EHST = 16'h0080, EFLS = 16'h0200, SCDQ = 16'h0400;

    logic clk = 1'b0, rst_n = 1'b0, cd_on = 1'b1;
    always #5 clk = ~clk;
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce = (n[1:0] == 2'd3);

    logic        req = 1'b0, we = 1'b0;
    logic [19:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0;
    logic        ready, irq, sec_req, mem_req, mem_we, cdda_ce;
    logic [31:0] rdat, sec_lba;
    logic [18:0] mem_adr;
    logic [1:0]  mem_be;
    logic [15:0] mem_wdat, cdda_l, cdda_r;

    ss_cdblock #(.PERIOD(PERIOD), .CMD_CLOCKS(CMD)) dut (
        .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n), .i_cd_on(cd_on),
        .i_req(req), .i_ofs(ofs), .i_we(we), .i_be(be), .i_wdat(wdat),
        .o_ready(ready), .o_rdat(rdat), .o_irq(irq),
        .o_sec_req(sec_req), .o_sec_lba(sec_lba), .i_sec_ack(1'b0), .i_sec_valid(1'b0),
        .i_sec_dat(8'h0), .i_sec_done(1'b0), .i_disc_present(1'b0),
        .o_mem_req(mem_req), .o_mem_adr(mem_adr), .o_mem_we(mem_we), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .i_mem_ready(1'b0), .i_mem_rdat(16'h0),
        .o_cdda_ce(cdda_ce), .o_cdda_l(cdda_l), .o_cdda_r(cdda_r));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    // One cycle as ss_cbus makes it: the request from a clock edge until the clock
    // after ready. A 16-bit register at a longword address is on D31-D16 (be 1100);
    // at +2 (lo) on D15-D0.
    task automatic cyc(input logic w, input logic [19:0] a, input logic [15:0] d,
                       output logic [15:0] q, input logic lo = 1'b0);
        @(posedge clk);
        req <= 1'b1; we <= w; ofs <= a + (lo ? 20'd2 : 20'd0);
        be <= lo ? 4'b0011 : 4'b1100; wdat <= lo ? {16'hDEAD, d} : {d, 16'hDEAD};
        do @(posedge clk); while (!ready);
        q = lo ? rdat[15:0] : rdat[31:16];
        if (rdat[31:16] != rdat[15:0]) fail("cdb: the two halves differ");
        req <= 1'b0; we <= 1'b0;
    endtask

    task automatic wr(input logic [19:0] a, input logic [15:0] d, input logic lo = 1'b0);
        logic [15:0] q;
        cyc(1'b1, a, d, q, lo);
    endtask

    task automatic rd(input logic [19:0] a, output logic [15:0] q);
        cyc(1'b0, a, 16'h0, q);
    endtask

    task automatic check_rd(input string name, input logic [19:0] a, input logic [15:0] v);
        logic [15:0] q;
        rd(a, q);
        if (q !== v) fail($sformatf("%s: H'%05x read %04x, expected %04x", name, a, q, v));
    endtask

    task automatic ce_wait(input int k);
        repeat (k) begin
            do @(posedge clk); while (!ce);
        end
    endtask

    // The monitor, on the DUT's own edges: ce_count counts i_ce; t_wr is the count at
    // the edge the DUT takes a CR4 write; t_cmok and t_scdq the count at the edge CMOK
    // and SCDQ were set (seen one edge later, as 0 then 1).
    int ce_count = 0, t_wr = 0, t_cmok = 0, t_scdq = 0, n_scdq = 0;
    logic cmok_q = 1'b0, scdq_q = 1'b0;
    /* verilator lint_off BLKSEQ */
    always @(posedge clk) begin
        if (dut.r_hirq[0] && !cmok_q) t_cmok = ce_count;
        if (dut.r_hirq[10] && !scdq_q) begin t_scdq = ce_count; n_scdq++; end
        cmok_q = dut.r_hirq[0];
        scdq_q = dut.r_hirq[10];
        if (ce) ce_count++;
        if (req && we && ofs == CR4 && !ready) t_wr = ce_count;
    end
    /* verilator lint_on BLKSEQ */

    // A command: CR1-CR4 written; CMOK clear at once and for CMD-1 more i_ce, set at
    // CMD i_ce after the CR4 write; then the response and the HIRQ flags.
    task automatic command(input string name, input logic [15:0] c1,
                           input logic [15:0] e1, input logic [15:0] e2,
                           input logic [15:0] e3, input logic [15:0] e4,
                           input logic [15:0] flags, input logic [15:0] hirq0 = 16'h0);
        logic [15:0] q;
        wr(HIRQ, hirq0 | CMOK);                 // every flag but CMOK cleared
        rd(HIRQ, q);
        if (!q[0]) fail($sformatf("cdb_cmd %s: CMOK not set before the command", name));
        wr(CR1, c1); wr(CR2, 16'h0000); wr(CR3, 16'h0000);
        wr(CR4, 16'h0000);
        rd(HIRQ, q);
        if (q[0]) fail($sformatf("cdb_cmd %s: CMOK still set after CR4", name));
        ce_wait(CMD + 2);
        if (t_cmok - t_wr != CMD)
            fail($sformatf("cdb_cmd %s: CMOK after %0d i_ce, expected %0d",
                           name, t_cmok - t_wr, CMD));
        check_rd({"cdb_cmd ", name, " CR1"}, CR1, e1);
        check_rd({"cdb_cmd ", name, " CR2"}, CR2, e2);
        check_rd({"cdb_cmd ", name, " CR3"}, CR3, e3);
        check_rd({"cdb_cmd ", name, " CR4"}, CR4, e4);     // ends the pending state
        rd(HIRQ, q);
        if ((q & ~SCDQ) !== (CMOK | flags))
            fail($sformatf("cdb_cmd %s: HIRQ %04x, expected %04x", name, q, CMOK | flags));
    endtask

    initial begin
        logic [15:0] q;
        int ces, t;
        $display("ss_cdblock_tb: PERIOD %0d, CMD_CLOCKS %0d", PERIOD, CMD);
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);

        // cdb_reset, cdb_sig: three periods pass before the host reads the signature
        if (!irq) fail("cdb_reset: o_irq");
        ce_wait(3 * PERIOD);
        check_rd("cdb_reset", CR1, 16'h0043);
        check_rd("cdb_reset", CR2, 16'h4442);
        check_rd("cdb_reset", CR3, 16'h4C4F);
        check_rd("cdb_reset", CR4, 16'h434B);
        check_rd("cdb_reset", HIRQ, 16'hFFFF);
        check_rd("cdb_reset", HMASK, 16'hFFFF);
        check_rd("cdb_reset", DTR, 16'hFFFF);
        // the CR4 read above releases the reports
        ce_wait(PERIOD + 1);
        check_rd("cdb_sig: a report after the CR4 read", CR1, 16'h27FF);
        rd(CR4, q);

        // cdb_cmd
        command("00 status",  16'h0000, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 0);
        command("01 hw info", 16'h0100, 16'h0700, 16'h0201, 16'h0000, 16'h0400, 0);
        command("02 TOC",     16'h0200, 16'h0700, 16'h00CC, 16'h0000, 16'h0000, DRDY);
        command("03 sess 0",  16'h0300, 16'h0700, 16'h0000, 16'h01FF, 16'hFFFF, 0);
        command("03 sess 1",  16'h0301, 16'h0700, 16'h0000, 16'h0100, 16'h0000, 0);
        command("03 sess 2",  16'h0302, 16'h0700, 16'h0000, 16'hFFFF, 16'hFFFF, 0);
        command("04 init",    16'h0400, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF, ESEL);
        command("06 end",     16'h0600, 16'h07FF, 16'hFFFF, 16'h0000, 16'h0000, EHST);
        command("48 reset s", 16'h4800, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF, ESEL);
        command("75 abort f", 16'h7500, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF, EFLS);
        command("E0 auth",    16'hE000, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF, EFLS);
        command("E1 auth st", 16'hE100, 16'h0700, 16'h0000, 16'h0000, 16'h0000, 0);
        command("10 reject",  16'h1000, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 0);

        // cdb_hirq, from reset (HIRQ H'FFFF)
        rst_n <= 1'b0;
        repeat (2) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
        wr(HIRQ, 16'hF0F0);
        check_rd("cdb_hirq AND", HIRQ, 16'hF0F0);
        wr(HIRQ, 16'h3CFF);
        check_rd("cdb_hirq AND", HIRQ, 16'h30F0);
        wr(HMASK, 16'h0F0F);
        check_rd("cdb_hirq HMASK", HMASK, 16'h0F0F);
        @(posedge clk);
        if (irq) fail("cdb_hirq: o_irq with HIRQ & HMASK = 0");
        wr(HMASK, 16'h0010, 1'b1);              // on the low half
        check_rd("cdb_hirq HMASK low half", HMASK, 16'h0010);
        @(posedge clk);
        if (!irq) fail("cdb_hirq: no o_irq with HIRQ & HMASK = H'0010");
        wr(HMASK, 16'h0000);

        // Init clears DRDY, BFUL and PEND (HIRQ &= H'FFE5) before CMOK and ESEL: from
        // H'801E (bits 15 and 4-1 set, written as an AND onto H'FFFF after a reset)
        rst_n <= 1'b0;
        repeat (2) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
        command("04 init AND", 16'h0400, 16'h07FF, 16'hFFFF, 16'hFFFF, 16'hFFFF,
                ESEL | (16'h801E & 16'hFFE5), 16'h801E);

        // cdb_pend: a response stays through several periods until CR4 is read
        wr(HIRQ, 16'h0000);
        wr(CR1, 16'h0100); wr(CR2, 0); wr(CR3, 0); wr(CR4, 0);
        ce_wait(3 * PERIOD);
        check_rd("cdb_pend CR1", CR1, 16'h0700);
        check_rd("cdb_pend CR2", CR2, 16'h0201);
        check_rd("cdb_pend CR3", CR3, 16'h0000);
        rd(HIRQ, q);
        if ((q & SCDQ) != 16'h0) fail("cdb_pend: a report while pending");
        rd(CR4, q);
        if (q !== 16'h0400) fail("cdb_pend CR4");
        // a CR1 write alone also holds reports off
        wr(CR1, 16'h0000);
        ce_wait(2 * PERIOD);
        rd(HIRQ, q);
        if ((q & SCDQ) != 16'h0) fail("cdb_pend: a report after a CR1 write");
        rd(CR4, q);

        // cdb_period: the next report, then the time between two
        wr(HIRQ, 16'h0000);
        t = n_scdq;
        while (n_scdq == t) @(posedge clk);
        check_rd("cdb_period CR1", CR1, 16'h27FF);
        check_rd("cdb_period CR2", CR2, 16'hFFFF);
        check_rd("cdb_period CR3", CR3, 16'hFFFF);
        check_rd("cdb_period CR4", CR4, 16'hFFFF);
        rd(HIRQ, q);
        if (!q[10]) fail("cdb_period: no SCDQ");
        wr(HIRQ, 16'h0000);
        ces = t_scdq; t = n_scdq;
        while (n_scdq == t) @(posedge clk);
        if (t_scdq - ces != PERIOD)
            fail($sformatf("cdb_period: %0d i_ce between reports", t_scdq - ces));

        // cdb_off
        cd_on <= 1'b0;
        @(posedge clk);
        @(posedge clk);
        req <= 1'b1; we <= 1'b0; ofs <= CR1; be <= 4'b1100;
        #1;
        if (!ready || rdat !== 32'h0) fail("cdb_off: not answered at once with 0");
        @(posedge clk);
        req <= 1'b0;
        @(posedge clk);
        if (irq) fail("cdb_off: o_irq");
        cd_on <= 1'b1;
        @(posedge clk);
        check_rd("cdb_off CR1", CR1, 16'h0043);
        check_rd("cdb_off CR4", CR4, 16'h434B);
        check_rd("cdb_off HIRQ", HIRQ, 16'hFFFF);

        if (errors != 0) $fatal(1, "ss_cdblock_tb: %0d failures", errors);
        $display("ss_cdblock_tb: PASS");
        $finish;
    end

    initial begin
        #5ms;
        $fatal(1, "ss_cdblock_tb: timeout");
    end
endmodule
`default_nettype wire
