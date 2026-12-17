//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_coh_tb.sv
//  Module:      mips32_1x4_coh_tb
//  Description:
//      Cache coherency across the four cores of mips32_1x4 with its D-caches on (FEAT-015
//      step 5). One program in ROM (assembled by the bench; the regression host has no
//      MIPS toolchain) shares data through kseg0, which every D-cache and I-cache caches.
//        A. Message passing: cores 1-3 load the data words and the flag (so they are
//           cached), then report ready. Core 0 writes the data, then the flag. Each
//           consumer polls its cached flag, which only a snoop can update, then sums the
//           data: every sum must be 0x11+0x22+0x33+0x44.
//        B. LL/SC: every core adds 1 to one shared counter 16 times with an LL/SC retry
//           loop; the counter must end at 64.
//        C. Code written by another core: core 1 calls a routine in kseg0 (cached in its
//           I-cache), then core 0 rewrites the routine's first instruction; core 1's next
//           call must run the new one. Core 1 runs no SYNCI, so only the I-cache snoop
//           can make this pass (real code still needs SYNCI for its own pipeline).
//      +WAITS=n adds random HREADY stalls on both buses (each cycle ready with
//      probability 1/(n+1)). +LAT=n instead gives every data phase a fixed n wait states
//      (an SDRAM stand-in for the FEAT-015 step 6 measurements); PERF lines report the
//      cache and bus counters of mips32_1x4_perf_probe.svh.
//
//      Mutants (each must FAIL): +MUT_NO_DSNOOP (D-caches ignore snoops: A hangs),
//      +MUT_NO_ISNOOP (I-caches ignore snoops: C runs the old instruction).
//
//      Parameter DCACHE_EN (default 1) is passed to mips32_1x4; `make coh_check` also
//      builds the bench with 0, so LL/SC and the I-cache snoop are checked without
//      D-caches too.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module mips32_1x4_coh_tb #(
    parameter bit DCACHE_EN = 1'b1
);

    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11;
    localparam int S0 = 16, S2 = 18, S3 = 19, S5 = 21, S6 = 22, T9 = 25, RA = 31;

    // Per-core log, uncached (kseg1 0xA000_0400 + core * 0x40)
    localparam int LOG_BASE = 'h400;
    localparam int LOG_READY = 'h00, LOG_SUM = 'h04, LOG_DONE2 = 'h08, LOG_CREADY = 'h0C;
    localparam int LOG_S5A = 'h10, LOG_S5B = 'h14, LOG_FINISH = 'h18, LOG_FLAG2 = 'h1C;
    // Shared data, cached (kseg0 0x8000_0000 + offset)
    localparam int SH_DATA = 'h100, SH_FLAG = 'h140, SH_CNT = 'h180, SH_CODE = 'h800;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int   waits = 0;
    int   lat = 0;
    logic i_dp = 1'b0;
    int   i_left = 0, d_left = 0;
    logic i_ready = 1'b1;
    logic d_ready = 1'b1;

    wire         i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    wire [31:0]  i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    wire [2:0]   i_HSIZE, d_HSIZE;
    wire [1:0]   i_HTRANS, d_HTRANS;
    wire [3:0]   i_HPROT, d_HPROT;

    logic [31:0] rom [0:2047];
    logic [31:0] ram [0:1023];
    logic [31:0] i_dp_adr = '0;
    logic        d_dp = 1'b0;
    logic        d_dp_wr = 1'b0;
    logic [31:0] d_dp_adr = '0;
    logic [2:0]  d_dp_size = 3'b010;

    wire [31:0] i_HRDATA = (i_dp_adr[31:28] == 4'h0) ? ram[i_dp_adr[11:2]] : rom[i_dp_adr[12:2]];
    wire [31:0] d_HRDATA = (d_dp && !d_dp_wr) ? ram[d_dp_adr[11:2]] : 32'hDEAD_BEEF;

    mips32_1x4 #(.DCACHE_ENABLE(DCACHE_EN)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA), .i_HREADY(i_ready),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_ready),
        .hw_irq(6'b0), .nmi('0), .soft_reset('0), .dint('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    generate if (DCACHE_EN) begin : g_dmut
        initial if ($test$plusargs("MUT_NO_DSNOOP")) begin
            force u_dut.CPU_CORES[0].u_dcache.g_cache.snp_c = 1'b0;
            force u_dut.CPU_CORES[1].u_dcache.g_cache.snp_c = 1'b0;
            force u_dut.CPU_CORES[2].u_dcache.g_cache.snp_c = 1'b0;
            force u_dut.CPU_CORES[3].u_dcache.g_cache.snp_c = 1'b0;
        end
    end endgenerate

    initial begin
        if ($test$plusargs("MUT_NO_ISNOOP")) begin
            force u_dut.CPU_CORES[0].u_icache.snp_c = 1'b0;
            force u_dut.CPU_CORES[1].u_icache.snp_c = 1'b0;
            force u_dut.CPU_CORES[2].u_icache.snp_c = 1'b0;
            force u_dut.CPU_CORES[3].u_icache.snp_c = 1'b0;
        end
    end

    //-----------------------------------------------------------------------------------
    // Bus models
    //-----------------------------------------------------------------------------------
    int pass_cnt = 0, fail_cnt = 0;
    task automatic check(input bit ok, input string name);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s (t=%0t)", name, $time);
        end
    endtask

    function automatic logic [31:0] log_word(input int core, input int off);
        log_word = ram[(LOG_BASE + core * 'h40 + off) >> 2];
    endfunction

    always @(negedge clk) begin
        if (lat > 0) begin
            i_ready = !(i_dp && i_left != 0);
            d_ready = !(d_dp && d_left != 0);
        end else begin
            i_ready = (waits == 0) || ($urandom_range(waits) == 0);
            d_ready = (waits == 0) || ($urandom_range(waits) == 0);
        end
    end

    always_ff @(posedge clk) begin
        if (i_ready && i_HSEL && i_HTRANS[1]) i_dp_adr <= i_HADDR;
        if (i_ready) i_dp <= i_HSEL && i_HTRANS[1];
        if (i_dp && i_left != 0) i_left <= i_left - 1;
        if (i_ready && i_HSEL && i_HTRANS[1]) i_left <= lat;
        if (d_dp && d_left != 0) d_left <= d_left - 1;
        if (d_ready && d_HSEL && d_HTRANS[1]) d_left <= lat;
    end

`include "mips32_1x4_perf_probe.svh"

    // HSIZE-aware writes, as the board's SDRAM path does (word writes aligned down)
    always @(posedge clk) begin
        if (rst_n && d_ready) begin
            if (d_dp && d_dp_wr) begin
                case (d_dp_size)
                    3'b000:  ram[d_dp_adr[11:2]][8*d_dp_adr[1:0] +: 8] = d_HWDATA[8*d_dp_adr[1:0] +: 8];
                    3'b001:  ram[d_dp_adr[11:2]][16*d_dp_adr[1] +: 16] = d_HWDATA[16*d_dp_adr[1] +: 16];
                    default: ram[d_dp_adr[11:2]]                       = d_HWDATA;
                endcase
            end
            d_dp      <= d_HSEL && d_HTRANS[1];
            d_dp_wr   <= d_HWRITE;
            d_dp_adr  <= d_HADDR;
            d_dp_size <= d_HSIZE;
            if (d_HSEL && d_HTRANS[1] && d_HADDR[31:12] != 20'h0) begin
                fail_cnt++;
                $display("FAIL: access to %h reached the external port (t=%0t)", d_HADDR, $time);
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Assembler
    //-----------------------------------------------------------------------------------
    localparam int L_CONS = 0, L_P_WAIT = 1, L_C_POLL = 2, L_PHASE2 = 3, L_INC = 4, L_NOT1 = 5;
    localparam int L_1_POLL = 6, L_0_POLL = 7, L_FIN = 8, L_SPIN = 9, NUM_LABELS = 10;

    int pc = 0;
    int label_at [NUM_LABELS];
    int fix_at [$];
    int fix_label [$];
    bit fix_is_jump [$];

    task automatic emit(input logic [31:0] w);
        rom[pc] = w;
        pc++;
    endtask
    task automatic label(input int l);
        label_at[l] = pc;
    endtask
    task automatic i_type(input int op, input int rs, input int rt, input int imm);
        emit({6'(op), 5'(rs), 5'(rt), 16'(imm)});
    endtask
    task automatic r_type(input int rs, input int rt, input int rd, input int sa, input int fn);
        emit({6'd0, 5'(rs), 5'(rt), 5'(rd), 5'(sa), 6'(fn)});
    endtask

    task automatic nop();                                        emit(32'h0); endtask
    task automatic lui(input int t, input int i);                i_type('h0F, 0, t, i); endtask
    task automatic ori(input int t, input int s, input int i);   i_type('h0D, s, t, i); endtask
    task automatic andi(input int t, input int s, input int i);  i_type('h0C, s, t, i); endtask
    task automatic addiu(input int t, input int s, input int i); i_type('h09, s, t, i); endtask
    task automatic lw(input int t, input int off, input int b);  i_type('h23, b, t, off); endtask
    task automatic sw(input int t, input int off, input int b);  i_type('h2B, b, t, off); endtask
    task automatic ll(input int t, input int off, input int b);  i_type('h30, b, t, off); endtask
    task automatic sc(input int t, input int off, input int b);  i_type('h38, b, t, off); endtask
    task automatic addu(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h21); endtask
    task automatic and_(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h24); endtask
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic jalr(input int s);                            r_type(s, 0, RA, 0, 'h09); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask

    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        fix_is_jump.push_back(1'b0);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask
    task automatic j(input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        fix_is_jump.push_back(1'b1);
        emit({6'h02, 26'h0});
    endtask

    task automatic resolve();
        foreach (fix_at[i]) begin
            automatic int t = label_at[fix_label[i]];
            if (fix_is_jump[i])
                rom[fix_at[i]][25:0] = 26'((32'hBFC0_0000 >> 2) + t);
            else
                rom[fix_at[i]][15:0] = 16'(t - (fix_at[i] + 1));
        end
    endtask

    task automatic assemble();
        // Boot: s0 = core number, s2 = own log (kseg1), s6 = shared data base (kseg0)
        mfc0(S0, 15, 1);
        andi(S0, S0, 'h3FF);
        lui(S2, 'hA000);
        ori(S2, S2, LOG_BASE);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        lui(S6, 'h8000);
        bne(S0, ZERO, L_CONS);
        nop();

        // A, core 0: wait for the consumers, then write the data and the flag
        lui(T1, 'hA000);
        label(L_P_WAIT);
        lw(T2, LOG_BASE + 'h40 + LOG_READY, T1);
        lw(T3, LOG_BASE + 'h80 + LOG_READY, T1);
        lw(T0, LOG_BASE + 'hC0 + LOG_READY, T1);
        and_(T2, T2, T3);
        and_(T2, T2, T0);
        beq(T2, ZERO, L_P_WAIT);
        nop();
        for (int w = 0; w < 4; w++) begin
            ori(T0, ZERO, 'h11 * (w + 1));
            sw(T0, SH_DATA + 4 * w, S6);
        end
        ori(T0, ZERO, 1);
        sw(T0, SH_FLAG, S6);
        j(L_PHASE2);
        nop();

        // A, cores 1-3: cache the data and the flag, report ready, poll the cached flag
        label(L_CONS);
        for (int w = 0; w < 4; w++) lw(T0, SH_DATA + 4 * w, S6);
        lw(T0, SH_FLAG, S6);
        ori(T0, ZERO, 1);
        sw(T0, LOG_READY, S2);
        label(L_C_POLL);
        lw(T1, SH_FLAG, S6);
        beq(T1, ZERO, L_C_POLL);
        nop();
        lw(T2, SH_DATA, S6);
        for (int w = 1; w < 4; w++) begin
            lw(T3, SH_DATA + 4 * w, S6);
            addu(T2, T2, T3);
        end
        sw(T2, LOG_SUM, S2);

        // B, every core: 16 LL/SC increments of the shared counter
        label(L_PHASE2);
        ori(S3, ZERO, 16);
        label(L_INC);
        ll(T0, SH_CNT, S6);
        addiu(T0, T0, 1);
        sc(T0, SH_CNT, S6);
        beq(T0, ZERO, L_INC);
        nop();
        addiu(S3, S3, -1);
        bne(S3, ZERO, L_INC);
        nop();
        ori(T0, ZERO, 1);
        sw(T0, LOG_DONE2, S2);

        // C, core 1: call the routine, report, wait for core 0's rewrite, call it again
        ori(T0, ZERO, 1);
        bne(S0, T0, L_NOT1);
        nop();
        lui(T9, 'h8000);
        ori(T9, T9, SH_CODE);
        jalr(T9);
        nop();
        sw(S5, LOG_S5A, S2);
        ori(T0, ZERO, 1);
        sw(T0, LOG_CREADY, S2);
        lui(T1, 'hA000);
        label(L_1_POLL);
        lw(T2, LOG_BASE + LOG_FLAG2, T1);
        beq(T2, ZERO, L_1_POLL);
        nop();
        jalr(T9);
        nop();
        sw(S5, LOG_S5B, S2);
        j(L_FIN);
        nop();

        // C, core 0: wait for core 1, rewrite the routine's first instruction, signal
        label(L_NOT1);
        bne(S0, ZERO, L_FIN);
        nop();
        lui(T1, 'hA000);
        label(L_0_POLL);
        lw(T2, LOG_BASE + 'h40 + LOG_CREADY, T1);
        beq(T2, ZERO, L_0_POLL);
        nop();
        lui(T3, 'h3415);                // ori s5, zero, 0x77
        ori(T3, T3, 'h0077);
        sw(T3, SH_CODE, S6);
        ori(T0, ZERO, 1);
        sw(T0, LOG_FLAG2, S2);

        label(L_FIN);
        ori(T0, ZERO, 1);
        sw(T0, LOG_FINISH, S2);
        label(L_SPIN);
        j(L_SPIN);
        nop();

        resolve();

        // The routine, in kseg0 RAM: s5 = 0x11; return
        ram[SH_CODE >> 2]       = 32'h3415_0011;    // ori s5, zero, 0x11
        ram[(SH_CODE >> 2) + 1] = 32'h03E0_0008;    // jr  ra
        ram[(SH_CODE >> 2) + 2] = 32'h0000_0000;    //  nop
    endtask

    //-----------------------------------------------------------------------------------
    // Run and check
    //-----------------------------------------------------------------------------------
    function automatic bit all_finished();
        all_finished = 1'b1;
        for (int c = 0; c < 4; c++) if (log_word(c, LOG_FINISH) != 32'd1) all_finished = 1'b0;
    endfunction

    initial begin
        int cycles;
        if (!$value$plusargs("WAITS=%d", waits)) waits = 0;
        if (!$value$plusargs("LAT=%d", lat)) lat = 0;
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        assemble();

        repeat (8) @(posedge clk);
        rst_n = 1'b1;

        cycles = 0;
        while (!all_finished() && cycles < 200000) begin
            @(posedge clk);
            cycles++;
        end
        check(all_finished(), "every core finished (A's consumers saw the flag)");

        for (int c = 1; c < 4; c++)
            check(log_word(c, LOG_SUM) == 32'hAA,
                  $sformatf("A: core %0d sum %08h, expected 000000AA", c, log_word(c, LOG_SUM)));
        check(ram[SH_CNT >> 2] == 32'd64,
              $sformatf("B: LL/SC counter %0d, expected 64", ram[SH_CNT >> 2]));
        for (int c = 0; c < 4; c++)
            check(log_word(c, LOG_DONE2) == 32'd1, $sformatf("B: core %0d finished its increments", c));
        check(log_word(1, LOG_S5A) == 32'h11, $sformatf("C: first call s5 %08h, expected 11", log_word(1, LOG_S5A)));
        check(log_word(1, LOG_S5B) == 32'h77, $sformatf("C: call after the rewrite s5 %08h, expected 77", log_word(1, LOG_S5B)));

        $display("INFO: DCACHE_EN=%0d WAITS=%0d LAT=%0d, finished after %0d cycles", DCACHE_EN, waits, lat, cycles);
        perf_report($sformatf("W2 D%0d L%0d", DCACHE_EN, lat), cycles);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_coh_tb");
        else               $display("FAIL: mips32_1x4_coh_tb");
        $finish;
    end
endmodule

`default_nettype wire
