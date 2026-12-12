//------------------------------------------------------------------------------
//  Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_tstate_tb.sv
//  Module:      z80_tstate_tb
//  Description: T-state counts against the Z80 CPU User Manual (UM0080). Each case
//               runs a short setup sequence from address 0, then the instruction under
//               test at address P, and counts enabled clocks from the M1 cycle that
//               fetches P to the M1 cycle that fetches the next instruction (the
//               fall-through address or the branch target). No wait states. CE_DIV sets
//               the clock enable (1: every clock; 6: master / 6 as in consoles/ng).
//               Interrupt cases count from the M1 cycle the response replaces to the
//               M1 cycle at the vector, and the acknowledge must hold IORQ low for two
//               T-states. Every refresh must drive {I, R} (R before the M1's increment)
//               for two T-states with MREQ low.
//               Each case also lists where its bus cycles start, as UM0080 lists machine
//               cycles: "4,3,5,3" is an M1, then bus cycles 4, 7 and 12 T-states after it
//               (internal T-states counted with the bus cycle before them). A case fails
//               if its total or any bus cycle's start differs.
//               Prints one line per mismatch and "All tests PASSED" when none.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none

module z80_tstate_tb;
    parameter int CE_DIV = 1;

    logic        clk = 1'b0, ce = 1'b1, rst_n = 1'b0;
    logic [7:0]  mem [0:65535];
    wire  [7:0]  dat_o;
    wire  [15:0] adr;
    wire         m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, halt_n, busak_n;
    int          ce_count = 0;
    logic        int_n = 1'b1, nmi_n = 1'b1;

    always #5 clk = ~clk;
    always @(negedge clk) begin
        ce_count = (ce_count == CE_DIV - 1) ? 0 : ce_count + 1;
        ce       = (ce_count == 0);
    end

    // IM 0 device: the acknowledge reads inta_vec, and the M1 and memory reads after it read
    // dev[0..dev_n-1] (the PC is held, so the address says nothing).
    logic [7:0] inta_vec = 8'hFF;
    logic [7:0] dev [0:3];
    int         dev_n = 0, dev_i = 0;
    logic       dev_arm = 1'b0, dev_rd_q = 1'b0;
    wire        dev_rd = dev_arm && (dev_i < dev_n) && !mreq_n && !rd_n;
    always @(posedge clk) if (ce) begin
        if (!rst_n) dev_arm <= 1'b0;                        // armed only by this case's acknowledge
        else if (!iorq_n && !m1_n) begin dev_arm <= (dev_n > 0); dev_i <= 0; end
        else if (dev_rd_q && !dev_rd) dev_i <= dev_i + 1;
        dev_rd_q <= dev_rd;
    end
    wire [7:0] dat_i = (!iorq_n && !m1_n) ? inta_vec : dev_rd ? dev[dev_i] : (!iorq_n) ? 8'h5A : mem[adr];

    // The clock at which each M1 cycle starts, and which one was an interrupt acknowledge
    int          m1_t [0:4095];
    int          m1_k = 0, ack_k = -1;
    logic        r_m1_n = 1'b1;
    always @(posedge clk) if (ce && !mreq_n && !wr_n) mem[adr] = dat_o;

    z80 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(ce), .i_wait_n(1'b1), .i_int_n(int_n), .i_nmi_n(nmi_n),
        .i_busrq_n(1'b1), .i_dat(dat_i), .o_dat(dat_o), .o_adr(adr), .o_m1_n(m1_n), .o_mreq_n(mreq_n),
        .o_iorq_n(iorq_n), .o_rd_n(rd_n), .o_wr_n(wr_n), .o_rfsh_n(rfsh_n), .o_halt_n(halt_n),
        .o_busak_n(busak_n));

    // Enabled clocks, and the clock at which each new M1 cycle (opcode fetch) starts
    int          ticks = 0;
    logic        p_m1_n = 1'b1;
    int          t_at [0:65535];
    bit          seen [0:65535];
    always @(posedge clk) if (ce && rst_n) begin
        ticks++;
        log_cycles();                                       // after the count, as t_at
        if (!m1_n && p_m1_n && iorq_n && !seen[adr]) begin seen[adr] = 1'b1; t_at[adr] = ticks; end
        p_m1_n = m1_n;
    end

    int fails = 0, cases = 0;

    // Bus-cycle starts. An M1 cycle starts at the clock M1 falls (or its address moves
    // while M1 stays low); a memory or I/O cycle starts the clock before its MREQ or IORQ
    // falls (T1 carries only the address). A refresh is part of the M1 before it.
    int          cs_t [0:4095];
    int          cs_k = 0;
    logic        c_m1_n = 1'b1, c_mreq_n = 1'b1, c_iorq_n = 1'b1;
    logic [15:0] c_m1_adr;
    task automatic log_cycles();
        if (!m1_n && r_m1_n && (m1_k < 4096)) begin m1_t[m1_k] = ticks; m1_k++; end
        if (!m1_n && !iorq_n && (ack_k < 0)) ack_k = m1_k - 1;
        r_m1_n = m1_n;
        if (cs_k < 4096) begin
            if (!m1_n && (c_m1_n || adr != c_m1_adr))                   begin cs_t[cs_k] = ticks; cs_k++; end
            else if (m1_n && rfsh_n && !mreq_n && c_mreq_n)             begin cs_t[cs_k] = ticks - 1; cs_k++; end
            else if (m1_n && !iorq_n && c_iorq_n)                       begin cs_t[cs_k] = ticks - 1; cs_k++; end
        end
        if (!m1_n) c_m1_adr = adr;
        c_m1_n = m1_n; c_mreq_n = mreq_n; c_iorq_n = iorq_n;
    endtask

    // The T-states from each bus cycle start in [t0, t1) to the next (the last to t1), as
    // UM0080 lists machine cycles with an instruction's internal T-states added to the bus
    // cycle before them: "4,3,5,3". "-" when either end was never seen.
    function automatic string spans(input int t0, input int t1);
        string r = "";
        int    prev = -1;
        if (t0 < 0 || t1 < 0) return "-";
        for (int i = 0; i < cs_k; i++)
            if (cs_t[i] >= t0 && cs_t[i] < t1) begin
                if (prev >= 0) r = {r, (r == "") ? "" : ",", $sformatf("%0d", cs_t[i] - prev)};
                prev = cs_t[i];
            end
        if (prev < 0) return "-";
        return {r, (r == "") ? "" : ",", $sformatf("%0d", t1 - prev)};
    endfunction

    // Sum of a span list: the instruction's total
    function automatic int total(input string sp);
        int t = 0, v = 0;
        for (int i = 0; i < sp.len(); i++)
            if (sp[i] == ",") begin t += v; v = 0; end
            else v = v * 10 + (sp[i] - "0");
        return t + v;
    endfunction

    // Refresh address: each refresh drives {I, R} with R as it was before the M1 cycle it
    // follows counted (R counts every M1, prefixes and interrupt acknowledges included, in
    // bits 6:0). m1_seen is that count since reset. inta_iorq counts enabled clocks of an
    // interrupt acknowledge with IORQ low (two: the automatic wait states).
    int  m1_seen = 0, rfsh_bad = 0, rfsh_seen = 0, inta_iorq = 0, rfsh_len = 0, rfsh_short = 0;
    bit  rchk = 1'b1;
    logic p_rfsh_n = 1'b1, q_m1_n = 1'b1;
    logic [15:0] q_m1_adr;
    always @(posedge clk) if (ce && rst_n) begin
        // A new M1 starts when M1 falls, or when its address moves while M1 stays low (a
        // prefix's M1 follows the fetch here without a refresh between)
        if (!m1_n && (q_m1_n || adr != q_m1_adr)) m1_seen++;
        if (!m1_n) q_m1_adr = adr;
        if (!rfsh_n && p_rfsh_n) begin
            rfsh_seen++;
            if (rchk && (adr !== {dut.w_i_q, 1'b0, 7'(m1_seen - 1)})) begin
                if (rfsh_bad < 5)
                    $display("  FAIL refresh address %04h, expected %04h", adr, {dut.w_i_q, 1'b0, 7'(m1_seen - 1)});
                rfsh_bad++;
            end
        end
        if (!m1_n && !iorq_n) inta_iorq++;
        // Every refresh is T3-T4 of its M1: RFSH and MREQ low for two T-states
        if (!rfsh_n) begin
            rfsh_len++;
            if (mreq_n) rfsh_short++;
        end else if (!p_rfsh_n) begin
            if (rfsh_len != 2) begin
                if (rfsh_short < 5) $display("  FAIL refresh at %04h lasted %0d T-states (tick %0d, case %0d)", adr, rfsh_len, ticks, cases);
                rfsh_short++;
            end
            rfsh_len = 0;
        end
        p_rfsh_n = rfsh_n;
        q_m1_n   = m1_n;
    end

    // setup: bytes from 0; instr: bytes at P = setup length; next: address of the next
    // instruction (-1: fall through); exp: T-states (UM0080)
    function automatic int hexbytes(input string h, input int at);        // writes "21 00 80" at `at`
        int n = 0;
        for (int i = 0; i + 1 < h.len(); i += 3) begin
            int b;
            void'($sscanf(h.substr(i, i + 1), "%h", b));
            mem[at + n] = 8'(b);
            n++;
        end
        return n;
    endfunction

    task automatic tcase(input string name, input string setup, input string instr,
                         input int next, input string exp);
        int p, len, n;
        string got;
        for (int a = 0; a < 65536; a++) begin mem[a] = 8'h76; seen[a] = 1'b0; end    // HALT everywhere
        p   = hexbytes(setup, 0);
        len = hexbytes(instr, p);
        n = (next < 0) ? p + len : next;
        rst_n = 1'b0; p_m1_n = 1'b1; m1_seen = 0; p_rfsh_n = 1'b1; q_m1_n = 1'b1; cs_k = 0;
        rchk = (name != "LD R,A");                                 // R is loaded from A there
        repeat (4 * CE_DIV) @(negedge clk);
        rst_n = 1'b1;
        for (int g = 0; g < 400 * CE_DIV && !seen[n]; g++) @(negedge clk);
        cases++;
        got = (seen[p] && seen[n]) ? spans(t_at[p], t_at[n]) : "-";
        check(name, got, exp);
    endtask

    // Total first, then where the bus cycles fall inside the instruction
    task automatic check(input string name, input string got, input string exp);
        if (got == "-" || total(got) != total(exp)) begin
            fails++;
            $display("  FAIL %-22s %0d T-states (%s), expected %0d (%s)", name,
                     (got == "-") ? -1 : total(got), got, total(exp), exp);
        end else if (got != exp) begin
            fails++;
            $display("  FAIL %-22s bus cycles %s, expected %s (%0d T-states)", name, got, exp, total(exp));
        end
    endtask

    // Interrupt response: setup from 0 ends in JP 0100h; a NOP sled runs from 0100h and the
    // interrupt (nmi: NMI, else INT) is raised once 0104h is fetched. Counts from the M1
    // cycle of the last sled address fetched to the M1 cycle at the vector. During the
    // acknowledge the bus reads FFh: RST 38h in IM 0, the vector table at I:FFh in IM 2.
    // IM 0 running a prefixed instruction from the bus: vec is the acknowledge's byte, bytes
    // the rest. Counts from the acknowledge's M1 to the M1 two after it (the prefix's opcode
    // fetch, then the next instruction): the instruction's UM0080 total + 2.
    task automatic im0case(input string name, input string setup, input logic [7:0] vec,
                           input string bytes, input string exp);
        int n;
        string got;
        for (int a = 0; a < 65536; a++) begin mem[a] = 8'h76; seen[a] = 1'b0; end
        void'(hexbytes(setup, 0));
        for (int a = 16'h0100; a < 16'h0140; a++) mem[a] = 8'h00;
        n = (bytes.len() + 1) / 3;
        for (int i = 0; i < n; i++) void'($sscanf(bytes.substr(3 * i, 3 * i + 1), "%h", dev[i]));
        inta_vec = vec; dev_n = n;
        int_n = 1'b1; nmi_n = 1'b1; rchk = 1'b1; m1_k = 0; ack_k = -1;
        rst_n = 1'b0; p_m1_n = 1'b1; m1_seen = 0; p_rfsh_n = 1'b1; q_m1_n = 1'b1; r_m1_n = 1'b1; cs_k = 0;
        repeat (4 * CE_DIV) @(negedge clk);
        rst_n = 1'b1;
        for (int g = 0; g < 400 * CE_DIV && !seen[16'h0104]; g++) @(negedge clk);
        int_n = 1'b0;
        for (int g = 0; g < 400 * CE_DIV && !(ack_k >= 0 && m1_k > ack_k + 2); g++) @(negedge clk);
        int_n = 1'b1;
        cases++;
        got = (ack_k >= 0 && m1_k > ack_k + 2) ? spans(m1_t[ack_k], m1_t[ack_k + 2]) : "-";
        check(name, got, exp);
        if (dev_i != n) begin
            fails++;
            $display("  FAIL %-22s %0d of %0d device bytes read", name, dev_i, n);
        end
        inta_vec = 8'hFF; dev_n = 0;
    endtask

    task automatic icase(input string name, input string setup, input bit nmi,
                         input int vec, input string exp);
        int last;
        string got;
        for (int a = 0; a < 65536; a++) begin mem[a] = 8'h76; seen[a] = 1'b0; end
        void'(hexbytes(setup, 0));
        for (int a = 16'h0100; a < 16'h0140; a++) mem[a] = 8'h00;
        mem[16'h80FF] = 8'h00; mem[16'h8100] = 8'h02;          // IM 2 table entry: 0200h
        int_n = 1'b1; nmi_n = 1'b1; inta_iorq = 0; rchk = 1'b1;
        rst_n = 1'b0; p_m1_n = 1'b1; m1_seen = 0; p_rfsh_n = 1'b1; q_m1_n = 1'b1; cs_k = 0;
        repeat (4 * CE_DIV) @(negedge clk);
        rst_n = 1'b1;
        for (int g = 0; g < 400 * CE_DIV && !seen[16'h0104]; g++) @(negedge clk);
        if (nmi) nmi_n = 1'b0; else int_n = 1'b0;
        for (int g = 0; g < 400 * CE_DIV && !seen[vec]; g++) @(negedge clk);
        int_n = 1'b1; nmi_n = 1'b1;
        last = -1;
        for (int a = 16'h0100; a < 16'h0140; a++) if (seen[a]) last = a;
        cases++;
        got = (last >= 0 && seen[vec]) ? spans(t_at[last], t_at[vec]) : "-";
        check(name, got, exp);
        if (inta_iorq != (nmi ? 0 : 2)) begin
            fails++;
            $display("  FAIL %-22s IORQ low for %0d T-states of the acknowledge, expected %0d",
                     name, inta_iorq, nmi ? 0 : 2);
        end
    endtask

    // Common setups
    localparam string S_HL  = "21 00 80";                       // LD HL,8000h
    localparam string S_SP  = "31 00 F0";                       // LD SP,F000h
    localparam string S_IX  = "DD 21 00 80";                    // LD IX,8000h
    localparam string S_RET = "31 00 F0 21 00 01 E5";           // SP = F000h; PUSH 0100h
    localparam string NONE  = "";
    localparam string IM0   = "31 00 F0 ED 46 FB C3 00 01";     // SP, IM 0, EI, JP 0100h

    initial begin
        $display("z80_tstate_tb: CE_DIV = %0d", CE_DIV);
        // 8-bit loads, ALU, general purpose
        tcase("NOP",            NONE, "00", -1, "4");
        tcase("LD B,C",         NONE, "41", -1, "4");
        tcase("LD A,n",         NONE, "3E 12", -1, "4,3");
        tcase("LD A,(HL)",      S_HL, "7E", -1, "4,3");
        tcase("LD (HL),A",      S_HL, "77", -1, "4,3");
        tcase("LD (HL),n",      S_HL, "36 55", -1, "4,3,3");
        tcase("LD A,(BC)",      NONE, "0A", -1, "4,3");
        tcase("LD (DE),A",      NONE, "12", -1, "4,3");
        tcase("LD A,(nn)",      NONE, "3A 00 80", -1, "4,3,3,3");
        tcase("LD (nn),A",      NONE, "32 00 80", -1, "4,3,3,3");
        tcase("INC A",          NONE, "3C", -1, "4");
        tcase("INC (HL)",       S_HL, "34", -1, "4,4,3");
        tcase("ADD A,B",        NONE, "80", -1, "4");
        tcase("ADD A,n",        NONE, "C6 01", -1, "4,3");
        tcase("ADD A,(HL)",     S_HL, "86", -1, "4,3");
        tcase("CPL",            NONE, "2F", -1, "4");
        tcase("DAA",            NONE, "27", -1, "4");
        tcase("RLCA",           NONE, "07", -1, "4");
        tcase("SCF",            NONE, "37", -1, "4");
        tcase("DI",             NONE, "F3", -1, "4");
        tcase("EX DE,HL",       NONE, "EB", -1, "4");
        tcase("EXX",            NONE, "D9", -1, "4");
        // 16-bit
        tcase("LD BC,nn",       NONE, "01 34 12", -1, "4,3,3");
        tcase("LD HL,(nn)",     NONE, "2A 00 80", -1, "4,3,3,3,3");
        tcase("LD (nn),HL",     NONE, "22 00 80", -1, "4,3,3,3,3");
        tcase("LD SP,HL",       NONE, "F9", -1, "6");
        tcase("INC BC",         NONE, "03", -1, "6");
        tcase("ADD HL,BC",      NONE, "09", -1, "11");
        tcase("PUSH BC",        S_SP, "C5", -1, "5,3,3");
        tcase("POP BC",         S_SP, "C1", -1, "4,3,3");
        tcase("EX (SP),HL",     S_SP, "E3", -1, "4,3,4,3,5");
        // Jumps, calls, returns
        tcase("JP nn",          NONE, "C3 00 01", 16'h0100, "4,3,3");
        tcase("JP (HL)",        "21 00 01", "E9", 16'h0100, "4");
        tcase("JR e",           NONE, "18 02", 4, "4,8");
        tcase("JR NZ taken",    "F6 01", "20 02", 6, "4,8");           // OR 1: Z = 0
        tcase("JR NZ not taken","AF",        "20 02", -1, "4,3");           // XOR A: Z = 1
        tcase("DJNZ taken",     "06 02", "10 02", 6, "5,8");
        tcase("DJNZ not taken", "06 01", "10 02", -1, "5,3");
        tcase("CALL nn",        S_SP, "CD 00 01", 16'h0100, "4,3,4,3,3");
        tcase("CALL NZ taken",  "31 00 F0 F6 01", "C4 00 01", 16'h0100, "4,3,4,3,3");
        tcase("JP NZ taken",    "F6 01", "C2 00 01", 16'h0100, "4,3,3");
        tcase("JP NZ not taken","AF",    "C2 00 01", -1, "4,3,3");
        tcase("CALL NZ not taken", "31 00 F0 AF", "C4 00 01", -1, "4,3,3");
        tcase("RET",            S_RET, "C9", 16'h0100, "4,3,3");
        tcase("RET NZ taken",   "31 00 F0 21 00 01 E5 F6 01", "C0", 16'h0100, "5,3,3");
        tcase("RET NZ not taken", "AF", "C0", -1, "5");
        tcase("RST 38h",        S_SP, "FF", 16'h0038, "5,3,3");
        // I/O
        tcase("OUT (n),A",      NONE, "D3 10", -1, "4,3,4");
        tcase("IN A,(n)",       NONE, "DB 10", -1, "4,3,4");
        // CB
        tcase("RLC B",          NONE, "CB 00", -1, "4,4");
        tcase("BIT 0,B",        NONE, "CB 40", -1, "4,4");
        tcase("RLC (HL)",       S_HL, "CB 06", -1, "4,4,4,3");
        tcase("BIT 0,(HL)",     S_HL, "CB 46", -1, "4,4,4");
        tcase("SET 0,(HL)",     S_HL, "CB C6", -1, "4,4,4,3");
        // ED
        tcase("NEG",            NONE, "ED 44", -1, "4,4");
        tcase("IM 1",           NONE, "ED 56", -1, "4,4");
        tcase("LD I,A",         NONE, "ED 47", -1, "4,5");
        tcase("LD A,I",         NONE, "ED 57", -1, "4,5");
        tcase("IN B,(C)",       NONE, "ED 40", -1, "4,4,4");
        tcase("OUT (C),B",      NONE, "ED 41", -1, "4,4,4");
        tcase("ADC HL,BC",      NONE, "ED 4A", -1, "4,11");
        tcase("SBC HL,BC",      NONE, "ED 42", -1, "4,11");
        tcase("LD BC,(nn)",     NONE, "ED 4B 00 80", -1, "4,4,3,3,3,3");
        tcase("LD (nn),BC",     NONE, "ED 43 00 80", -1, "4,4,3,3,3,3");
        tcase("LDI",            "21 00 80 11 00 90 01 05 00", "ED A0", -1, "4,4,3,5");
        tcase("LDIR BC=2",      "21 00 80 11 00 90 01 02 00", "ED B0", -1, "4,4,3,10,4,4,3,5");
        tcase("CPIR BC=2",      "21 00 80 01 02 00 3E 01", "ED B1", -1, "4,4,13,4,4,8");
        tcase("INI",            "21 00 80 01 10 05", "ED A2", -1, "4,5,4,3");
        tcase("INIR B=2",       "21 00 80 01 10 02", "ED B2", -1, "4,5,4,8,4,5,4,3");
        tcase("OUTI",           "21 00 80 01 10 05", "ED A3", -1, "4,5,3,4");
        tcase("OTDR B=2",       "21 00 80 01 10 02", "ED BB", -1, "4,5,3,9,4,5,3,4");
        tcase("LDDR BC=2",      "21 00 80 11 00 90 01 02 00", "ED B8", -1, "4,4,3,10,4,4,3,5");
        tcase("RETI",           S_RET, "ED 4D", 16'h0100, "4,4,3,3");
        tcase("LD R,A",         NONE, "ED 4F", -1, "4,5");
        tcase("IM 2",           NONE, "ED 5E", -1, "4,4");
        tcase("ED 00 (NOP)",    NONE, "ED 00", -1, "4,4");
        tcase("CPI",            "21 00 80 01 05 00", "ED A1", -1, "4,4,8");
        tcase("RRD",            S_HL, "ED 67", -1, "4,4,7,3");
        tcase("RETN",           S_RET, "ED 45", 16'h0100, "4,4,3,3");
        // DD / FD
        tcase("LD IX,nn",       NONE, "DD 21 00 80", -1, "4,4,3,3");
        tcase("LD A,(IX+d)",    S_IX, "DD 7E 05", -1, "4,4,8,3");
        tcase("LD (IX+d),A",    S_IX, "DD 77 05", -1, "4,4,8,3");
        tcase("LD (IX+d),n",    S_IX, "DD 36 05 12", -1, "4,4,3,5,3");
        tcase("INC (IX+d)",     S_IX, "DD 34 05", -1, "4,4,8,4,3");
        tcase("ADD A,(IX+d)",   S_IX, "DD 86 05", -1, "4,4,8,3");
        tcase("ADD IX,BC",      NONE, "DD 09", -1, "4,11");
        tcase("INC IX",         NONE, "DD 23", -1, "4,6");
        tcase("LD SP,IX",       NONE, "DD F9", -1, "4,6");
        tcase("PUSH IX",        S_SP, "DD E5", -1, "4,5,3,3");
        tcase("POP IX",         S_SP, "DD E1", -1, "4,4,3,3");
        tcase("EX (SP),IX",     S_SP, "DD E3", -1, "4,4,3,4,3,5");
        tcase("JP (IX)",        "DD 21 00 01", "DD E9", 16'h0100, "4,4");
        tcase("RLC (IX+d)",     S_IX, "DD CB 05 06", -1, "4,4,3,5,4,3");
        tcase("BIT 0,(IX+d)",   S_IX, "DD CB 05 46", -1, "4,4,3,5,4");
        tcase("SET 0,(IX+d)",   S_IX, "DD CB 05 C6", -1, "4,4,3,5,4,3");
        tcase("LD IXH,n",       NONE, "DD 26 12", -1, "4,4,3");
        tcase("DD 00 (NOP)",    NONE, "DD 00", -1, "4,4");
        tcase("DD DD LD IX,nn", NONE, "DD DD 21 00 80", -1, "4,4,4,3,3");
        tcase("FD DD LD IX,nn", NONE, "FD DD 21 00 80", -1, "4,4,4,3,3");
        tcase("JR NZ IX pfx",   "F6 01", "DD 20 02", 7, "4,4,8");
        tcase("LD A,(IY+d)",    "FD 21 00 80", "FD 7E 05", -1, "4,4,8,3");

        // Interrupt responses
        icase("NMI",            "31 00 F0 C3 00 01", 1'b1, 16'h0066, "5,3,3");
        icase("INT IM 0 (RST 38h)", "31 00 F0 ED 46 FB C3 00 01", 1'b0, 16'h0038, "7,3,3");
        im0case("IM 0 ED 44 (NEG)",   IM0, 8'hED, "44", "6,4");
        im0case("IM 0 CB 07 (RLC A)", IM0, 8'hCB, "07", "6,4");
        im0case("IM 0 DD 21 LD IX,nn", IM0, 8'hDD, "21 34 12", "6,4,3,3");
        im0case("IM 0 SET 0,(IX+d)",  {"DD 21 00 80 ", IM0}, 8'hDD, "CB 05 C6", "6,4,3,5,4,3");
        im0case("IM 0 ED 4B LD BC,(nn)", IM0, 8'hED, "4B 00 80", "6,4,3,3,3,3");
        icase("INT IM 1",       "31 00 F0 ED 56 FB C3 00 01", 1'b0, 16'h0038, "7,3,3");
        icase("INT IM 2",       "31 00 F0 3E 80 ED 47 ED 5E FB C3 00 01", 1'b0, 16'h0200, "7,3,3,3,3");

        if (rfsh_bad != 0 || rfsh_seen < 100) begin
            fails++;
            $display("  FAIL refresh: %0d of %0d refresh cycles had the wrong address", rfsh_bad, rfsh_seen);
        end
        if (rfsh_short != 0) begin
            fails++;
            $display("  FAIL refresh: %0d refresh cycles were not two T-states with MREQ low", rfsh_short);
        end
        $display("z80_tstate_tb: %0d cases, %0d refresh cycles checked, %0d mismatches", cases, rfsh_seen, fails);
        if (fails == 0) $display("All tests PASSED");
        $finish;
    end
endmodule : z80_tstate_tb

`default_nettype wire
