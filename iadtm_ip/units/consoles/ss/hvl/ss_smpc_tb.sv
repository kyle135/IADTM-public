//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_smpc_tb.sv
//  Module:      ss_smpc_tb
//  Description:
//      Self-checking testbench for ss_smpc alone (Saturn Gate 3 step 2, doc/SS_GATE3.md),
//      driving its register port as the SH-2 does: SF set, the IREGs, COMREG, then SF
//      polled. i_ce comes every fourth clock; SMPC_HZ is 2000 (an RTC second is 2000
//      i_ce) and LONG_CLOCKS 500, so the RTC's carries and the long commands are short.
//
//      The RTC reference here counts days (Hinnant's days-from-civil), independent of the
//      DUT's BCD carries; the expected time is the set time plus the whole seconds of
//      i_ce counted from SETTIME's end to INTBACK's.
//
//      Named checks:
//        smpc_cmd      every command: OREG31 = its code as soon as COMREG is written, SF
//                      still 1 until its end, then 0; its time in i_ce (30, 40, 70 us,
//                      300 us for INTBACK, LONG_CLOCKS for SYSRES and CKCHG)
//        smpc_busy     a COMREG write while a command runs is ignored; SF can't be
//                      cleared by a write
//        smpc_outputs  slave, 68000, CD and clock after each command; SYSRES holds
//                      o_sys_reset and o_dev_reset for its whole time, CKCHG only
//                      o_dev_reset; both turn the slave and the 68000 off as they start
//        smpc_nmi      NMIREQ and CKCHG each give one NMI of one whole SMPC clock, after
//                      their end; no other command gives one
//        smpc_intback  OREG0-15 and SR after INTBACK's status part; one SMPC interrupt
//                      of one SMPC clock; without IREG0 bit 0 the OREGs keep their values
//        smpc_rtc      SETTIME then INTBACK across second, minute, hour, day, month, year
//                      and century ends, 30- and 31-day months, leap and non-leap Februaries
//                      (1996, 1900-type 2100, 2000); the cold-reset time; STE
//        smpc_smem     SETSMEM's four bytes in OREG12-15, kept over SYSRES
//        smpc_button   SR's RESB follows the button at each V-blank start; RESDISA (the
//                      power-on state): no NMI; RESENAB: one NMI after the button is held
//                      for 3 V-blank starts, none for 2, one per press
//        smpc_peri     INTBACK's peripheral data (Gate 9, doc/SS_GATE9.md): the status
//                      part then continue (IREG0 bit 7 inverted), the peripheral data
//                      alone, break, time over at the V-blank start, a write that
//                      doesn't invert bit 7; port modes 15-byte, 255-byte and 0-byte on
//                      either port; no pad, one, two; every button alone; SR, SF and the
//                      interrupts. The bytes expected come from the SMPC manual's tables
//                      here (table 3.10, the digital device; figure 3.14, the port
//                      status), not from the DUT's input order.
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-23 (Gate 9: smpc_peri)
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_smpc_tb;

    localparam int HZ   = 2000;
    localparam int LONG = 500;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce = (n[1:0] == 2'd3);

    logic       req = 1'b0, we = 1'b0, vblank_in = 1'b0, btn = 1'b0;
    logic [6:0] ofs = '0;
    logic [7:0] wdat = '0, rdat;
    logic       ready, slave_on, snd_on, cd_on, clk352, sys_reset, dev_reset, nmi, irq;
    logic       pad_irq;
    logic [15:0] pad1 = '0, pad2 = '0;

    ss_smpc #(.SMPC_HZ(HZ), .LONG_CLOCKS(LONG)) dut (
        .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n),
        .i_req(req), .i_ofs(ofs), .i_we(we), .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat),
        .o_slave_on(slave_on), .o_snd_on(snd_on), .o_cd_on(cd_on), .o_clk352(clk352),
        .o_sys_reset(sys_reset), .o_dev_reset(dev_reset), .o_nmi(nmi), .o_irq(irq),
        .o_pad_irq(pad_irq), .i_vblank_in(vblank_in), .i_pad1(pad1), .i_pad2(pad2),
        .i_reset_btn(btn), .i_area(4'hC));

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    //-----------------------------------------------------------------------------------
    // Register port: one byte per cycle (ready is the request)
    //-----------------------------------------------------------------------------------
    localparam logic [6:0] O_COMREG = 7'h1F, O_SR = 7'h61, O_SF = 7'h63;
    function automatic logic [6:0] o_ireg(input int k); return 7'(1 + 2 * k);    endfunction
    function automatic logic [6:0] o_oreg(input int k); return 7'(8'h21 + 2 * k); endfunction

    task automatic wr(input logic [6:0] o, input logic [7:0] d);
        @(negedge clk); req = 1'b1; we = 1'b1; ofs = o; wdat = d;
        @(negedge clk); req = 1'b0; we = 1'b0;
    endtask
    task automatic rd(input logic [6:0] o, output logic [7:0] d);
        @(negedge clk); req = 1'b1; we = 1'b0; ofs = o;
        #1 d = rdat;
        @(negedge clk); req = 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // Monitors: NMI and interrupt pulses, i_ce counts
    //-----------------------------------------------------------------------------------
    int nmis = 0, irqs = 0, nmi_len = 0, irq_len = 0;
    logic nmi_q = 1'b0, irq_q = 1'b0;
    always @(posedge clk) if (rst_n) begin
        // a pulse starts after an i_ce clock and ends after the next one
        if (nmi && !nmi_q) begin nmis++; nmi_len = 0; end
        if (nmi && ce) nmi_len++;
        if (!nmi && nmi_q && nmi_len != 1) fail($sformatf("smpc_nmi: %0d SMPC clocks", nmi_len));
        if (irq && !irq_q) begin irqs++; irq_len = 0; end
        if (irq && ce) irq_len++;
        if (!irq && irq_q && irq_len != 1) fail($sformatf("smpc_intback: irq %0d SMPC clocks", irq_len));
        nmi_q <= nmi; irq_q <= irq;
    end

    // i_ce since the last SETTIME ended (the RTC's second restarts there)
    int unsigned ce_since_set = 0;
    always @(posedge clk) if (rst_n) begin
        if (dut.w_end && dut.r_cmd == 8'h16) ce_since_set <= 0;
        else if (ce) ce_since_set <= ce_since_set + 1;
    end
    int unsigned ce_at_intback = 0;
    always @(posedge clk) if (dut.w_end && dut.r_cmd == 8'h10) ce_at_intback <= ce_since_set;

    //-----------------------------------------------------------------------------------
    // One command: SF, the IREGs (already written), COMREG; checks OREG31, SF and time
    //-----------------------------------------------------------------------------------
    task automatic cmd(input logic [7:0] c, input int t, input string name);
        logic [7:0] d;
        int k = 0;
        rd(O_SF, d);
        if (d[0]) fail({"smpc_cmd: SF set before ", name});
        wr(O_SF, 8'h01);
        wr(O_COMREG, c);
        // count i_ce from the clock after COMREG's write to the clock SF clears
        rd(o_oreg(31), d);
        if (d != c) fail($sformatf("smpc_cmd: %s OREG31 %02x", name, d));
        k = 0;
        forever begin
            @(posedge clk);
            if (ce) k++;
            if (!dut.r_sf) break;
            if (k > t + 10) break;
        end
        // the read above took two clocks; its i_ce, if any, are counted here
        if (k < t - 1 || k > t) fail($sformatf("smpc_cmd: %s took %0d i_ce, want %0d", name, k, t));
        rd(O_SF, d);
        if (d[0]) fail({"smpc_cmd: SF still set after ", name});
    endtask

    // A command's exact time, from the COMREG write: SF clears on the t-th i_ce.
    task automatic cmd_exact(input logic [7:0] c, input int t, input string name);
        int k = 0;
        wr(O_SF, 8'h01);
        @(negedge clk); req = 1'b1; we = 1'b1; ofs = O_COMREG; wdat = c;
        @(posedge clk);                         // the write
        @(negedge clk); req = 1'b0; we = 1'b0;
        if (dut.r_oreg[31] != c) fail($sformatf("smpc_cmd: %s OREG31 %02x", name, dut.r_oreg[31]));
        if (!dut.r_sf) fail({"smpc_cmd: SF clear at once for ", name});
        forever begin
            @(posedge clk);
            if (ce) k++;
            #1;
            if (!dut.r_sf) break;
            if (k > t + 10) break;
        end
        if (k != t) fail($sformatf("smpc_cmd: %s took %0d i_ce, want %0d", name, k, t));
    endtask

    //-----------------------------------------------------------------------------------
    // RTC reference: days from 1970-01-01 (Hinnant), and back
    //-----------------------------------------------------------------------------------
    typedef struct { int y, mo, d, h, mi, s; } date_t;

    function automatic longint days_from_civil(input int y0, input int m, input int d);
        int y = (m <= 2) ? y0 - 1 : y0;
        int era = (y >= 0 ? y : y - 399) / 400;
        int yoe = y - era * 400;
        int doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1;
        int doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        return longint'(era) * 146097 + doe - 719468;
    endfunction

    function automatic date_t add_seconds(input date_t t, input longint secs);
        date_t r;
        longint z, total = days_from_civil(t.y, t.mo, t.d) * 86400 +
                           t.h * 3600 + t.mi * 60 + t.s + secs;
        longint days = total / 86400, sod = total % 86400;
        int era, doe, yoe, y, doy, mp;
        z = days + 719468;
        era = int'(z / 146097);
        doe = int'(z - longint'(era) * 146097);
        yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
        y = yoe + era * 400;
        doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
        mp = (5 * doy + 2) / 153;
        r.d  = doy - (153 * mp + 2) / 5 + 1;
        r.mo = mp < 10 ? mp + 3 : mp - 9;
        r.y  = r.mo <= 2 ? y + 1 : y;
        r.h  = int'(sod / 3600); r.mi = int'((sod / 60) % 60); r.s = int'(sod % 60);
        return r;
    endfunction

    function automatic int wday(input date_t t);   // 0 Sunday; 1970-01-01 was a Thursday
        longint d = days_from_civil(t.y, t.mo, t.d);
        return int'(((d % 7) + 7 + 4) % 7);
    endfunction

    function automatic logic [7:0] bcd(input int v); return 8'((v / 10) * 16 + v % 10); endfunction

    task automatic settime(input date_t t);
        wr(o_ireg(0), bcd(t.y / 100)); wr(o_ireg(1), bcd(t.y % 100));
        wr(o_ireg(2), {4'(wday(t)), 4'(t.mo)}); wr(o_ireg(3), bcd(t.d));
        wr(o_ireg(4), bcd(t.h)); wr(o_ireg(5), bcd(t.mi)); wr(o_ireg(6), bcd(t.s));
        cmd(8'h16, 280, "SETTIME");
    endtask

    task automatic intback_status();
        wr(o_ireg(0), 8'h01); wr(o_ireg(1), 8'h00); wr(o_ireg(2), 8'hF0);
        cmd(8'h10, 1200, "INTBACK");
    endtask

    task automatic check_time(input date_t t0, input string name);
        date_t e = add_seconds(t0, longint'(ce_at_intback / HZ));
        logic [7:0] o [8];
        for (int k = 0; k < 8; k++) rd(o_oreg(k), o[k]);
        if (o[1] != bcd(e.y / 100) || o[2] != bcd(e.y % 100) ||
            o[3] != {4'(wday(e)), 4'(e.mo)} || o[4] != bcd(e.d) ||
            o[5] != bcd(e.h) || o[6] != bcd(e.mi) || o[7] != bcd(e.s))
            fail($sformatf("smpc_rtc: %s: %02x%02x %02x %02x %02x:%02x:%02x, want %04d-%02d-%02d (wday %0d) %02d:%02d:%02d",
                           name, o[1], o[2], o[3], o[4], o[5], o[6], o[7],
                           e.y, e.mo, e.d, wday(e), e.h, e.mi, e.s));
        else $display("check smpc_rtc %s: %04d-%02d-%02d %02d:%02d:%02d (wday %0d)", name,
                      e.y, e.mo, e.d, e.h, e.mi, e.s, wday(e));
    endtask

    //-----------------------------------------------------------------------------------
    // Pads. A pad is its buttons by name; pad_in() is the DUT's input (ss.sv's order),
    // pad_bytes() the manual's: table 3.10, 1st data bits 7-0 Right, Left, Down, Up,
    // Start, A, C, B; 2nd data bits 7-3 R, X, Y, Z, L; pressed = 0. The 2nd byte's bits
    // 2-0 are not named there and are expected as 1 (VERIFY B).
    //-----------------------------------------------------------------------------------
    typedef enum int { B_RIGHT, B_LEFT, B_DOWN, B_UP, B_START, B_A, B_C, B_B,
                       B_R, B_X, B_Y, B_Z, B_L, B_N } btn_t;
    typedef logic [B_N-1:0] pad_t;              // 1 = pressed, by btn_t
    function automatic logic [15:0] pad_in(input pad_t p, input logic on);
        pad_in = {p[B_RIGHT], p[B_LEFT], p[B_DOWN], p[B_UP], p[B_START], p[B_A], p[B_C], p[B_B],
                  p[B_R], p[B_X], p[B_Y], p[B_Z], p[B_L], 2'b00, on};
    endfunction
    function automatic logic [15:0] pad_bytes(input pad_t p);
        // table 3.10's columns, bit 7 first
        btn_t d1 [8] = '{B_RIGHT, B_LEFT, B_DOWN, B_UP, B_START, B_A, B_C, B_B};
        btn_t d2 [5] = '{B_R, B_X, B_Y, B_Z, B_L};
        logic [7:0] b1 = 8'hFF, b2 = 8'hFF;
        for (int k = 0; k < 8; k++) if (p[d1[k]]) b1[7-k] = 1'b0;
        for (int k = 0; k < 5; k++) if (p[d2[k]]) b2[7-k] = 1'b0;
        return {b1, b2};
    endfunction
    // A port's expected bytes: nothing in 0-byte mode (11), H'F0 empty (figure 3.14:
    // multitap ID F, no connector), else H'F1 (directly connected), ID H'02 (table 3.10:
    // type 0, 2 bytes) and the data
    typedef struct { logic [7:0] b [5]; int n; } port_t;
    function automatic port_t port_bytes(input pad_t p, input logic on, input logic [1:0] md);
        port_t r;
        logic [15:0] d = pad_bytes(p);
        r.n = 0;
        if (md == 2'b11) return r;
        if (!on) begin r.b[0] = 8'hF0; r.n = 1; return r; end
        r.b[0] = 8'hF1; r.b[1] = 8'h02; r.b[2] = d[15:8]; r.b[3] = d[7:0]; r.n = 4;
        return r;
    endfunction

    // Wait for SF to clear (at most t i_ce); returns the i_ce counted
    task automatic wait_sf(input int t, output int k);
        k = 0;
        forever begin
            @(posedge clk);
            if (ce) k++;
            #1;
            if (!dut.r_sf || k > t) break;
        end
    endtask

    // The peripheral data with these pads and IREG1 port modes, and its checks. use:
    // 0 status then continue, 1 the data alone, 2 status then break, 3 status then time
    // over, 4 status, a write without the inversion, then continue
    task automatic peri(input pad_t p1, input logic on1, input pad_t p2, input logic on2,
                        input logic [1:0] md1, input logic [1:0] md2, input int use_,
                        input string name);
        logic [7:0] d, ir1 = {md2, md1, 4'b1000};
        logic [7:0] ex [10];
        port_t a, b;
        int ne = 0, k, irqs0;
        logic [7:0] keep [10];
        pad1 = pad_in(p1, on1); pad2 = pad_in(p2, on2);
        a = port_bytes(p1, on1, md1); b = port_bytes(p2, on2, md2);
        for (int j = 0; j < a.n; j++) ex[ne++] = a.b[j];
        for (int j = 0; j < b.n; j++) ex[ne++] = b.b[j];
        irqs0 = irqs;
        for (int j = 0; j < 10; j++) rd(o_oreg(j), keep[j]);
        wr(o_ireg(0), use_ == 1 ? 8'h00 : 8'h01); wr(o_ireg(1), ir1); wr(o_ireg(2), 8'hF0);
        wr(O_SF, 8'h01);
        wr(O_COMREG, 8'h10);
        if (use_ != 1) begin
            // the status part: its interrupt, PDE in SR, SF still set
            k = 0;
            while (irqs == irqs0 && k < 2000) begin @(posedge clk); if (ce) k++; end
            repeat (8) @(posedge clk);
            if (irqs != irqs0 + 1) fail({"smpc_peri: no status interrupt, ", name});
            rd(O_SR, d);
            if (d != 8'h60) fail($sformatf("smpc_peri: %s: SR %02x after the status, want 60", name, d));
            rd(O_SF, d);
            if (!d[0]) fail({"smpc_peri: SF clear after the status with PEN, ", name});
            for (int j = 0; j < 10; j++) rd(o_oreg(j), keep[j]);
            repeat (200) @(posedge clk);
            if (!dut.r_sf) fail({"smpc_peri: SF cleared while waiting, ", name});
            if (use_ == 2) begin
                wr(o_ireg(0), 8'h41);           // break (bit 7 unchanged)
            end else if (use_ == 3) begin
                vblank(1'b0);                   // time over
            end else begin
                if (use_ == 4) begin
                    wr(o_ireg(0), 8'h01);       // bit 7 not inverted: still on hold
                    repeat (300) @(posedge clk);
                    if (!dut.r_sf || irqs != irqs0 + 1)
                        fail({"smpc_peri: a write without the inversion went on, ", name});
                end
                wr(o_ireg(0), 8'h81);           // continue: bit 7 inverted
            end
        end
        wait_sf(1300, k);
        repeat (8) @(posedge clk);
        if (dut.r_sf) fail({"smpc_peri: SF still set at the end, ", name});
        if (use_ == 2 || use_ == 3) begin
            if (irqs != irqs0 + 1) fail({"smpc_peri: an interrupt after break or time over, ", name});
            for (int j = 0; j < 10; j++) begin
                rd(o_oreg(j), d);
                if (d != keep[j]) fail($sformatf("smpc_peri: %s: OREG%0d changed by break or time over", name, j));
            end
            return;
        end
        if (k < 1190 || k > 1201) fail($sformatf("smpc_peri: %s: the part took %0d i_ce", name, k));
        if (irqs != irqs0 + (use_ == 1 ? 1 : 2))
            fail($sformatf("smpc_peri: %s: %0d interrupts", name, irqs - irqs0));
        for (int j = 0; j < 10; j++) begin
            rd(o_oreg(j), d);
            // the data, then OREGs left as they were (by the status part, or before)
            if (j < ne && d != ex[j]) fail($sformatf("smpc_peri: %s: OREG%0d %02x, want %02x", name, j, d, ex[j]));
            if (j >= ne && d != keep[j]) fail($sformatf("smpc_peri: %s: OREG%0d %02x after the data, want it kept (%02x)", name, j, d, keep[j]));
        end
        rd(O_SR, d);
        // figure 3.13: 1, PDL = 1 (the first part), NPE = 0, RESB (0 here), P2MD, P1MD
        if (d != {4'b1100, md2, md1}) fail($sformatf("smpc_peri: %s: SR %02x, want %02x", name, d, {4'b1100, md2, md1}));
    endtask

    task automatic vblank(input logic b);
        btn = b;
        @(negedge clk); vblank_in = 1'b1;
        @(negedge clk); vblank_in = 1'b0;
        repeat (20) @(negedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin
        logic [7:0] d, o [16];
        int nmis0, irqs0;
        date_t t;

        repeat (8) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;

        // Power-on state
        if (slave_on || snd_on || !cd_on || clk352 || sys_reset || dev_reset || nmi || irq)
            fail("smpc_outputs: power-on state");

        // The cold-reset time, read soon after reset (STE 0, RESD 1, OREG9 = i_area)
        intback_status();
        for (int k = 0; k < 16; k++) rd(o_oreg(k), o[k]);
        if (o[0] != 8'h40) fail($sformatf("smpc_intback: OREG0 %02x, want 40", o[0]));
        if (o[8] != 8'h00 || o[9] != 8'h0C) fail("smpc_intback: OREG8/9");
        if (o[10] != 8'h34) fail($sformatf("smpc_intback: OREG10 %02x, want 34", o[10]));
        if (o[11] != 8'h40) fail($sformatf("smpc_intback: OREG11 %02x, want 40", o[11]));
        for (int k = 12; k < 16; k++) if (o[k] != 8'h00) fail("smpc_intback: SMEM after reset");
        rd(O_SR, d);
        if (d != 8'h40) fail($sformatf("smpc_intback: SR %02x, want 40", d));
        if (irqs != 1) fail($sformatf("smpc_intback: %0d interrupts, want 1", irqs));
        t = '{1993, 12, 31, 23, 59, 59};
        // ce_since_set counts from reset here (no SETTIME yet)
        check_time(t, "cold reset");

        // Every command's time, exactly
        cmd_exact(8'h00, 120,  "MSHON");
        cmd_exact(8'h02, 120,  "SSHON");
        if (!slave_on) fail("smpc_outputs: SSHON");
        cmd_exact(8'h03, 120,  "SSHOFF");
        if (slave_on) fail("smpc_outputs: SSHOFF");
        cmd_exact(8'h06, 120,  "SNDON");
        if (!snd_on) fail("smpc_outputs: SNDON");
        cmd_exact(8'h07, 120,  "SNDOFF");
        if (snd_on) fail("smpc_outputs: SNDOFF");
        cmd_exact(8'h09, 160,  "CDOFF");
        if (cd_on) fail("smpc_outputs: CDOFF");
        cmd_exact(8'h08, 160,  "CDON");
        if (!cd_on) fail("smpc_outputs: CDON");
        cmd_exact(8'h17, 160,  "SETSMEM");
        cmd_exact(8'h16, 280,  "SETTIME");
        cmd_exact(8'h10, 1200, "INTBACK");
        cmd_exact(8'h19, 120,  "RESENAB");
        cmd_exact(8'h1A, 120,  "RESDISA");
        cmd_exact(8'h05, 120,  "an unknown code");
        if (nmis != 0) fail("smpc_nmi: an NMI from a command that has none");

        // NMIREQ: one NMI, after the command's end
        nmis0 = nmis;
        cmd_exact(8'h18, 120, "NMIREQ");
        if (nmis != nmis0) fail("smpc_nmi: NMIREQ's NMI before its end");
        repeat (16) @(posedge clk);
        if (nmis != nmis0 + 1) fail("smpc_nmi: NMIREQ");

        // A COMREG write while busy is ignored; a write of SF = 0 doesn't clear it
        wr(O_SF, 8'h01);
        wr(O_COMREG, 8'h06);                    // SNDON
        repeat (40) @(negedge clk);
        wr(O_COMREG, 8'h02);                    // SSHON, ignored
        wr(O_SF, 8'h00);
        if (!dut.r_sf) fail("smpc_busy: SF cleared by a write");
        if (dut.r_oreg[31] != 8'h06) fail("smpc_busy: OREG31 changed");
        wait (!dut.r_sf);
        @(negedge clk);
        if (slave_on || !snd_on) fail("smpc_busy: the ignored SSHON ran");

        // CKCHG352: the slave and the 68000 off at once, o_dev_reset only, the clock and
        // an NMI at its end
        cmd_exact(8'h02, 120, "SSHON");
        nmis0 = nmis;
        wr(O_SF, 8'h01);
        wr(O_COMREG, 8'h0E);
        @(negedge clk);
        if (slave_on || snd_on) fail("smpc_outputs: CKCHG352 didn't turn the slave and 68000 off");
        if (!dev_reset || sys_reset) fail("smpc_outputs: CKCHG352's resets");
        wait (!dut.r_sf);
        @(negedge clk);
        if (dev_reset || !clk352) fail("smpc_outputs: after CKCHG352");
        repeat (16) @(posedge clk);
        if (nmis != nmis0 + 1) fail("smpc_nmi: CKCHG352");
        nmis0 = nmis;
        cmd_exact(8'h0F, LONG, "CKCHG320");
        repeat (16) @(posedge clk);
        if (clk352) fail("smpc_outputs: CKCHG320");
        if (nmis != nmis0 + 1) fail("smpc_nmi: CKCHG320");

        // SETSMEM, then SYSRES keeps it
        wr(o_ireg(0), 8'hA5); wr(o_ireg(1), 8'h5A); wr(o_ireg(2), 8'h01); wr(o_ireg(3), 8'hFE);
        cmd(8'h17, 160, "SETSMEM");
        cmd_exact(8'h02, 120, "SSHON");
        cmd_exact(8'h06, 120, "SNDON");
        nmis0 = nmis;
        wr(O_SF, 8'h01);
        wr(O_COMREG, 8'h0D);
        @(negedge clk);
        if (!sys_reset || !dev_reset || slave_on || snd_on) fail("smpc_outputs: SYSRES's start");
        begin
            int k = 0;
            while (dut.r_sf) begin
                @(posedge clk); #1;
                if (dut.r_sf && (!sys_reset || !dev_reset)) k++;
            end
            if (k != 0) fail("smpc_outputs: SYSRES let a reset go early");
        end
        @(negedge clk);
        if (sys_reset || dev_reset || slave_on || snd_on || !cd_on)
            fail("smpc_outputs: after SYSRES");
        repeat (16) @(posedge clk);
        if (nmis != nmis0) fail("smpc_nmi: SYSRES gave an NMI");
        intback_status();
        for (int k = 12; k < 16; k++) rd(o_oreg(k), o[k]);
        if (o[12] != 8'hA5 || o[13] != 8'h5A || o[14] != 8'h01 || o[15] != 8'hFE)
            fail($sformatf("smpc_smem: %02x %02x %02x %02x", o[12], o[13], o[14], o[15]));
        else $display("check smpc_smem: A5 5A 01 FE after SYSRES");

        // OREG10/11 with the 68000 on, the CD off and the 352 clock; RESENAB in OREG0
        cmd_exact(8'h06, 120, "SNDON");
        cmd_exact(8'h09, 160, "CDOFF");
        cmd_exact(8'h0E, LONG, "CKCHG352");
        cmd_exact(8'h06, 120, "SNDON");
        cmd_exact(8'h19, 120, "RESENAB");
        intback_status();
        rd(o_oreg(0), o[0]); rd(o_oreg(10), o[10]); rd(o_oreg(11), o[11]);
        if (o[0] != 8'h80 || o[10] != 8'h75 || o[11] != 8'h00)     // STE: SETTIME above
            fail($sformatf("smpc_intback: OREG0 %02x OREG10 %02x OREG11 %02x, want 80 75 00",
                           o[0], o[10], o[11]));
        cmd_exact(8'h08, 160, "CDON");
        cmd_exact(8'h0F, LONG, "CKCHG320");

        // Without IREG0 bit 0, INTBACK leaves OREG0-15 alone (and still interrupts)
        irqs0 = irqs;
        for (int k = 0; k < 16; k++) rd(o_oreg(k), o[k]);
        wr(o_ireg(0), 8'h00); wr(o_ireg(1), 8'h00); wr(o_ireg(2), 8'hF0);
        cmd(8'h10, 1200, "INTBACK without status");
        for (int k = 0; k < 16; k++) begin
            rd(o_oreg(k), d);
            if (d != o[k]) fail($sformatf("smpc_intback: OREG%0d changed without status", k));
        end
        if (irqs != irqs0 + 1) fail("smpc_intback: no interrupt without status");

        // The RTC across its carries (STE now 1)
        begin
            // each case's wait (seconds) takes it across its boundary
            date_t cases [11] = '{
                '{1996, 2, 28, 23, 59, 58}, '{1996, 2, 29, 23, 59, 59},
                '{1997, 2, 28, 23, 59, 59}, '{2000, 2, 28, 23, 59, 59},
                '{2100, 2, 28, 23, 59, 59}, '{1999, 12, 31, 23, 59, 59},
                '{2026, 4, 30, 23, 59, 58}, '{2026, 12, 16, 12, 34, 56},
                '{2099, 12, 31, 23, 59, 59}, '{2026, 1, 31, 23, 59, 59},
                '{2026, 3, 30, 23, 59, 59}};
            int waits [11] = '{2, 1, 1, 1, 1, 1, 2, 0, 1, 1, 1};
            foreach (cases[i]) begin
                settime(cases[i]);
                repeat (HZ * 4 * waits[i]) @(posedge clk);
                intback_status();
                check_time(cases[i], $sformatf("case %0d", i));
                rd(o_oreg(0), d);
                if (!d[7]) fail("smpc_rtc: STE clear after SETTIME");
            end
        end

        // The reset button
        nmis0 = nmis;
        cmd_exact(8'h1A, 120, "RESDISA");
        vblank(1'b1); vblank(1'b1); vblank(1'b1); vblank(1'b1);
        rd(O_SR, d);
        if (!d[4]) fail("smpc_button: RESB not set with the button down");
        vblank(1'b0);
        rd(O_SR, d);
        if (d[4]) fail("smpc_button: RESB set with the button up");
        repeat (16) @(posedge clk);
        if (nmis != nmis0) fail("smpc_button: an NMI while disabled");
        cmd_exact(8'h19, 120, "RESENAB");
        vblank(1'b1); vblank(1'b1); vblank(1'b0);         // two: none
        repeat (16) @(posedge clk);
        if (nmis != nmis0) fail("smpc_button: an NMI after 2 V-blanks");
        vblank(1'b1); vblank(1'b1); vblank(1'b1);         // three: one
        repeat (16) @(posedge clk);
        if (nmis != nmis0 + 1) fail("smpc_button: no NMI after 3 V-blanks");
        vblank(1'b1); vblank(1'b1); vblank(1'b1);         // still held: no more
        repeat (16) @(posedge clk);
        if (nmis != nmis0 + 1) fail("smpc_button: a second NMI for one press");
        vblank(1'b0);
        vblank(1'b1); vblank(1'b1); vblank(1'b1);         // a new press: one more
        repeat (16) @(posedge clk);
        if (nmis != nmis0 + 2) fail("smpc_button: no NMI for the second press");
        vblank(1'b0);
        $display("check smpc_button: %0d NMIs from the button", nmis - nmis0);

        // INTBACK's peripheral data
        begin
            pad_t z = '0, all = '1, r1, r2;
            int np = 0;
            peri(z, 1'b0, z, 1'b0, 2'b00, 2'b00, 0, "no pads");
            peri(z, 1'b1, z, 1'b1, 2'b00, 2'b00, 0, "two pads, none pressed");
            peri(all, 1'b1, all, 1'b1, 2'b00, 2'b00, 0, "two pads, all pressed");
            for (int k = 0; k < B_N; k++) begin
                pad_t one = '0;
                one[k] = 1'b1;
                peri(one, 1'b1, z, 1'b0, 2'b00, 2'b00, 1, $sformatf("port 1, button %0d alone", k));
                peri(z, 1'b0, one, 1'b1, 2'b00, 2'b00, 1, $sformatf("port 2, button %0d alone", k));
                np += 2;
            end
            for (int k = 0; k < 6; k++) begin
                r1 = pad_t'($urandom); r2 = pad_t'($urandom);
                peri(r1, 1'b1, r2, k[0], 2'(k % 3 == 1), 2'b00, k % 2, $sformatf("random %0d", k));
            end
            peri(z, 1'b0, all, 1'b1, 2'b00, 2'b00, 0, "port 2 only");
            peri(all, 1'b1, z, 1'b0, 2'b01, 2'b01, 0, "255-byte mode");
            r1 = '0; r1[B_START] = 1'b1;
            peri(all, 1'b1, r1, 1'b1, 2'b11, 2'b00, 1, "port 1 in 0-byte mode");
            peri(r1, 1'b1, all, 1'b1, 2'b00, 2'b11, 1, "port 2 in 0-byte mode");
            peri(all, 1'b1, z, 1'b0, 2'b11, 2'b00, 0, "port 1 in 0-byte mode, port 2 empty");
            peri(all, 1'b1, r1, 1'b1, 2'b11, 2'b11, 1, "both in 0-byte mode");
            peri(all, 1'b1, all, 1'b1, 2'b00, 2'b00, 2, "break");
            peri(all, 1'b1, all, 1'b1, 2'b00, 2'b00, 3, "time over");
            peri(all, 1'b1, all, 1'b1, 2'b00, 2'b00, 4, "a write without the inversion");
            // INTBACK still works as before after them
            intback_status();
            rd(O_SR, d);
            if (d != 8'h40) fail($sformatf("smpc_peri: SR %02x after a status-only INTBACK, want 40", d));
            $display("check smpc_peri: %0d INTBACKs with peripheral data, %0d buttons alone on each port",
                     np + 18, B_N);
        end

        $display("check smpc_cmd/outputs/nmi/intback: %0d NMIs, %0d interrupts", nmis, irqs);
        if (pad_irq) fail("smpc_outputs: pad interrupt");
        if (errors != 0) $fatal(1, "ss_smpc_tb: %0d failures", errors);
        $display("ss_smpc_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
