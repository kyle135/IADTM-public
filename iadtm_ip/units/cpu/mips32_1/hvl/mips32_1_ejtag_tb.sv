// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// mips32_1_ejtag_tb: directed checks of the EJTAG probe side (FEAT-086 step 11c)
//
// The bench is the probe. It drives EJ_TCK/TMS/TDI/TRST_N bit by bit at a TCK period of
// 30 ns, unrelated to the 10 ns core clock, and serves processor accesses (PrAcc) to
// dmseg through the ADDRESS, DATA, CONTROL and FASTDATA registers, as a debugger would.
//
//   1. TAP: Capture-IR reads 00001; IDCODE (bit 0 forced to 1); IMPCODE; BYPASS
//   2. ECR after reset: Rocc = 1, and a write that leaves Rocc set is ignored; the
//      write of Rocc = 0 sets ProbEn and ProbTrap
//   3. EjtagBrk: the core enters debug mode with its first fetch from the probe at
//      0xFF20_0200 (ProbTrap); ECR.DM reads 1 and EjtagBrk clears
//   4. The debug program, fetched from the probe word by word, makes dmseg accesses:
//      word, byte and halfword with the address, Psz and data lanes the probe sees,
//      a FASTDATA write and read, DEPC, and DCR.PE from drseg; DERET resumes the loop
//   5. No access to dmseg reaches either external bus
//   6. EJTAGBOOT: through a reset the core takes the debug interrupt at the reset
//      vector before its first external fetch (DEPC = 0xBFC0_0000); after DERET it
//      runs from the ROM
//
// The env runs little-endian and big-endian, side by side.
// ═══════════════════════════════════════════════════════════════════════════════════════
`timescale 1ns/1ps
module mips32_1_ejtag_env #(parameter bit BE = 1'b0, parameter bit ADDRESS_PIPE = 1'b0) (
    output logic done,
    output int   pass_count,
    output int   fail_count
);
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam logic [31:0] IDCODE    = 32'h1234_5678;   // bit 0 reads 1
    localparam logic [31:0] KEEP      = 32'h0004_C000;   // PrAcc (no completion), ProbEn, ProbTrap
    localparam logic [31:0] DONE_PA   = 32'h0000_C000;   // ...with PrAcc = 0: the access completes

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // ── Instruction ROM at 0x1FC0_0000, data words at 0x100 ──────────────────────────
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT, d_HWSTRB;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic [31:0] rom [0:15];
    logic [31:0] dmem [0:15];
    logic        dph = 1'b0, ddph = 1'b0, ddwr = 1'b0;
    logic [31:0] dph_addr = '0, ddadr = '0;
    wire  [31:0] i_HRDATA = dph ? rom[dph_addr[5:2]] : 32'h0;
    wire  [31:0] d_HRDATA = ddph ? dmem[ddadr[5:2]] : 32'h0;
    always @(posedge clk) begin
        dph <= i_HSEL && i_HTRANS[1];  dph_addr <= i_HADDR;
        ddph <= d_HSEL && d_HTRANS[1]; ddwr <= d_HWRITE; ddadr <= d_HADDR;
        if (ddph && ddwr) dmem[ddadr[5:2]] <= d_HWDATA;   // the loop stores words only
    end

    // External bus checks
    int ext_fetch = 0, ext_dseg = 0;
    always @(posedge clk) if (rst_n) begin
        if (i_HSEL && i_HTRANS[1]) ext_fetch <= ext_fetch + 1;
        // HTRANS alone counts: a slave may decode its own select from HADDR
        if ((i_HTRANS[1] && (i_HADDR[31:21] == 11'h7F9))
            || (d_HTRANS[1] && (d_HADDR[31:21] == 11'h7F9)))
            ext_dseg <= ext_dseg + 1;
    end

    // ── The core ──────────────────────────────────────────────────────────────────────
    logic tck = 1'b0, tms = 1'b1, tdi = 1'b0, trst_n = 1'b0;
    wire  tdo, tdo_oe, prrst, perrst;
    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE), .BIG_ENDIAN(BE), .EJTAG(1'b1), .EJTAG_IDCODE(IDCODE)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(d_HWSTRB),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0),
        .eic_ss(4'h0), .eic_local(), .eic_ack(),
        .perf_ext(4'h0), .hw_irq(6'h0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(), .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(),
        .i_cop2_rdat(32'h0), .o_cop2_cmd(), .o_cop2_cmd_valid(), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(tck), .ej_tms(tms), .ej_tdi(tdi), .ej_trst_n(trst_n),
        .ej_tdo(tdo), .ej_tdo_oe(tdo_oe), .ej_prrst(prrst), .ej_perrst(perrst));

    task automatic check(input bit cond, input string name);
        if (cond) begin pass_count++; $display("[PASS] %s %s", BE ? "BE" : "LE", name); end
        else      begin fail_count++; $display("[FAIL] %s %s", BE ? "BE" : "LE", name); end
    endtask

    // ── Encodings ─────────────────────────────────────────────────────────────────────
    function automatic logic [31:0] it(input int op, input int rs, input int rt, input int imm);
        return {6'(op), 5'(rs), 5'(rt), 16'(imm)};
    endfunction
    localparam int LUI = 'h0F, ORI = 'h0D, LW = 'h23, SW = 'h2B, LB = 'h20, SH = 'h29,
                   LHU = 'h25, ADDIU = 'h09, BEQ = 'h04;
    localparam logic [31:0] DERET = 32'h4200_001F;

    // The debug program at 0xFF20_0200 ($20 = dmseg, $21 = drseg; the loop's $1-$3
    // are left alone)
    logic [31:0] dprog [0:31];
    initial begin
        dprog[0]  = it(LUI, 0, 20, 'hFF20);
        dprog[1]  = it(SW, 20, 2, 'h100);      // word store
        dprog[2]  = it(LB, 20, 4, 'h101);      // byte load: the probe gives 0xAB
        dprog[3]  = it(SH, 20, 4, 'h106);      // halfword store of 0xFFAB
        dprog[4]  = it(LHU, 20, 5, 'h102);     // halfword load: the probe gives 0xBEEF
        dprog[5]  = it(SW, 20, 5, 'h108);
        dprog[6]  = it(SW, 20, 2, 'h000);      // FASTDATA write
        dprog[7]  = it(LW, 20, 6, 'h004);      // FASTDATA read: 0xCAFE_F00D
        dprog[8]  = it(SW, 20, 6, 'h10C);
        dprog[9]  = 32'h4007_C000;             // mfc0 $7, DEPC
        dprog[10] = it(SW, 20, 7, 'h110);
        dprog[11] = it(LUI, 0, 21, 'hFF30);
        dprog[12] = it(LW, 21, 8, 'h000);      // DCR
        dprog[13] = it(SW, 20, 8, 'h114);
        // 0x238-0x244 run twice: a fetch from dmseg is used once, so the second pass
        // asks the probe again, which answers 0x238 and 0x240 differently
        dprog[14] = it(ADDIU, 0, 9, 'h11);     // second visit: 0x22
        dprog[15] = it(SW, 20, 9, 'h118);
        dprog[16] = it(BEQ, 0, 0, 'hFFFD);     // back to 0x238; second visit: beq to its own slot
        // 0x244 is the delay slot and then the target, fetched twice in a row: the second
        // fetch must reach the probe too. It runs three times in all (it is also the first
        // beq's slot): $10 = 0x33, then + 0x11 twice
        dprog[17] = it(ADDIU, 0, 10, 'h33);
        dprog[18] = it(SW, 20, 10, 'h11C);
        dprog[19] = DERET;
        for (int i = 20; i < 32; i++) dprog[i] = 32'h0;
    end
    int visits [0:31];
    function automatic logic [31:0] fetch_word(input logic [31:0] a);
        int i = int'(a[6:2]);
        if (a[11:0] - 12'h200 >= 12'h080) return 32'h0;
        visits[i]++;
        if (visits[i] >= 2 && i == 14) return it(ADDIU, 0, 9, 'h22);
        if (visits[i] >= 2 && i == 16) return it(BEQ, 0, 0, 'h0000);
        if (visits[i] >= 2 && i == 17) return it(ADDIU, 10, 10, 'h11);
        return dprog[i];
    endfunction

    // ── JTAG ──────────────────────────────────────────────────────────────────────────
    task automatic tclk(input bit ms, input bit di, output bit dout);
        tms = ms; tdi = di;
        #14; dout = tdo;
        tck = 1'b1; #15; tck = 1'b0; #1;
    endtask
    task automatic tclk0(input bit ms);
        bit d; tclk(ms, 1'b0, d);
    endtask
    // From Run-Test/Idle, back to Run-Test/Idle
    task automatic scan_ir(input logic [4:0] v, output logic [4:0] cap);
        bit d;
        tclk0(1); tclk0(1); tclk0(0); tclk0(0);
        for (int i = 0; i < 5; i++) begin tclk(i == 4, v[i], d); cap[i] = d; end
        tclk0(1); tclk0(0);
    endtask
    task automatic scan_dr(input int n, input logic [95:0] v, output logic [95:0] q);
        bit d;
        q = '0;
        tclk0(1); tclk0(0); tclk0(0);
        for (int i = 0; i < n; i++) begin tclk(i == n - 1, v[i], d); q[i] = d; end
        tclk0(1); tclk0(0);
    endtask
    task automatic ir(input logic [4:0] v);
        logic [4:0] c; scan_ir(v, c);
    endtask
    task automatic dr32(input logic [4:0] r, input logic [31:0] v, output logic [31:0] q);
        logic [95:0] w; ir(r); scan_dr(32, {64'd0, v}, w); q = w[31:0];
    endtask

    // ── The probe: serves PrAcc until none comes for `idle` polls ─────────────────────
    typedef struct { logic [31:0] addr; logic [1:0] psz; bit wr; logic [31:0] data; bit fast; } pa_t;
    pa_t log_q[$];
    int  fetches, dm_seen;
    logic [31:0] first_fetch;
    function automatic logic [31:0] lanes(input logic [31:0] addr, input logic [31:0] v, input int sz);
        int l = BE ? (4 - sz - int'(addr[1:0])) : int'(addr[1:0]);
        return v << (8 * l);
    endfunction
    task automatic serve(input int idle);
        logic [31:0] ecr, a, d, q;
        logic [95:0] w;
        int n = 0;
        while (n < idle) begin
            dr32(5'h0A, KEEP, ecr);
            if (ecr[3]) dm_seen++;
            if (!ecr[18]) begin n++; continue; end
            n = 0;
            dr32(5'h08, 32'd0, a);
            if (!ecr[19] && (a[11:0] >= 12'h200)) begin          // a fetch
                if (fetches == 0) first_fetch = a;
                fetches++;
                dr32(5'h09, fetch_word(a), q);
                dr32(5'h0A, DONE_PA, q);
            end else if (a[31:4] == 28'hFF2_0000) begin           // FASTDATA
                ir(5'h0E);
                scan_dr(33, {63'd0, 32'hCAFE_F00D, 1'b0}, w);
                log_q.push_back('{a, ecr[30:29], ecr[19], ecr[19] ? w[32:1] : 32'hCAFE_F00D, w[0]});
            end else if (ecr[19]) begin                            // a store
                dr32(5'h09, 32'd0, d);
                log_q.push_back('{a, ecr[30:29], 1'b1, d, 1'b0});
                dr32(5'h0A, DONE_PA, q);
            end else begin                                         // a load
                d = (a[11:0] == 12'h101) ? lanes(a, 32'hAB, 1) :
                    (a[11:0] == 12'h102) ? lanes(a, 32'hBEEF, 2) : 32'h0;
                dr32(5'h09, d, q);
                log_q.push_back('{a, ecr[30:29], 1'b0, d, 1'b0});
                dr32(5'h0A, DONE_PA, q);
            end
        end
    endtask

    function automatic logic [31:0] store_at(input logic [11:0] off);
        foreach (log_q[i]) if (log_q[i].wr && (log_q[i].addr[11:0] == off)) return log_q[i].data;
        return 32'hDEAD_DEAD;
    endfunction
    function automatic int find(input logic [11:0] off);
        foreach (log_q[i]) if (log_q[i].addr[11:0] == off) return i;
        return -1;
    endfunction

    // ── The test ──────────────────────────────────────────────────────────────────────
    initial begin
        logic [4:0]  c;
        logic [31:0] q, ecr;
        logic [95:0] w;
        int          k, f0;
        done = 1'b0; pass_count = 0; fail_count = 0;
        fetches = 0; dm_seen = 0; first_fetch = '0;
        foreach (visits[i]) visits[i] = 0;
        // ROM: $1 = 0xA000_0000, $2 = 0x1234_5678, then count dmem[0] up forever
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (dmem[i]) dmem[i] = 32'h0;
        rom[0] = it(LUI, 0, 1, 'hA000);
        rom[1] = it(LUI, 0, 2, 'h1234);
        rom[2] = it(ORI, 2, 2, 'h5678);
        rom[3] = it(LW, 1, 3, 'h100);
        rom[4] = it(ADDIU, 3, 3, 1);
        rom[5] = it(SW, 1, 3, 'h100);
        rom[6] = it(BEQ, 0, 0, 'hFFFC);
        rom[7] = 32'h0;

        #20 trst_n = 1'b1;
        #100 rst_n = 1'b1;
        tclk0(0);                                      // Test-Logic-Reset → Run-Test/Idle

        // 1. TAP
        scan_ir(5'h01, c);
        check(c == 5'b00001, $sformatf("Capture-IR shifts out 00001 (%05b)", c));
        ir(5'h01); scan_dr(32, 96'd0, w);
        check(w[31:0] == (IDCODE | 1), $sformatf("IDCODE %08h", w[31:0]));
        ir(5'h03); scan_dr(32, 96'd0, w);
        check(w[31:0] == 32'h4140_4000, $sformatf("IMPCODE %08h", w[31:0]));
        ir(5'h1F); scan_dr(9, {87'd0, 9'h1A5}, w);
        check(w[8:0] == 9'h14A, $sformatf("BYPASS delays TDI by one TCK (%03h)", w[8:0]));
        ir(5'h07); scan_dr(4, {92'd0, 4'hB}, w);
        check(w[3:0] == 4'h6, $sformatf("an unused instruction selects BYPASS (%h)", w[3:0]));

        // 2. ECR after reset; Rocc
        dr32(5'h0A, 32'h8000_C000, ecr);                // Rocc written 1: ignored
        check(ecr[31] && !ecr[15] && !ecr[14] && !ecr[3], $sformatf("ECR after reset: Rocc, no ProbEn (%08h)", ecr));
        dr32(5'h0A, KEEP, ecr);
        check(ecr[31] && !ecr[15], $sformatf("a write with Rocc = 1 is ignored (%08h)", ecr));
        dr32(5'h0A, KEEP, ecr);
        check(!ecr[31] && ecr[15] && ecr[14] && !ecr[18], $sformatf("Rocc = 0 written: ProbEn, ProbTrap (%08h)", ecr));
        dr32(5'h0A, KEEP | 32'h0011_0000, ecr);         // PrRst, PerRst
        #100;
        check(prrst && perrst, "PrRst and PerRst reach the pins");
        dr32(5'h0A, KEEP, ecr);
        #100;
        check(!prrst && !perrst, "...and clear");

        // The loop runs from the ROM
        wait (dmem[0] >= 3);
        check(1'b1, $sformatf("the loop runs (%0d)", dmem[0]));

        // 3/4. EjtagBrk and the debug program
        dr32(5'h0A, KEEP | 32'h0000_1000, ecr);
        serve(20);
        k = 0;
        foreach (log_q[i]) if (log_q[i].wr && log_q[i].addr[11:0] == 12'h118)
            k = (k << 8) | int'(log_q[i].data[7:0]);
        check(k == 'h1122, $sformatf("a dmseg fetch is used once: the loop's second pass fetched again (%0h)", k));
        check(store_at(12'h11C) == 32'h55, $sformatf("...also fetched twice in a row (a branch to its own delay slot: %08h)", store_at(12'h11C)));
        check(visits[14] == 2 && visits[16] == 2 && visits[17] == 3, $sformatf("...once per pass (%0d, %0d, %0d)", visits[14], visits[16], visits[17]));
        check(fetches >= 15 && (first_fetch == 32'hFF20_0200),
              $sformatf("EjtagBrk: debug mode fetched from the probe from 0xFF20_0200 (%0d fetches, first %08h)", fetches, first_fetch));
        check(dm_seen > 0, $sformatf("ECR.DM read 1 in debug mode (%0d)", dm_seen));
        k = find(12'h100);
        check(k >= 0 && log_q[k].wr && log_q[k].psz == 2'b10 && log_q[k].addr == 32'hFF20_0100
              && log_q[k].data == 32'h1234_5678, "sw: address, Psz word, data");
        k = find(12'h101);
        check(k >= 0 && !log_q[k].wr && log_q[k].psz == 2'b00, "lb: a read of one byte at 0xFF20_0101");
        k = find(12'h106);
        check(k >= 0 && log_q[k].wr && log_q[k].psz == 2'b01
              && ((log_q[k].data >> (BE ? 0 : 16)) & 32'hFFFF) == 32'hFFAB,
              $sformatf("sh: Psz half, 0xFFAB on the lanes of address 6 (%08h)", (k >= 0) ? log_q[k].data : 0));
        k = find(12'h102);
        check(k >= 0 && !log_q[k].wr && log_q[k].psz == 2'b01, "lhu: a read of a halfword at 0xFF20_0102");
        check(store_at(12'h108) == 32'h0000_BEEF, $sformatf("lhu took 0xBEEF from its lanes (%08h)", store_at(12'h108)));
        k = find(12'h000);
        check(k >= 0 && log_q[k].fast && log_q[k].wr && log_q[k].data == 32'h1234_5678,
              "FASTDATA write: SPrAcc 1, the data shifted out");
        k = find(12'h004);
        check(k >= 0 && log_q[k].fast && !log_q[k].wr, "FASTDATA read: SPrAcc 1");
        check(store_at(12'h10C) == 32'hCAFE_F00D, $sformatf("...the load took the data shifted in (%08h)", store_at(12'h10C)));
        q = store_at(12'h110);
        check(q >= 32'hBFC0_000C && q <= 32'hBFC0_0018, $sformatf("DEPC is in the loop (%08h)", q));
        q = store_at(12'h114);
        check(q[0] && q[29] == BE, $sformatf("DCR: PE = 1 (ProbEn), ENM (%08h)", q));
        dr32(5'h0A, KEEP, ecr);
        check(!ecr[12] && !ecr[3], $sformatf("after DERET: EjtagBrk clear, DM 0 (%08h)", ecr));
        k = dmem[0];
        #2000;
        check(dmem[0] > k, $sformatf("DERET: the loop runs again (%0d → %0d)", k, dmem[0]));
        check(ext_dseg == 0, $sformatf("no dmseg access reached an external bus (%0d)", ext_dseg));

        // 6. EJTAGBOOT
        ir(5'h0C);
        log_q.delete(); fetches = 0; first_fetch = '0;
        foreach (visits[i]) visits[i] = 0;
        boot_arm = 1'b1;
        @(negedge clk) rst_n = 1'b0;
        repeat (4) @(negedge clk);
        f0 = ext_fetch;
        rst_n = 1'b1;
        #300;
        dr32(5'h0A, 32'h8000_0000, ecr);                // Rocc written 1: ignored
        check(ecr[31] && ecr[15] && ecr[14], $sformatf("EJTAGBOOT: the reset set Rocc, ProbEn and ProbTrap (%08h)", ecr));
        serve(20);
        check(pre_dm == 0, $sformatf("EJTAGBOOT: no external fetch between the reset and debug mode (%0d)", pre_dm));
        check(first_fetch == 32'hFF20_0200, $sformatf("EJTAGBOOT: the debug handler from the probe (%08h)", first_fetch));
        q = store_at(12'h110);
        check(q == 32'hBFC0_0000, $sformatf("...entered at the reset vector (DEPC %08h)", q));
        check(find(12'h100) >= 0, "...and ran");
        k = dmem[0];
        ir(5'h0D);                                      // NORMALBOOT
        #2000;
        check(ext_fetch > f0, "after DERET the core fetches from the ROM");
        check(dmem[0] != k, $sformatf("...and runs the loop (%0d → %0d)", k, dmem[0]));
        check(ext_dseg == 0, $sformatf("no dmseg access reached an external bus (%0d)", ext_dseg));
        done = 1'b1;
    end

    // EJTAGBOOT: external fetches from the reset until debug mode (armed by the test)
    int   pre_dm = 0;
    logic boot_arm = 1'b0, in_boot = 1'b0;
    always @(posedge clk) begin
        if (!rst_n) begin in_boot <= boot_arm; pre_dm <= 0; end
        else if (u_dut.cp0_debug_dm) in_boot <= 1'b0;
        else if (in_boot && i_HSEL && i_HTRANS[1]) pre_dm <= pre_dm + 1;
    end
endmodule

module mips32_1_ejtag_tb #(parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    logic [1:0] done;
    int pass [2], fail [2];
    mips32_1_ejtag_env #(.ADDRESS_PIPE(ADDRESS_PIPE), .BE(1'b0)) u_le (done[0], pass[0], fail[0]);
    mips32_1_ejtag_env #(.ADDRESS_PIPE(ADDRESS_PIPE), .BE(1'b1)) u_be (done[1], pass[1], fail[1]);
    initial begin
        fork
            wait (&done);
            #5ms;
        join_any
        if (!(&done)) $display("[FAIL] timeout (done %b)", done);
        $display("[mips32_1_ejtag_tb] %0d passed, %0d failed", pass[0] + pass[1],
                 fail[0] + fail[1] + (!(&done)));
        $finish;
    end
endmodule
