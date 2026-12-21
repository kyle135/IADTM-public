//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        fetch_cpi_tb.sv
//  Module:      fetch_cpi_tb
//  Description:
//      FEAT-039 step 1 baseline: one mips32_1 core fetching through icache_4kb runs four
//      kernels from kseg0 and the bench reports cycles per instruction (CPI) and I-cache
//      hits and misses for each:
//        K1 straight line: 128 addiu per pass, 8 passes
//        K2 tight loop inside one line: addiu, addiu, bne, nop (1000 iterations)
//        K3 loop across two lines: six instructions from word 2 of a line (1000)
//        K4 branch chain: 16 lines, each taken branch to the next, 64 rounds
//        K5 uncached straight line: 256 addiu run once through kseg1, so every line is
//           an AHB refill (the miss path, FEAT-039 step 4)
//        K6 uncached loop across two lines: K3's loop through kseg1 (100 iterations), so
//           every pass refills both lines
//      The program writes a marker word to kseg1 between kernels; the bench times the
//      markers and counts instructions leaving EX. +LAT=n gives every data phase on both
//      ports n wait states. The final register values are checked, so a fetch change
//      that runs the wrong instructions fails here too, and K2 must make no I-cache line
//      fetch once its line is buffered (FEAT-039 step 2).
//
//      +MUT_NO_DEFER (mutant, must FAIL): the fetch unit refills while ID's branch resolves.
//      +MUT_NO_EARLY (mutant, must FAIL): no early restart; K5 at latency 0 must stay under
//      2.9 CPI (FEAT-039 step 4).
//      +MUT_NO_NEXT (mutant, must FAIL with the line port): no early lookup of the next line.
//      +MUT_NO_HINT (mutant, must FAIL with the line port): the early lookup ignores backward
//      branches, so a loop across two lines loses its first line.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fetch_cpi_tb #(
    parameter bit LINE_PORT = 1'b1      // FEAT-039 step 3: the core uses the I-cache line port
);
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, S1 = 17, S7 = 23, T9 = 25;
    localparam int CODE = 'h1000, MARK = 'h800, K5_CODE = 'h2000, K5_LEN = 256, K6_N = 100;
    localparam int K1_PASSES = 8, K1_LEN = 128, K2_N = 1000, K3_N = 1000, K4_LINES = 16, K4_ROUNDS = 64;

    logic clk = 1'b0, cache_rst_n = 1'b0, core_rst_n = 1'b0;
    always #5 clk = ~clk;
    int lat = 0;

    logic        c_HSEL, c_HWRITE;          // core instruction port
    logic [1:0]  c_HTRANS;
    logic [2:0]  c_HSIZE;
    logic [3:0]  c_HPROT;
    logic [31:0] c_HADDR, c_HWDATA, c_HRDATA;
    logic        c_HREADY;
    logic        d_HSEL, d_HWRITE;          // core data port
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA;
    logic        d_HREADY;
    logic [31:0] m_HADDR, m_HWDATA, m_HRDATA;   // cache to memory
    logic [1:0]  m_HTRANS;
    logic        m_HWRITE, m_HREADY;
    logic [2:0]  m_HSIZE;
    logic [3:0]  m_HPROT;

    // FEAT-039 line port between the core's fetch unit and the I-cache
    logic          iline_req, iline_cacheable, iline_hit;
    logic [31:0]   iline_addr;
    logic [127:0]  iline_data;
    mips32_1 #(.A(32), .D(32), .O(5), .LINE_PORT(LINE_PORT)) u_core (
        .i_clk(clk), .i_rst_n(core_rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_HSEL), .i_HWRITE(c_HWRITE), .i_HTRANS(c_HTRANS), .i_HSIZE(c_HSIZE),
        .i_HPROT(c_HPROT), .i_HADDR(c_HADDR), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA),
        .i_HREADY(c_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'h0), .d_HREADY(d_HREADY), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(iline_req), .o_iline_addr(iline_addr), .o_iline_cacheable(iline_cacheable),
        .i_iline_hit(iline_hit), .i_iline_data(iline_data),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    icache_4kb u_icache (
        .clk(clk), .rst_n(cache_rst_n), .i_invalidate(1'b0), .i_snoop(1'b0), .i_snoop_addr(32'h0),
        .i_line_req(iline_req), .i_line_addr(iline_addr), .i_line_cacheable(iline_cacheable),
        .o_line_hit(iline_hit), .o_line_data(iline_data),
        .i_HADDR(c_HADDR), .i_HWRITE(c_HWRITE), .i_HSIZE(c_HSIZE), .i_HTRANS(c_HTRANS),
        .i_HPROT(c_HPROT), .i_HWDATA(c_HWDATA), .i_HRDATA(c_HRDATA), .i_HREADY(c_HREADY),
        .o_HADDR(m_HADDR), .o_HWRITE(m_HWRITE), .o_HSIZE(m_HSIZE), .o_HTRANS(m_HTRANS),
        .o_HPROT(m_HPROT), .o_HWDATA(m_HWDATA), .o_HRDATA(m_HRDATA), .o_HREADY(m_HREADY));

    //-----------------------------------------------------------------------------------
    // Memory: RAM (16 KB) at physical 0, ROM at 1FC0_0000; fixed data-phase latency
    //-----------------------------------------------------------------------------------
    logic [31:0] ram [0:4095];
    logic [31:0] rom [0:63];
    function automatic logic [31:0] rd(input logic [31:0] a);
        rd = (a[31:28] == 4'h0) ? ram[a[13:2]] : rom[a[7:2]];
    endfunction

    logic        i_dp = 1'b0;
    logic [31:0] i_dp_addr = '0;
    int          i_left = 0;
    assign m_HREADY = !(i_dp && i_left != 0);
    assign m_HRDATA = rd(i_dp_addr);
    always @(posedge clk) begin
        if (i_dp && i_left != 0) i_left <= i_left - 1;
        else begin
            i_dp <= m_HTRANS[1];
            if (m_HTRANS[1]) begin
                i_dp_addr <= m_HADDR;
                i_left    <= lat;
            end
        end
    end

    // Data side: stores only (markers); timestamp each marker write
    logic        d_dp = 1'b0;
    logic [31:0] d_dp_addr = '0;
    int          d_left = 0;
    assign d_HREADY = !(d_dp && d_left != 0);

    int retired = 0, cycle = 0;
    int mark_cycle [8], mark_retired [8], mark_ihit [8], mark_imiss [8], mark_reload [8];
    int ihit = 0, imiss = 0, reload = 0;
    always @(posedge clk) if (core_rst_n) begin
        cycle++;
        if (u_core.ex_valid && !u_core.memory_stall) retired++;
        if ((u_icache.acc_c && u_icache.tag_hit_c) || u_icache.o_line_hit) ihit++;   // AHB or line port
        if (u_core.u_instruction_memory.miss_start_c) reload++;                         // line buffer reloads
        if (u_icache.fill_start_c) imiss++;
        if (d_dp && d_left != 0) d_left <= d_left - 1;
        else begin
            if (d_dp && d_dp_addr == MARK && d_HWDATA < 8) begin
                mark_cycle[d_HWDATA]   = cycle;
                mark_retired[d_HWDATA] = retired;
                mark_ihit[d_HWDATA]    = ihit;
                mark_imiss[d_HWDATA]   = imiss;
                mark_reload[d_HWDATA]  = reload;
            end
            d_dp <= d_HSEL && d_HTRANS[1] && d_HWRITE;
            if (d_HSEL && d_HTRANS[1]) begin
                d_dp_addr <= d_HADDR;
                d_left    <= lat;
            end
        end
    end

    initial if ($test$plusargs("MUT_NO_DEFER")) force u_core.fetch_defer_c = 1'b0;
    initial if ($test$plusargs("MUT_NO_EARLY")) force u_core.u_instruction_memory.early_hit_c = 1'b0;
    initial if ($test$plusargs("MUT_NO_NEXT")) force u_core.u_instruction_memory.nl_req_c = 1'b0;
    initial if ($test$plusargs("MUT_NO_HINT")) force u_core.u_instruction_memory.leaves_c = 1'b0;

    // +TRACE: print the first instruction bursts after marker 1 (inside K2), with the PC
    int trace_n = 0;
    always @(posedge clk) if ($test$plusargs("TRACE") && mark_cycle[1] >= 0 && mark_cycle[2] < 0
                              && trace_n < 12 && c_HTRANS == 2'b10 && c_HREADY) begin
        $display("TRACE cycle %0d: line fetch %08h", cycle, c_HADDR);
        trace_n++;
    end

    //-----------------------------------------------------------------------------------
    // Assembler (code in RAM)
    //-----------------------------------------------------------------------------------
    localparam int L_K1 = 0, L_K2 = 1, L_K3 = 2, L_K4 = 3, L_STOP = 4, L_K6 = 5, L_K3X = 6, L_K4B = 7;
    localparam int NUM_LABELS = L_K4B + K4_LINES;
    int pc = CODE >> 2;
    int k2_at = 0;
    int k5_ret = 0;
    int label_at [NUM_LABELS];
    int fix_at [$];
    int fix_label [$];

    task automatic emit(input logic [31:0] w);
        ram[pc] = w;
        pc++;
    endtask
    task automatic label(input int l);
        label_at[l] = pc;
    endtask
    task automatic i_type(input int op, input int rs, input int rt, input int imm);
        emit({6'(op), 5'(rs), 5'(rt), 16'(imm)});
    endtask
    task automatic nop();                                        emit(32'h0); endtask
    task automatic lui(input int t, input int i);                i_type('h0F, 0, t, i); endtask
    task automatic ori(input int t, input int s, input int i);   i_type('h0D, s, t, i); endtask
    task automatic addiu(input int t, input int s, input int i); i_type('h09, s, t, i); endtask
    task automatic sw(input int t, input int off, input int b);  i_type('h2B, b, t, off); endtask
    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask
    task automatic jr(input int s);                              emit({6'd0, 5'(s), 15'd0, 6'h08}); endtask
    task automatic mark(input int id);
        ori(T0, ZERO, id);
        sw(T0, 0, S7);
    endtask
    task automatic align_to(input int word);    // pad with NOPs to word `word` of a line
        while ((pc % 4) != word) nop();
    endtask

    task automatic assemble();
        rom[0] = 32'h3C1A_8000;                     // lui k0, 0x8000
        rom[1] = 32'h375A_0000 | CODE;              // ori k0, k0, CODE
        rom[2] = 32'h0340_0008;                     // jr  k0
        rom[3] = 32'h0000_0000;                     //  nop
        lui(S7, 'hA000);
        ori(S7, S7, MARK);
        mark(0);
        // K1: straight line
        ori(T2, ZERO, K1_PASSES);
        align_to(0);
        label(L_K1);
        for (int i = 0; i < K1_LEN; i++) addiu(S1, S1, 1);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_K1);
        nop();
        mark(1);
        // K2: tight loop inside one line
        ori(T2, ZERO, K2_N);
        align_to(0);
        label(L_K2);
        k2_at = pc * 4;
        addiu(S1, S1, 1);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_K2);
        nop();
        mark(2);
        // K3: loop across two lines (starts at word 2). Two iterations first, so that the line
        // after the loop is in the I-cache and an early lookup of it could evict the loop
        ori(T1, ZERO, 0);
        ori(T2, ZERO, 2);
        align_to(2);
        label(L_K3);
        addiu(S1, S1, 1);
        addiu(S1, S1, 1);
        addiu(S1, S1, 1);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_K3);
        nop();
        bne(T1, ZERO, L_K3X);
        ori(T1, ZERO, 1);
        beq(ZERO, ZERO, L_K3);
        ori(T2, ZERO, K3_N - 2);
        label(L_K3X);
        mark(3);
        // K4: branch chain, one line per link
        ori(T2, ZERO, K4_ROUNDS);
        align_to(0);
        for (int k = 0; k < K4_LINES; k++) begin
            align_to(0);
            label(L_K4B + k);
            addiu(S1, S1, 1);
            if (k < K4_LINES - 1) begin
                beq(ZERO, ZERO, L_K4B + k + 1);
                nop();
            end else begin
                addiu(T2, T2, -1);
                bne(T2, ZERO, L_K4B);
                nop();
            end
        end
        mark(4);
        // K5: jump to the uncached (kseg1) alias of K5_CODE, run it, come back to kseg0
        lui(T9, 'hA000);
        ori(T9, T9, K5_CODE);
        jr(T9);
        nop();
        k5_ret = pc;
        mark(6);
        label(L_STOP);
        beq(ZERO, ZERO, L_STOP);
        nop();
        pc = K5_CODE >> 2;
        for (int i = 0; i < K5_LEN; i++) addiu(S1, S1, 1);
        // K6 (still uncached): K3's loop across two lines
        mark(5);
        ori(T2, ZERO, K6_N);
        align_to(2);
        label(L_K6);
        addiu(S1, S1, 1);
        addiu(S1, S1, 1);
        addiu(S1, S1, 1);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_K6);
        nop();
        lui(T9, 'h8000);
        ori(T9, T9, k5_ret * 4);
        jr(T9);
        nop();
        foreach (fix_at[i]) ram[fix_at[i]][15:0] = 16'(label_at[fix_label[i]] - (fix_at[i] + 1));
    endtask

    //-----------------------------------------------------------------------------------
    // Run and report
    //-----------------------------------------------------------------------------------
    initial begin
        string names [6] = '{"K1 straight line", "K2 loop in one line", "K3 loop across lines", "K4 branch chain",
                             "K5 uncached straight", "K6 uncached loop"};
        int errors = 0;
        int exp_s1;
        if (!$value$plusargs("LAT=%d", lat)) lat = 0;
        foreach (ram[i]) ram[i] = 32'h0;
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (mark_cycle[i]) mark_cycle[i] = -1;
        assemble();
        repeat (5) @(posedge clk);
        cache_rst_n <= 1'b1;
        repeat (5) @(posedge clk);
        core_rst_n <= 1'b1;
        if ($test$plusargs("TRACE")) $display("TRACE K2 loop line at %08h", k2_at);
        while (mark_cycle[6] < 0 && cycle < 3000000) @(posedge clk);

        if (mark_cycle[6] < 0) begin
            $display("FAIL: program did not reach the last marker");
            errors++;
        end
        exp_s1 = K1_PASSES * K1_LEN + K2_N + 3 * K3_N + K4_LINES * K4_ROUNDS + K5_LEN + 3 * K6_N;
        if (u_core.u_registers.gpr[S1] !== 32'(exp_s1)) begin
            $display("FAIL: s1 = %0d, expected %0d", u_core.u_registers.gpr[S1], exp_s1);
            errors++;
        end
        for (int k = 0; k < 6; k++) begin
            int cyc, ins;
            cyc = mark_cycle[k + 1] - mark_cycle[k];
            ins = mark_retired[k + 1] - mark_retired[k];
            $display("FETCH LP=%0d LAT=%0d %-22s %6d instructions %7d cycles  CPI %5.2f  line reloads %0d (I-cache hits %0d misses %0d)",
                     LINE_PORT, lat, names[k], ins, cyc, real'(cyc) / real'(ins > 0 ? ins : 1),
                     mark_reload[k + 1] - mark_reload[k],
                     mark_ihit[k + 1] - mark_ihit[k], mark_imiss[k + 1] - mark_imiss[k]);
        end
        // FEAT-039 step 2: a loop inside one line stays in the fetch line buffer; a taken
        // branch must not make the fetch unit refill the line after it
        if (mark_reload[2] - mark_reload[1] > 10) begin
            $display("FAIL: K2 reloaded the fetch line buffer %0d times; a loop inside one line needs none",
                     mark_reload[2] - mark_reload[1]);
            errors++;
        end
        // FEAT-039 step 4: early restart keeps the uncached miss kernel under 2.9 CPI at
        // latency 0 (3.26 waiting for whole lines)
        if (lat == 0 && (mark_cycle[5] - mark_cycle[4]) * 10 > 29 * (mark_retired[5] - mark_retired[4])) begin
            $display("FAIL: K5 at latency 0 above 2.9 cycles per instruction (early restart)");
            errors++;
        end
        // Early lookup of the next line: K1 (with its cold first pass) ran at 1.71 without it,
        // and K3's two lines stay in the two buffers
        if (LINE_PORT && lat == 0 && (mark_cycle[1] - mark_cycle[0]) * 100 > 140 * (mark_retired[1] - mark_retired[0])) begin
            $display("FAIL: K1 at latency 0 above 1.40 cycles per instruction (early lookup of the next line)");
            errors++;
        end
        if (LINE_PORT && mark_reload[3] - mark_reload[2] > 10) begin
            $display("FAIL: K3 reloaded the fetch line buffers %0d times; two lines need none", mark_reload[3] - mark_reload[2]);
            errors++;
        end
        if (errors == 0) $display("PASS: fetch_cpi_tb");
        else             $display("FAIL: fetch_cpi_tb");
        $finish;
    end
endmodule

`default_nettype wire
