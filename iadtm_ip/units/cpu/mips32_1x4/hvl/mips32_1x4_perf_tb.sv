//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_perf_tb.sv
//  Module:      mips32_1x4_perf_tb
//  Description:
//      FEAT-015 step 6 measurement, workload W1 ("private data"): four cores run one
//      loop from kseg0 RAM (so the I-caches serve it). Each core sums its own 256-word
//      array four times, storing the sum after each pass, then stores 64 more words.
//      Every result word is checked. +LAT=n gives every data phase on both buses a fixed
//      n wait states (an SDRAM stand-in). PERF lines report the cache and bus counters
//      of mips32_1x4_perf_probe.svh; the coherency workload (W2) is mips32_1x4_coh_tb.
//      Parameter DCACHE_EN is passed to mips32_1x4.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module mips32_1x4_perf_tb #(
    parameter bit DCACHE_EN = 1'b1
);
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10;
    localparam int S0 = 16, S1 = 17, S2 = 18, S3 = 19, S6 = 22, S7 = 23, K0 = 26;
    localparam int LOG_BASE = 'h400, LOG_FINISH = 'h18;
    localparam int CODE = 'h1000, ARR = 'h2000, RES = 'h3000, N_WORDS = 256, PASSES = 4, N_TAIL = 64;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int   lat = 0;
    logic i_ready = 1'b1;
    logic d_ready = 1'b1;

    wire         i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    wire [31:0]  i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    wire [2:0]   i_HSIZE, d_HSIZE;
    wire [1:0]   i_HTRANS, d_HTRANS;
    wire [3:0]   i_HPROT, d_HPROT;

    logic [31:0] rom [0:63];
    logic [31:0] ram [0:4095];          // 16 KB at physical 0
    logic [31:0] i_dp_adr = '0;
    logic        i_dp = 1'b0;
    logic        d_dp = 1'b0;
    logic        d_dp_wr = 1'b0;
    logic [31:0] d_dp_adr = '0;
    int          i_left = 0, d_left = 0;

    wire [31:0] i_HRDATA = (i_dp_adr[31:28] == 4'h0) ? ram[i_dp_adr[13:2]] : rom[i_dp_adr[7:2]];
    wire [31:0] d_HRDATA = (d_dp && !d_dp_wr) ? ram[d_dp_adr[13:2]] : 32'hDEAD_BEEF;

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

    //-----------------------------------------------------------------------------------
    // Bus models: fixed data-phase latency (word stores only in this workload)
    //-----------------------------------------------------------------------------------
    always @(negedge clk) begin
        i_ready = !(i_dp && i_left != 0);
        d_ready = !(d_dp && d_left != 0);
    end

    always @(posedge clk) begin
        if (i_ready && i_HSEL && i_HTRANS[1]) i_dp_adr <= i_HADDR;
        if (i_ready) i_dp <= i_HSEL && i_HTRANS[1];
        if (i_dp && i_left != 0) i_left <= i_left - 1;
        if (i_ready && i_HSEL && i_HTRANS[1]) i_left <= lat;
        if (d_dp && d_left != 0) d_left <= d_left - 1;
        if (d_ready && d_HSEL && d_HTRANS[1]) d_left <= lat;
        if (rst_n && d_ready) begin
            if (d_dp && d_dp_wr) ram[d_dp_adr[13:2]] = d_HWDATA;
            d_dp     <= d_HSEL && d_HTRANS[1];
            d_dp_wr  <= d_HWRITE;
            d_dp_adr <= d_HADDR;
        end
    end

`include "mips32_1x4_perf_probe.svh"

    //-----------------------------------------------------------------------------------
    // Assembler (code goes to RAM; branches only)
    //-----------------------------------------------------------------------------------
    localparam int L_PASS = 0, L_SUM = 1, L_WR = 2, L_STOP = 3, NUM_LABELS = 4;
    int pc = CODE >> 2;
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
    task automatic addu(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h21); endtask
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask
    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask

    task automatic assemble();
        // Boot ROM: jump to the loop in kseg0
        rom[0] = 32'h3C1A_8000;                     // lui k0, 0x8000
        rom[1] = 32'h375A_0000 | CODE;              // ori k0, k0, CODE
        rom[2] = 32'h0340_0008;                     // jr  k0
        rom[3] = 32'h0000_0000;                     //  nop
        // s0 = core, s2 = log (kseg1), s6 = own array, s7 = own results (kseg0)
        mfc0(S0, 15, 1);
        andi(S0, S0, 'h3FF);
        lui(S2, 'hA000);
        ori(S2, S2, LOG_BASE);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        lui(S6, 'h8000);
        ori(S6, S6, ARR);
        sll(T0, S0, 10);
        addu(S6, S6, T0);
        lui(S7, 'h8000);
        ori(S7, S7, RES);
        sll(T0, S0, 9);
        addu(S7, S7, T0);
        ori(S3, ZERO, PASSES);
        label(L_PASS);
        addu(T0, S6, ZERO);
        ori(T2, ZERO, N_WORDS);
        label(L_SUM);
        lw(T1, 0, T0);
        addu(S1, S1, T1);
        addiu(T0, T0, 4);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_SUM);
        nop();
        sw(S1, 0, S7);
        addiu(S7, S7, 4);
        addiu(S3, S3, -1);
        bne(S3, ZERO, L_PASS);
        nop();
        ori(T2, ZERO, N_TAIL);
        label(L_WR);
        sw(S1, 0, S7);
        addiu(S1, S1, 1);
        addiu(S7, S7, 4);
        addiu(T2, T2, -1);
        bne(T2, ZERO, L_WR);
        nop();
        ori(T0, ZERO, 1);
        sw(T0, LOG_FINISH, S2);
        label(L_STOP);
        beq(ZERO, ZERO, L_STOP);
        nop();
        foreach (fix_at[i]) ram[fix_at[i]][15:0] = 16'(label_at[fix_label[i]] - (fix_at[i] + 1));
    endtask

    //-----------------------------------------------------------------------------------
    // Run and check
    //-----------------------------------------------------------------------------------
    function automatic bit all_finished();
        all_finished = 1'b1;
        for (int c = 0; c < 4; c++) if (ram[(LOG_BASE + c * 'h40 + LOG_FINISH) >> 2] != 32'd1) all_finished = 1'b0;
    endfunction

    initial begin
        int cycles, errors;
        logic [31:0] total, exp;
        if (!$value$plusargs("LAT=%d", lat)) lat = 0;
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        for (int c = 0; c < 4; c++)
            for (int i = 0; i < N_WORDS; i++)
                ram[(ARR + c * 'h400) / 4 + i] = 32'((c + 1) * 1000 + 7 * i);
        assemble();

        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        cycles = 0;
        while (!all_finished() && cycles < 2000000) begin
            @(posedge clk);
            cycles++;
        end

        errors = 0;
        if (!all_finished()) begin
            $display("FAIL: not every core finished");
            errors++;
        end
        for (int c = 0; c < 4; c++) begin
            total = 0;
            for (int i = 0; i < N_WORDS; i++) total += 32'((c + 1) * 1000 + 7 * i);
            for (int k = 0; k < PASSES + N_TAIL; k++) begin
                exp = (k < PASSES) ? total * (k + 1) : total * PASSES + 32'(k - PASSES);
                if (ram[(RES + c * 'h200) / 4 + k] !== exp) begin
                    if (errors < 10) $display("FAIL: core %0d result %0d = %08h, expected %08h",
                                              c, k, ram[(RES + c * 'h200) / 4 + k], exp);
                    errors++;
                end
            end
        end
        $display("INFO: W1 DCACHE_EN=%0d LAT=%0d, finished after %0d cycles", DCACHE_EN, lat, cycles);
        perf_report($sformatf("W1 D%0d L%0d", DCACHE_EN, lat), cycles);
        if (errors == 0) $display("PASS: mips32_1x4_perf_tb");
        else             $display("FAIL: mips32_1x4_perf_tb (%0d errors)", errors);
        $finish;
    end
endmodule

`default_nettype wire
