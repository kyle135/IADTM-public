//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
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
//      ss_cdblock_fw_check does the same for FIRMWARE = 1 (Gate 10 step 5), with a stand-in for
//      the firmware and for the data port's engine. What the commands do is tested with the
//      real ones (cdfw_sim in qmtech_xc7k325t/ss, a check for every command).
//        fw_reset    HIRQ H'0BE1, the mask 0, "CDBLOCK"; a report before it is read is dropped
//        fw_cmd      200 commands: CR1-CR4 reach the firmware as written; CMOK clears at the
//                    CR4 write; the response, CMOK and its causes come in one clock; reports
//                    are dropped until CR4 has been read, their causes are not
//        fw_hirq     the host clearing causes while others come at any clock: none is lost,
//                    none comes twice
//        fw_port     words read 16 and 32 bits at a time, at both addresses, while the engine
//                    makes them wait; H'FFFF when none are to come; the same written
//        fw_off      CDOFF: as after reset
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
    logic        ready, irq;
    logic [31:0] rdat;

    ss_cdblock #(.PERIOD(PERIOD), .CMD_CLOCKS(CMD)) dut (
        .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n), .i_cd_on(cd_on),
        .i_req(req), .i_ofs(ofs), .i_we(we), .i_be(be), .i_wdat(wdat),
        .o_ready(ready), .o_rdat(rdat), .o_irq(irq), .o_fw_cmd(), .o_fw_cr(), .i_fw_set(1'b0), .i_fw_resp(1'b0),
        .i_fw_peri(1'b0), .i_fw_cr('0), .i_fw_hirq('0), .i_rd_more(1'b0), .i_rd_valid(1'b0), .i_rd_data('0),
        .o_rd_take(), .o_wr_valid(), .o_wr_data(), .i_wr_ready(1'b1));
    ss_cdblock_fw_check u_fw (.clk(clk));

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

        wait (u_fw.done);
        errors += u_fw.errors;
        if (errors != 0) $fatal(1, "ss_cdblock_tb: %0d failures", errors);
        $display("ss_cdblock_tb: PASS");
        $finish;
    end

    initial begin
        #5ms;
        $fatal(1, "ss_cdblock_tb: timeout");
    end
endmodule

module ss_cdblock_fw_check (input wire clk);
    localparam logic [19:0] HIRQ = 20'h90008, HMASK = 20'h9000C, CR1 = 20'h90018, CR4 = 20'h90024;
    localparam logic [15:0] CMOK = 16'h0001, SCDQ = 16'h0400;
    int errors = 0;
    bit done = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    logic        rst_n = 1'b0, cd_on = 1'b1, req = 1'b0, we = 1'b0;
    logic [19:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0;
    wire         ready, irq, cmd, take, wv;
    wire  [31:0] rdat;
    wire  [63:0] cr;
    wire  [15:0] wd;
    logic        set = 1'b0, resp = 1'b0, peri = 1'b0;
    logic [63:0] fcr = '0;
    logic [15:0] fhirq = '0;
    ss_cdblock #(.FIRMWARE(1'b1)) dut (
        .i_clk(clk), .i_ce(1'b1), .i_rst_n(rst_n), .i_cd_on(cd_on), .i_req(req), .i_ofs(ofs), .i_we(we), .i_be(be),
        .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat), .o_irq(irq), .o_fw_cmd(cmd), .o_fw_cr(cr), .i_fw_set(set),
        .i_fw_resp(resp), .i_fw_peri(peri), .i_fw_cr(fcr), .i_fw_hirq(fhirq), .i_rd_more(more), .i_rd_valid(rv),
        .i_rd_data(rd_d), .o_rd_take(take), .o_wr_valid(wv), .o_wr_data(wd), .i_wr_ready(wr));

    // The engine: n_more words to come, word k being f(k); there at random times
    function automatic logic [15:0] f(input int k); return 16'(k * 40503 + 77); endfunction
    int          n_more = 0, k_rd = 0;
    logic        r_there = 1'b0, wr = 1'b1;
    wire         more = n_more > 0, rv = more && r_there;
    wire  [15:0] rd_d = rv ? f(k_rd) : 16'hBAD0;
    logic [15:0] got [$];
    always @(posedge clk) begin
        if (take) begin
            if (!rv) fail("fw_port: a word taken that is not there");
            k_rd <= k_rd + 1; n_more <= n_more - 1;
        end
        r_there <= (r_there && !take) || $urandom_range(3) == 0;
        if (wv && wr) got.push_back(wd);
        wr <= $urandom_range(2) != 0;
    end

    task automatic cyc(input logic w, input logic [19:0] a, input logic [3:0] b, input logic [31:0] d, output logic [31:0] q);
        @(posedge clk);
        req <= 1'b1; we <= w; ofs <= a; be <= b; wdat <= d;
        do @(posedge clk); while (!ready);
        q = rdat;
        req <= 1'b0; we <= 1'b0;
    endtask
    task automatic wr16(input logic [19:0] a, input logic [15:0] d);
        logic [31:0] q;
        cyc(1'b1, a, 4'b1100, {d, 16'hDEAD}, q);
    endtask
    task automatic rd16(input logic [19:0] a, output logic [15:0] v);
        logic [31:0] q;
        cyc(1'b0, a, 4'b1100, 0, q);
        v = q[31:16];
    endtask
    task automatic expect_rd(input string s, input logic [19:0] a, input logic [15:0] v);
        logic [15:0] q;
        rd16(a, q);
        if (q !== v) fail($sformatf("%s: H'%05x read %04x, expected %04x", s, a, q, v));
    endtask
    task automatic expect_cr(input string s, input logic [63:0] v);
        for (int i = 0; i < 4; i++) expect_rd(s, CR1 + 20'(4 * i), v[63 - 16*i -: 16]);
    endtask
    task automatic say(input logic r, input logic p, input logic [63:0] c, input logic [15:0] h);
        @(posedge clk);
        set <= 1'b1; resp <= r; peri <= p; fcr <= c; fhirq <= h;
        @(posedge clk);
        set <= 1'b0; resp <= 1'b0; peri <= 1'b0; fcr <= 64'hBAD1_BAD2_BAD3_BAD4; fhirq <= 16'hFFFF;
    endtask

    // Causes under way: HIRQ from what the host and the firmware do, on the clocks they do it
    logic [15:0] m_hirq = 16'h0BE1;
    logic        q_first = 1'b1, up = 1'b0;     // up: out of reset for a clock and more
    always @(posedge clk) begin
        automatic logic [15:0] n = m_hirq;
        if (req && q_first && we && ofs == HIRQ) n &= wdat[31:16];
        if (req && q_first && we && ofs == CR4)  n &= ~CMOK;
        if (set) n |= fhirq | ((resp && cmd) ? CMOK : 16'h0);
        if (!rst_n || !cd_on) n = 16'h0BE1;
        if (up && dut.r_hirq !== m_hirq) begin fail($sformatf("fw_hirq: %04x, expected %04x", dut.r_hirq, m_hirq)); n = dut.r_hirq; end
        m_hirq  <= n;
        q_first <= !req || ready;
    end
    // A response is there at the clock CMOK is
    logic [63:0] w_resp = '0;
    logic        q_cmok = 1'b1;
    always @(posedge clk) begin
        if (up && dut.r_hirq[0] && !q_cmok && cr !== w_resp) fail("fw_cmd: CMOK before the response");
        q_cmok <= dut.r_hirq[0];
        up <= rst_n && cd_on;
    end

    // One of the data port's addresses: 2 more for a word in the low half (b)
    function automatic logic [19:0] port_at(input logic wide, input logic b);
        port_at = $urandom_range(1) != 0 ? 20'h18000 : wide ? 20'h98000 : 20'h90000;
        if (!wide && b) port_at = port_at + 20'd2;
    endfunction

    initial begin
        logic [63:0] c, a, p;
        logic [31:0] q;
        logic [15:0] v, h;
        int n, k0;
        bit wide, b;
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        @(posedge clk);
        say(1'b0, 1'b1, 64'h1, SCDQ);
        say(1'b1, 1'b0, 64'h2, 16'h0);          // An answer nobody waits for
        expect_rd("fw_reset", HIRQ, 16'h0BE1 | SCDQ); expect_rd("fw_reset", HMASK, 16'h0000);
        if (irq) fail("fw_reset: o_irq");
        expect_cr("fw_reset", 64'h0043_4442_4C4F_434B);
        say(1'b0, 1'b1, 64'h2712_3456_789A_BCDE, 16'h0);
        expect_cr("fw_reset: a report after it", 64'h2712_3456_789A_BCDE);
        wr16(HMASK, 16'h0400);
        repeat (2) @(posedge clk);
        if (!irq) fail("fw_reset: no o_irq with SCDQ let through");
        wr16(HIRQ, 16'hFBFF);
        repeat (2) @(posedge clk);
        if (irq) fail("fw_reset: o_irq with SCDQ cleared");

        for (int i = 0; i < 200; i++) begin
            c = {$urandom, $urandom}; a = {$urandom, $urandom}; p = {$urandom, $urandom}; h = 16'($urandom) & 16'hFFFE;
            wr16(HIRQ, CMOK);
            for (int j = 0; j < 4; j++) begin
                if (cmd) fail("fw_cmd: before CR4");
                fork
                    wr16(CR1 + 20'(4 * j), c[63 - 16*j -: 16]);
                    if (j == 3) say(1'b0, 1'b0, p, 16'h0800);   // On the clock that clears CMOK
                join
                if (j == 0) say(1'b0, 1'b1, p, 16'h0);      // Between CR1 and CR4: dropped
            end
            if (!cmd || cr !== c) fail($sformatf("fw_cmd: the firmware sees %016x, expected %016x", cr, c));
            expect_rd("fw_cmd: CMOK clear", HIRQ, 16'h0800);
            if (i[0]) rd16(CR4, v);                     // Too early: ends nothing
            say(1'b0, 1'b1, p, SCDQ);
            say(1'b0, 1'b0, p, 16'h0004);
            expect_rd("fw_cmd: causes while it waits", HIRQ, 16'h0C04);
            if (cr !== c) fail("fw_cmd: the command changed while it waits");
            w_resp = a;
            repeat ($urandom_range(4)) @(posedge clk);
            say(1'b1, 1'b0, a, h);
            repeat (2) @(posedge clk);
            if (cmd) fail("fw_cmd: still asked");
            say(1'b0, 1'b1, p, SCDQ);
            expect_rd("fw_cmd: causes", HIRQ, h | CMOK | 16'h0C04);
            expect_cr("fw_cmd: the response", a);
            say(1'b0, 1'b1, p, SCDQ);
            expect_cr("fw_cmd: the next report", p);
        end

        fork
            for (int i = 0; i < 2000; i++) begin
                say(1'b0, 1'($urandom), {$urandom, $urandom}, 16'(1 << $urandom_range(1, 15)));
                repeat ($urandom_range(3)) @(posedge clk);
            end
            for (int i = 0; i < 1000; i++) begin
                b = 1'($urandom);
                cyc(b, HIRQ, 4'b1100, {16'($urandom), 16'h0}, q);
            end
        join
        rd16(CR4, v);

        wr16(HIRQ, 16'h0);
        say(1'b1, 1'b0, 64'h0, 16'h0);
        expect_rd("fw_hirq: an answer nobody waits for", HIRQ, 16'h0);

        // The port: a run of words of any length, in cycles of either width, some beyond its end
        for (int i = 0; i < 300; i++) begin
            n = $urandom_range(40); k0 = k_rd; n_more = n;
            for (int j = 0; j < n + 4; ) begin
                wide = 1'($urandom); b = 1'($urandom);
                cyc(1'b0, port_at(wide, b), wide ? 4'b1111 : b ? 4'b0011 : 4'b1100, 0, q);
                if ((wide || !b) && q[31:16] !== (j < n ? f(k0 + j) : 16'hFFFF))
                    fail($sformatf("fw_port: word %0d of %0d read %04x", j, n, q[31:16]));
                if (wide) j++;
                if ((wide || b) && q[15:0] !== (j < n ? f(k0 + j) : 16'hFFFF))
                    fail($sformatf("fw_port: word %0d of %0d read %04x", j, n, q[15:0]));
                j++;
            end
            if (k_rd != k0 + n) fail("fw_port: words lost");
            got.delete();
            for (int j = 0; j < n; ) begin
                wide = 1'($urandom); b = 1'($urandom);
                if (j == n - 1) wide = 1'b0;
                cyc(1'b1, port_at(wide, b), wide ? 4'b1111 : b ? 4'b0011 : 4'b1100,
                    wide ? {f(j), f(j + 1)} : b ? {16'hBAD0, f(j)} : {f(j), 16'hBAD0}, q);
                j += wide ? 2 : 1;
            end
            repeat (2) @(posedge clk);
            if (got.size() != n) fail($sformatf("fw_port: %0d words written, %0d came", n, got.size()));
            foreach (got[j]) if (got[j] !== f(j)) fail("fw_port: a wrong word written");
        end

        // H'18000 has the port alone: no register answers or changes there
        wr16(HMASK, 16'h0A5A);
        wr16(20'h1800C, 16'hFFFF); wr16(20'h10000, 16'hFFFF);
        expect_rd("fw_area1", 20'h1800C, 16'hFFFF); expect_rd("fw_area1", HMASK, 16'h0A5A);

        wr16(CR1, 16'h1234); wr16(CR4, 16'h5678); wr16(HMASK, 16'hFFFF);
        cd_on <= 1'b0;
        repeat (3) @(posedge clk);
        if (cmd || irq) fail("fw_off: a command or an interrupt");
        cd_on <= 1'b1;
        @(posedge clk);
        expect_rd("fw_off", HIRQ, 16'h0BE1); expect_rd("fw_off", HMASK, 16'h0);
        expect_cr("fw_off", 64'h0043_4442_4C4F_434B);
        $display("ss_cdblock_fw_check: %0d failures", errors);
        done = 1;
    end
endmodule
`default_nettype wire
