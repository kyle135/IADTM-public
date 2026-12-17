//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
// Company Name:    It's All Digital To Me
// Author:          Kyle D. Gilsdorf
//
// Module:          ecc_memory_tb
// Description:     Complete testbench for ecc_memory — dual-clock memory with SECDED ecc.
//                  Verifies encoder, decoder, single-error correction, and double-error
//                  detection by injecting bit flips directly into the internal memory array.
//
// Test Plan:
//   Test 1 — Basic write / read-back (no errors)
//   Test 2 — Reset clears read register
//   Test 3 — Sequential write / sequential read-back
//   Test 4 — Random write / full read-back sweep
//   Test 5 — Single-bit error injection → sec=1, data corrected
//   Test 6 — Double-bit error injection → ded=1
//   Test 7 — Overall-parity-only flip → sec=1, data unaffected
//   Test 8 — Random stress test with no errors
//   Test 9 — Error injection through i_inject_mask (INJECT_PORT=1)
//   Test 10 — SYNC_STATUS latency
//   Test 11 — Scrubber refresh of a single-bit error
//   Test 12 — Scrubber against user traffic (write-back pre-emption, writes to the scrubbed
//             word, reads during scrubbing, rdata hold)
//
// ecc_env (fourteen configurations of the CODE / SYM / RS_T / SPLIT_STORAGE options, each with
// its own clocks, random data and a model of the stored data):
//   e0  Hamming N=8   split storage                 e1  Hamming N=16  split storage, SYNC_STATUS
//   e2  RS SYM=4 T=1  N=16                          e3  RS SYM=4 T=2  N=16
//   e4  RS SYM=8 T=2  N=32 split                    e5  RS SYM=5 T=1  N=8  split, SYNC_STATUS
//   e6  RS SYM=3 T=2  N=8  (longest codeword, n=7)  e7  RS SYM=6 T=2  N=24 split
//   e8  RS SYM=8 T=1  N=8  (K=1)                    e9  RS SYM=4 T=2  N=10 (padded), SYNC_STATUS
//   e10 RS SYM=7 T=2  N=14
//   s0..s2  scrubber with RS SYM=4 T=1, RS SYM=5 T=2 split, Hamming split, on independent
//           clocks, idle-time repair then random user traffic against fresh faults
// Per configuration: known-answer check symbols from an independent reference, data part
// of the split arrays, fill + read-back, every single-bit / single-symbol error (all values),
// every double-bit error (Hamming) or every symbol pair (RS T=2), bursts of SYM+1 bits across a
// symbol boundary (RS T=2), more-than-T errors (never silent), faults placed in the stored
// arrays, and reset of the read register.
//
//-------------------------------------------------------------------------------------------------
`timescale 1ns/1ps

module ecc_env
#(  parameter integer ID    = 0,
    parameter integer N     = 8,
    parameter integer D     = 8,
    parameter integer CODE  = 0,
    parameter integer SYM   = 4,
    parameter integer RS_T  = 1,
    parameter integer SPLIT = 0,
    parameter integer SYNC  = 0,
    parameter integer SCRUB = 0,
    parameter integer NSAMP = 48
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    function integer parity_bits;
        input integer dw;
        integer p;
        integer found;
        begin
            found = 32;
            for (p = 1; p < 32; p = p + 1)
                if (((1 << p) >= dw + p + 1) && (p < found))
                    found = p;
            parity_bits = found;
        end
    endfunction

    // Check symbols produced for data symbol 0 = 1 (all other data zero), computed with an
    // independent reference implementation (generator polynomial (x+a)...(x+a^2T)).
    function [31:0] kat_cp;
        input integer sym;
        input integer t;
        begin
            kat_cp = 32'd0;
            if (sym == 4 && t == 1) kat_cp = 32'h00000068;
            if (sym == 4 && t == 2) kat_cp = 32'h0000DC87;
            if (sym == 8 && t == 1) kat_cp = 32'h00000608;
            if (sym == 8 && t == 2) kat_cp = 32'h1ED8E774;
            if (sym == 5 && t == 1) kat_cp = 32'h000000C8;
            if (sym == 5 && t == 2) kat_cp = 32'h000F1931;
            if (sym == 3 && t == 2) kat_cp = 32'h00000653;
            if (sym == 6 && t == 2) kat_cp = 32'h0079D470;
            if (sym == 7 && t == 2) kat_cp = 32'h03D47FC8;
        end
    endfunction

    localparam integer A       = $clog2(D);
    localparam integer K       = (N + SYM - 1) / SYM;
    localparam integer R       = 2 * RS_T;
    localparam integer NSY     = K + R;
    localparam integer P       = parity_bits(N);
    localparam integer C       = (CODE == 0) ? (N + P + 1) : (NSY * SYM);
    localparam integer CD      = (CODE == 0) ? N : (K * SYM);
    localparam integer CC      = C - CD;
    localparam integer FULL    = (1 << SYM) - 1;
    localparam integer CAP     = (CODE == 0) ? 1 : RS_T;           // correctable errors per word
    localparam [31:0]  KAT_CP  = kat_cp(SYM, RS_T);
    localparam integer KAT_OK  = (CODE == 1 && KAT_CP != 32'd0) ? 1 : 0;
    localparam integer HAS_ACC = (SPLIT != 0 || CODE == 1) ? 1 : 0;      // stored arrays reachable by the TB

    reg              wclk   = 1'b0;
    reg              rclk_g = 1'b0;
    wire             rclk   = rclk_g;               // independent of wclk, scrubber included
    reg              wrst   = 1'b1;
    reg              rrst   = 1'b1;
    reg  [A-1:0]     wadr   = {A{1'b0}};
    reg              wena   = 1'b0;
    reg  [N-1:0]     wdata  = {N{1'b0}};
    reg  [A-1:0]     radr   = {A{1'b0}};
    reg              rena   = 1'b0;
    reg  [C-1:0]     inj    = {C{1'b0}};
    wire [N-1:0]     rdata;
    wire             sec;
    wire             ded;
    wire             scrub_busy;
    wire [A-1:0]     scrub_addr;
    wire             scrub_corr;

    initial forever #5 wclk   = ~wclk;
    initial forever #7 rclk_g = ~rclk_g;

    ecc_memory
    #(  .N(N), .D(D), .A(A),
        .SYNC_STATUS(SYNC), .INJECT_PORT(1), .SCRUB_ENABLE(SCRUB),
        .CODE(CODE), .SYM(SYM), .RS_T(RS_T), .SPLIT_STORAGE(SPLIT)
    ) u_dut (
        .wclk(wclk), .wrst(wrst), .wadr(wadr), .wena(wena), .wdata(wdata),
        .rclk(rclk), .rrst(rrst), .radr(radr), .rena(rena),
        .rdata(rdata), .sec(sec), .ded(ded),
        .i_inject_mask(inj),
        .o_scrub_busy(scrub_busy), .o_scrub_addr(scrub_addr), .o_scrub_correct(scrub_corr)
    );

    //-----------------------------------------------------------------------------
    // Hierarchical access to the stored data (peek / corrupt)
    //-----------------------------------------------------------------------------
    reg  [A-1:0]  pk_a  = {A{1'b0}};
    reg  [CD-1:0] pk_d;
    reg  [CC-1:0] pk_c;
    reg  [A-1:0]  cor_a = {A{1'b0}};
    reg  [CD-1:0] cor_d = {CD{1'b0}};
    reg  [CC-1:0] cor_c = {CC{1'b0}};
    event         pk_ev;
    event         cor_ev;

    generate
        if (SPLIT != 0) begin : g_acc
            always @(pk_ev) begin
                pk_d = u_dut.gen_split_storage.mem_d[pk_a];
                pk_c = u_dut.gen_split_storage.mem_c[pk_a];
            end
            always @(cor_ev) begin
                u_dut.gen_split_storage.mem_d[cor_a] = u_dut.gen_split_storage.mem_d[cor_a] ^ cor_d;
                u_dut.gen_split_storage.mem_c[cor_a] = u_dut.gen_split_storage.mem_c[cor_a] ^ cor_c;
            end
        end else if (CODE == 1) begin : g_acc
            always @(pk_ev) begin
                {pk_d, pk_c} = u_dut.mem[pk_a];
            end
            always @(cor_ev) begin
                u_dut.mem[cor_a] = u_dut.mem[cor_a] ^ {cor_d, cor_c};
            end
        end
    endgenerate

    //-----------------------------------------------------------------------------
    // Model, random numbers, drivers and checkers
    //-----------------------------------------------------------------------------
    reg [N-1:0] refm [0:D-1];
    integer     seed;
    integer     det_cnt;      // more-than-T patterns flagged ded
    integer     mis_cnt;      // more-than-T patterns miscorrected (sec)
    integer     corr_count;   // scrubber write-back pulses
    integer     preempt_cnt;  // scrubber write-backs pre-empted by a user write
    integer     ntest;        // checks in the current phase
    reg         pend [0:D-1]; // fault injected, not yet repaired or overwritten

    always @(posedge wclk) begin
        if (scrub_corr === 1'b1) begin
            corr_count = corr_count + 1;
            pend[scrub_addr] = 1'b0;
        end
        if (u_dut.scrub_check_r === 1'b1 && u_dut.scrub_sec === 1'b1 && wena === 1'b1 && wrst === 1'b0)
            preempt_cnt = preempt_cnt + 1;
    end

    task nextrnd;
        output [31:0] v;
        begin
            v = $random(seed);
        end
    endtask

    task rndsym;                                  // non-zero symbol value
        output [31:0] e;
        reg    [31:0] r;
        begin
            nextrnd(r);
            e = (r % FULL) + 1;
        end
    endtask

    task pick_pos;                                // random position in [0, limit) avoiding two
        input  integer limit;
        input  integer avoid0;
        input  integer avoid1;
        output integer p;
        reg    [31:0]  r;
        begin
            nextrnd(r);
            p = r % limit;
            while (p == avoid0 || p == avoid1) begin
                nextrnd(r);
                p = r % limit;
            end
        end
    endtask

    task wr;
        input integer a;
        input [N-1:0] d;
        begin
            @(negedge wclk);
            wadr = a;
            wdata = d;
            wena = 1'b1;
            @(negedge wclk);
            wena = 1'b0;
            refm[a] = d;
        end
    endtask

    task rd;                                      // load read_cw (and settle SYNC_STATUS)
        input integer a;
        begin
            @(negedge rclk);
            radr = a;
            rena = 1'b1;
            @(negedge rclk);
            rena = 1'b0;
            if (SYNC != 0) @(negedge rclk);
        end
    endtask

    task smp;                                     // apply a codeword error mask and let it settle
        input [C-1:0] m;
        begin
            inj = m;
            if (SYNC != 0) begin
                @(posedge rclk);
                #1;
            end else begin
                #1;
            end
        end
    endtask

    task chk;
        input [N-1:0] ed;
        input         es;
        input         ee;
        input         cdat;
        input integer tag;
        begin
            ntest = ntest + 1;
            if (sec === es && ded === ee && (cdat == 1'b0 || rdata === ed)) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                if (fail_count <= 12)
                    $display("[ecc_env %0d][FAIL] tag %0d: sec=%b(exp %b) ded=%b(exp %b) rdata=%h(exp %h) inj=%h @%0t",
                             ID, tag, sec, es, ded, ee, rdata, ed, inj, $realtime);
            end
        end
    endtask

    task verify_claim;                            // a claimed correction must be a codeword within T symbols
        input integer a;                          // address whose stored word is being read
        integer       scr;
        integer       s;
        integer       ndiff;
        reg [C-1:0]   recv;
        reg [C-1:0]   enc;
        reg [N-1:0]   claimed;
        reg [N-1:0]   saved;
        begin
            scr = (a == D - 1) ? 0 : (D - 1);
            pk_a = a;
            -> pk_ev;
            #1;
            recv    = {pk_d, pk_c} ^ inj;
            claimed = rdata;
            saved   = refm[scr];
            wr(scr, claimed);                     // re-encode the claimed data in a scratch word
            repeat (3) @(posedge wclk);
            pk_a = scr;
            -> pk_ev;
            #1;
            enc  = {pk_d, pk_c};
            ndiff = 0;
            for (s = 0; s < NSY; s = s + 1)
                if (recv[s*SYM +: SYM] !== enc[s*SYM +: SYM]) ndiff = ndiff + 1;
            wr(scr, saved);
            repeat (3) @(posedge wclk);
            ntest = ntest + 1;
            if (ndiff <= RS_T) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                if (fail_count <= 12)
                    $display("[ecc_env %0d][FAIL] claimed correction is %0d symbols from the received word (T=%0d) inj=%h",
                             ID, ndiff, RS_T, inj);
            end
        end
    endtask

    task chk_flag;                                // an error word must never read back silently
        input integer tag;
        input integer a;
        begin
            ntest = ntest + 1;
            if ((sec ^ ded) === 1'b1) begin
                pass_count = pass_count + 1;
                if (ded === 1'b1) begin
                    det_cnt = det_cnt + 1;
                end else begin
                    mis_cnt = mis_cnt + 1;
                    verify_claim(a);
                end
            end else begin
                fail_count = fail_count + 1;
                if (fail_count <= 12)
                    $display("[ecc_env %0d][FAIL] tag %0d: silent error sec=%b ded=%b inj=%h @%0t",
                             ID, tag, sec, ded, inj, $realtime);
            end
        end
    endtask

    function [C-1:0] put_sym;
        input [C-1:0]  base;
        input integer  p;
        input [31:0]   e;
        begin
            put_sym = base;
            put_sym[p*SYM +: SYM] = e[SYM-1:0];
        end
    endfunction

    task rand_fault;                              // n bit (Hamming) / symbol (RS) errors in the stored arrays
        input integer n;
        integer       i;
        integer       p0;
        integer       p1;
        integer       p;
        reg    [31:0] e;
        begin
            cor_d = {CD{1'b0}};
            cor_c = {CC{1'b0}};
            p0 = -1;
            p1 = -1;
            for (i = 0; i < n; i = i + 1) begin
                if (CODE == 0) begin
                    pick_pos(C, p0, p1, p);
                    if (p < CD) cor_d[p]      = 1'b1;
                    else        cor_c[p - CD] = 1'b1;
                end else begin
                    pick_pos(NSY, p0, p1, p);
                    rndsym(e);
                    if (p < R) cor_c[p*SYM +: SYM]       = e[SYM-1:0];
                    else       cor_d[(p-R)*SYM +: SYM]   = e[SYM-1:0];
                end
                if (i == 0) p0 = p;
                else        p1 = p;
            end
        end
    endtask

    //-----------------------------------------------------------------------------
    // Phases
    //-----------------------------------------------------------------------------
    task phase_kat;
        begin
            wr(0, {{(N-1){1'b0}}, 1'b1});
            repeat (3) @(posedge wclk);
            pk_a = 0;
            -> pk_ev;
            #1;
            ntest = ntest + 1;
            if (pk_c === KAT_CP[CC-1:0] && pk_d[N-1:0] === refm[0]) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                $display("[ecc_env %0d][FAIL] KAT: check part %h (exp %h) data part %h", ID, pk_c, KAT_CP[CC-1:0], pk_d);
            end
        end
    endtask

    task phase_fill;
        integer a;
        reg [31:0] r;
        begin
            for (a = 0; a < D; a = a + 1) begin
                nextrnd(r);
                wr(a, r[N-1:0]);
            end
            repeat (3) @(posedge wclk);
            for (a = 0; a < D; a = a + 1) begin
                rd(a);
                smp({C{1'b0}});
                chk(refm[a], 1'b0, 1'b0, 1'b1, 1);
            end
            if (HAS_ACC) begin
                for (a = 0; a < D; a = a + 1) begin
                    pk_a = a;
                    -> pk_ev;
                    #1;
                    ntest = ntest + 1;
                    if (pk_d[N-1:0] === refm[a] && (pk_d >> N) === {CD{1'b0}}) pass_count = pass_count + 1;
                    else begin
                        fail_count = fail_count + 1;
                        $display("[ecc_env %0d][FAIL] stored data part %h != %h (addr %0d)", ID, pk_d, refm[a], a);
                    end
                end
            end
        end
    endtask

    task phase_single;                            // every one-bit / one-symbol error at two addresses
        integer ai;
        integer addr;
        integer b;
        integer p;
        integer e;
        begin
            for (ai = 0; ai < 2; ai = ai + 1) begin
                addr = (ai == 0) ? 0 : (D - 1);
                rd(addr);
                if (CODE == 0) begin
                    for (b = 0; b < C; b = b + 1) begin
                        smp({C{1'b0}} | ({{(C-1){1'b0}}, 1'b1} << b));
                        chk(refm[addr], 1'b1, 1'b0, 1'b1, 2);
                    end
                end else begin
                    for (p = 0; p < NSY; p = p + 1)
                        for (e = 1; e <= FULL; e = e + 1) begin
                            smp(put_sym({C{1'b0}}, p, e));
                            chk(refm[addr], 1'b1, 1'b0, 1'b1, 3);
                        end
                end
                smp({C{1'b0}});
            end
        end
    endtask

    task phase_pairs_hamming;                     // every double-bit error is detected
        integer b0;
        integer b1;
        begin
            rd(0);
            for (b0 = 0; b0 < C - 1; b0 = b0 + 1)
                for (b1 = b0 + 1; b1 < C; b1 = b1 + 1) begin
                    smp(({{(C-1){1'b0}}, 1'b1} << b0) | ({{(C-1){1'b0}}, 1'b1} << b1));
                    chk(refm[0], 1'b0, 1'b1, 1'b0, 4);
                end
            smp({C{1'b0}});
        end
    endtask

    task phase_pairs_rs;                          // T=2: every pair of wrong symbols is corrected
        integer p;
        integer q;
        integer e1;
        integer e2;
        integer s;
        reg [31:0] r1;
        reg [31:0] r2;
        reg [C-1:0] m;
        begin
            rd(1);
            for (p = 0; p < NSY - 1; p = p + 1)
                for (q = p + 1; q < NSY; q = q + 1) begin
                    if (FULL * FULL <= 256) begin
                        for (e1 = 1; e1 <= FULL; e1 = e1 + 1)
                            for (e2 = 1; e2 <= FULL; e2 = e2 + 1) begin
                                m = put_sym(put_sym({C{1'b0}}, p, e1), q, e2);
                                smp(m);
                                chk(refm[1], 1'b1, 1'b0, 1'b1, 5);
                            end
                    end else begin
                        for (s = 0; s < NSAMP; s = s + 1) begin
                            rndsym(r1);
                            rndsym(r2);
                            m = put_sym(put_sym({C{1'b0}}, p, r1), q, r2);
                            smp(m);
                            chk(refm[1], 1'b1, 1'b0, 1'b1, 6);
                        end
                    end
                end
            smp({C{1'b0}});
        end
    endtask

    task phase_burst_rs;                          // T=2: any burst of up to SYM+1 bits (two symbols)
        integer len;
        integer off;
        integer i;
        reg [C-1:0] m;
        begin
            rd(2);
            for (len = 2; len <= SYM + 1; len = len + 1)
                for (off = 0; off + len <= C; off = off + 1) begin
                    m = {C{1'b0}};
                    for (i = 0; i < len; i = i + 1) m[off + i] = 1'b1;
                    smp(m);
                    chk(refm[2], 1'b1, 1'b0, 1'b1, 7);
                end
            smp({C{1'b0}});
        end
    endtask

    task phase_beyond;                            // more than T wrong symbols: never silent
        integer s;
        integer p;
        integer q;
        integer r3;
        reg [31:0] e1;
        reg [31:0] e2;
        reg [31:0] e3;
        reg [C-1:0] m;
        begin
            rd(3);
            det_cnt = 0;
            mis_cnt = 0;
            if (RS_T == 1) begin
                for (p = 0; p < NSY - 1; p = p + 1)
                    for (q = p + 1; q < NSY; q = q + 1)
                        for (s = 0; s < NSAMP / 2; s = s + 1) begin
                            rndsym(e1);
                            rndsym(e2);
                            m = put_sym(put_sym({C{1'b0}}, p, e1), q, e2);
                            smp(m);
                            chk_flag(8, 3);
                        end
            end else begin
                for (s = 0; s < NSAMP * 4; s = s + 1) begin
                    pick_pos(NSY, -1, -1, p);
                    pick_pos(NSY, p, -1, q);
                    pick_pos(NSY, p, q, r3);
                    rndsym(e1);
                    rndsym(e2);
                    rndsym(e3);
                    m = put_sym(put_sym(put_sym({C{1'b0}}, p, e1), q, e2), r3, e3);
                    smp(m);
                    chk_flag(9, 3);
                end
            end
            smp({C{1'b0}});
            $display("[ecc_env %0d] beyond-T patterns: %0d detected, %0d miscorrected", ID, det_cnt, mis_cnt);
        end
    endtask

    task phase_stored;                            // faults placed in the stored arrays, then removed
        integer a;
        integer n;
        reg [31:0] r;
        begin
            for (a = 0; a < D; a = a + 1) begin
                nextrnd(r);
                if (CODE == 0) n = 1 + (r % 2);          // 1 (corrected) or 2 (detected)
                else           n = 1 + (r % RS_T);       // 1 .. T
                rand_fault(n);
                cor_a = a;
                -> cor_ev;
                #1;
                rd(a);
                smp({C{1'b0}});
                if (n <= CAP) chk(refm[a], 1'b1, 1'b0, 1'b1, 10);
                else          chk(refm[a], 1'b0, 1'b1, 1'b0, 11);
                -> cor_ev;                                // XOR the same faults back out
                #1;
                rd(a);
                smp({C{1'b0}});
                chk(refm[a], 1'b0, 1'b0, 1'b1, 12);
            end
        end
    endtask

    task phase_reset;
        begin
            rd(0);
            smp({C{1'b0}});
            @(negedge rclk);
            rrst = 1'b1;
            @(negedge rclk);
            @(negedge rclk);
            chk({N{1'b0}}, 1'b0, 1'b0, 1'b1, 13);
            rrst = 1'b0;
            @(negedge rclk);
            @(negedge rclk);
            if (SYNC != 0) @(negedge rclk);
            chk({N{1'b0}}, 1'b0, 1'b0, 1'b1, 18);   // still clear until the next read
            rd(0);
            smp({C{1'b0}});
            chk(refm[0], 1'b0, 1'b0, 1'b1, 19);
        end
    endtask

    task phase_scrub;
        integer a;
        integer n;
        integer ncorr;
        reg [31:0] r;
        begin
            for (a = 0; a < D; a = a + 1) begin
                nextrnd(r);
                wr(a, r[N-1:0]);
            end
            repeat (4) @(posedge wclk);
            corr_count = 0;
            ncorr      = 0;
            for (a = 0; a < D; a = a + 1) begin
                if (CODE == 0 && a == D - 1) n = 2;       // uncorrectable: must stay untouched
                else                         n = CAP;
                rand_fault(n);
                cor_a = a;
                -> cor_ev;
                #1;
                if (n <= CAP) ncorr = ncorr + 1;
            end
            repeat (D * 12) @(posedge wclk);
            ntest = ntest + 1;
            if (corr_count == ncorr) pass_count = pass_count + 1;
            else begin
                fail_count = fail_count + 1;
                $display("[ecc_env %0d][FAIL] scrubber wrote back %0d words, expected %0d", ID, corr_count, ncorr);
            end
            for (a = 0; a < D; a = a + 1) begin
                rd(a);
                smp({C{1'b0}});
                if (CODE == 0 && a == D - 1) chk(refm[a], 1'b0, 1'b1, 1'b0, 14);
                else                         chk(refm[a], 1'b0, 1'b0, 1'b1, 15);
            end
        end
    endtask

    task phase_scrub_traffic;                     // user traffic while the scrubber repairs faults
        integer i;
        integer a;
        reg [31:0] r;
        reg [31:0] v;
        begin
            for (a = 0; a < D; a = a + 1) pend[a] = 1'b0;
            preempt_cnt = 0;
            for (i = 0; i < D * 64; i = i + 1) begin
                nextrnd(r);
                a = r[15:8] % D;
                case (r[1:0])
                    2'd0: if (pend[a] == 1'b0) begin    // a new correctable fault
                        rand_fault(CAP);
                        cor_a = a;
                        -> cor_ev;
                        #1;
                        pend[a] = 1'b1;
                    end
                    2'd1: begin
                        nextrnd(v);
                        wr(a, v[N-1:0]);
                        pend[a] = 1'b0;
                    end
                    2'd2: begin                         // a pending fault reads back corrected
                        rd(a);
                        smp({C{1'b0}});
                        ntest = ntest + 1;
                        if (rdata === refm[a] && ded === 1'b0) pass_count = pass_count + 1;
                        else begin
                            fail_count = fail_count + 1;
                            if (fail_count <= 12)
                                $display("[ecc_env %0d][FAIL] tag 16: traffic read of %0d: rdata=%h(exp %h) ded=%b @%0t",
                                         ID, a, rdata, refm[a], ded, $realtime);
                        end
                    end
                    default: repeat (r[5:4]) @(posedge wclk);
                endcase
            end
            // Idle: every fault is repaired and no user write was lost or redirected.
            repeat (D * 12) @(posedge wclk);
            for (a = 0; a < D; a = a + 1) begin
                rd(a);
                smp({C{1'b0}});
                chk(refm[a], 1'b0, 1'b0, 1'b1, 17);
            end
            ntest = ntest + 1;
            if (preempt_cnt > 0) pass_count = pass_count + 1;
            else begin
                fail_count = fail_count + 1;
                $display("[ecc_env %0d][FAIL] tag 18: traffic never pre-empted a scrubber write-back", ID);
            end
        end
    endtask

    //-----------------------------------------------------------------------------
    // Main
    //-----------------------------------------------------------------------------
    initial begin
        done       = 1'b0;
        pass_count = 0;
        fail_count = 0;
        det_cnt    = 0;
        mis_cnt    = 0;
        corr_count = 0;
        preempt_cnt = 0;
        ntest      = 0;
        seed       = 32'h1234 + ID * 977;
        repeat (6) @(posedge wclk);
        repeat (2) @(posedge rclk);
        @(negedge wclk);
        wrst = 1'b0;
        @(negedge rclk);
        rrst = 1'b0;
        repeat (2) @(posedge wclk);

        if (SCRUB != 0) begin
            phase_scrub;
            phase_scrub_traffic;
        end else begin
            if (KAT_OK != 0) phase_kat;
            phase_fill;
            phase_single;
            if (CODE == 0) phase_pairs_hamming;
            if (CODE == 1 && RS_T == 2) begin
                phase_pairs_rs;
                phase_burst_rs;
            end
            if (CODE == 1) phase_beyond;
            if (HAS_ACC != 0) phase_stored;
            phase_reset;
        end

        $display("[ecc_env %0d] CODE=%0d N=%0d SYM=%0d T=%0d SPLIT=%0d SYNC=%0d SCRUB=%0d C=%0d : %0d PASS, %0d FAIL",
                 ID, CODE, N, SYM, RS_T, SPLIT, SYNC, SCRUB, C, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : ecc_env

module ecc_memory_tb;

    //-------------------------------------------------------------------------------------
    // Local parameters
    //-------------------------------------------------------------------------------------
    localparam int N         = 8;               // Data width in bits
    localparam int D         = 256;             // Memory depth (smaller for faster sim)
    localparam int A         = $clog2(D);       // Address width
    localparam int RAND_OPS  = 200;             // Number of random operations in stress test

    //-------------------------------------------------------------------------------------
    // Compile-time Hamming parameter computation (mirrors DUT)
    //-------------------------------------------------------------------------------------
    function automatic int calc_parity_bits(int dw);
        for (int p = 1; p < 32; p = p + 1)
            if ((1 << p) >= dw + p + 1) return p;
        return 32;
    endfunction

    localparam int P  = calc_parity_bits(N);    // Hamming parity bits
    localparam int C  = N + P + 1;              // Total codeword width

    //-------------------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------------------
    typedef int     unsigned uint32_t;
    typedef longint unsigned uint64_t;

    //-------------------------------------------------------------------------------------
    // Local nets — DUT connections
    //-------------------------------------------------------------------------------------
    // Write interface                          //------------------------------------------
    bit          wclk;                          // Write clock
    bit          wrst;                          // Write reset (active-high)
    bit  [A-1:0] wadr;                          // Write address
    bit          wena;                          // Write enable
    bit  [N-1:0] wdata;                         // Write data
    // Read interface                           //------------------------------------------
    bit          rclk;                          // Read clock
    bit          rrst;                          // Read reset (active-high)
    bit  [A-1:0] radr;                          // Read address
    bit          rena;                          // Read enable
    wire [N-1:0] rdata;                         // Read data (corrected)
    // ecc status                               //------------------------------------------
    wire         sec;                           // Single Error Corrected
    wire         ded;                           // Double Error Detected

    //-------------------------------------------------------------------------------------
    // Testbench state
    //-------------------------------------------------------------------------------------
    bit  [N-1:0] ref_mem [0:D-1];              // Reference memory model
    int          pass_count;                    // Passed checks
    int          fail_count;                    // Failed checks
    int          test_number;                   // Current test ID

    //-------------------------------------------------------------------------------------
    // Module instance — default DUT (all optional features OFF)
    //-------------------------------------------------------------------------------------
    ecc_memory
    #(  .N            ( N    ),
        .D            ( D    ),
        .A            ( A    ),
        .SYNC_STATUS  ( 0    ),
        .INJECT_PORT  ( 0    ),
        .SCRUB_ENABLE ( 0    )
    ) u_ECCMemory (
        .wclk          ( wclk         ),
        .wrst          ( wrst         ),
        .wadr          ( wadr         ),
        .wena          ( wena         ),
        .wdata         ( wdata        ),
        .rclk          ( rclk         ),
        .rrst          ( rrst         ),
        .radr          ( radr         ),
        .rena          ( rena         ),
        .rdata         ( rdata        ),
        .sec           ( sec          ),
        .ded           ( ded          ),
        .i_inject_mask ( {C{1'b0}}    ),    // INJECT_PORT=0 → ignored
        .o_scrub_busy  ( /* unused */ ),
        .o_scrub_addr  ( /* unused */ ),
        .o_scrub_correct ( /* unused */ )
    );

    //-------------------------------------------------------------------------------------
    // INJECT_PORT DUT — for T9
    //-------------------------------------------------------------------------------------
    bit  [C-1:0] inj_mask;
    bit  [A-1:0] inj_radr;  bit inj_rena, inj_wena;
    bit  [N-1:0] inj_wdata;
    wire [N-1:0] inj_rdata;
    wire         inj_sec, inj_ded;

    ecc_memory
    #(  .N(N), .D(D), .A(A),
        .SYNC_STATUS(0), .INJECT_PORT(1), .SCRUB_ENABLE(0)
    ) u_inj (
        .wclk(wclk), .wrst(wrst), .wadr(inj_radr), .wena(inj_wena), .wdata(inj_wdata),
        .rclk(rclk), .rrst(rrst), .radr(inj_radr), .rena(inj_rena),
        .rdata(inj_rdata), .sec(inj_sec), .ded(inj_ded),
        .i_inject_mask(inj_mask),
        .o_scrub_busy(/*unused*/), .o_scrub_addr(/*unused*/), .o_scrub_correct(/*unused*/)
    );

    //-------------------------------------------------------------------------------------
    // SYNC_STATUS DUT — for T10
    //-------------------------------------------------------------------------------------
    bit  [A-1:0] sync_radr; bit sync_rena, sync_wena;
    bit  [N-1:0] sync_wdata;
    wire [N-1:0] sync_rdata;
    wire         sync_sec, sync_ded;

    ecc_memory
    #(  .N(N), .D(D), .A(A),
        .SYNC_STATUS(1), .INJECT_PORT(0), .SCRUB_ENABLE(0)
    ) u_sync (
        .wclk(wclk), .wrst(wrst), .wadr(sync_radr), .wena(sync_wena), .wdata(sync_wdata),
        .rclk(rclk), .rrst(rrst), .radr(sync_radr), .rena(sync_rena),
        .rdata(sync_rdata), .sec(sync_sec), .ded(sync_ded),
        .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(/*unused*/), .o_scrub_addr(/*unused*/), .o_scrub_correct(/*unused*/)
    );

    //-------------------------------------------------------------------------------------
    // SCRUB_ENABLE DUT — for T11 (single-clock: wclk=rclk via tied alias below)
    //-------------------------------------------------------------------------------------
    // Use a tiny memory so the scrubber visits every address quickly.
    localparam int SD = 4;
    localparam int SA = $clog2(SD);
    bit  [SA-1:0] scrub_wadr, scrub_radr;
    bit           scrub_wena, scrub_rena, scrub_wrst, scrub_rrst;
    bit  [N-1:0]  scrub_wdata;
    wire [N-1:0]  scrub_rdata;
    wire          scrub_sec, scrub_ded;
    wire          scrub_busy;
    wire [SA-1:0] scrub_addr_out;
    wire          scrub_correct;

    ecc_memory
    #(  .N(N), .D(SD), .A(SA),
        .SYNC_STATUS(0), .INJECT_PORT(0), .SCRUB_ENABLE(1)
    ) u_scrub (
        .wclk(wclk), .wrst(scrub_wrst), .wadr(scrub_wadr), .wena(scrub_wena), .wdata(scrub_wdata),
        .rclk(wclk), .rrst(scrub_rrst), .radr(scrub_radr), .rena(scrub_rena),
        .rdata(scrub_rdata), .sec(scrub_sec), .ded(scrub_ded),
        .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(scrub_busy), .o_scrub_addr(scrub_addr_out), .o_scrub_correct(scrub_correct)
    );

    //-------------------------------------------------------------------------------------
    // ecc_env configurations — Hamming / Reed-Solomon codes, joint / split storage, scrubber
    //-------------------------------------------------------------------------------------
    wire [13:0] env_d;
    integer ep0, ef0, ep1, ef1, ep2, ef2, ep3, ef3, ep4, ef4, ep5, ef5, ep6, ef6, ep7, ef7;
    integer ep8, ef8, ep9, ef9, ep10, ef10, ep11, ef11, ep12, ef12, ep13, ef13;
    wire        env_done = &env_d;
    integer     env_pass;
    integer     env_fail;

    ecc_env #(.ID(0),  .N(8),  .D(16), .CODE(0), .SPLIT(1))
        u_e0  (.done(env_d[0]),  .pass_count(ep0),  .fail_count(ef0));
    ecc_env #(.ID(1),  .N(16), .D(8),  .CODE(0), .SPLIT(1), .SYNC(1))
        u_e1  (.done(env_d[1]),  .pass_count(ep1),  .fail_count(ef1));
    ecc_env #(.ID(2),  .N(16), .D(8),  .CODE(1), .SYM(4), .RS_T(1))
        u_e2  (.done(env_d[2]),  .pass_count(ep2),  .fail_count(ef2));
    ecc_env #(.ID(3),  .N(16), .D(8),  .CODE(1), .SYM(4), .RS_T(2))
        u_e3  (.done(env_d[3]),  .pass_count(ep3),  .fail_count(ef3));
    ecc_env #(.ID(4),  .N(32), .D(8),  .CODE(1), .SYM(8), .RS_T(2), .SPLIT(1))
        u_e4  (.done(env_d[4]),  .pass_count(ep4),  .fail_count(ef4));
    ecc_env #(.ID(5),  .N(8),  .D(8),  .CODE(1), .SYM(5), .RS_T(1), .SPLIT(1), .SYNC(1))
        u_e5  (.done(env_d[5]),  .pass_count(ep5),  .fail_count(ef5));
    ecc_env #(.ID(6),  .N(8),  .D(8),  .CODE(1), .SYM(3), .RS_T(2))
        u_e6  (.done(env_d[6]),  .pass_count(ep6),  .fail_count(ef6));
    ecc_env #(.ID(7),  .N(24), .D(8),  .CODE(1), .SYM(6), .RS_T(2), .SPLIT(1))
        u_e7  (.done(env_d[7]),  .pass_count(ep7),  .fail_count(ef7));
    ecc_env #(.ID(8),  .N(8),  .D(8),  .CODE(1), .SYM(8), .RS_T(1))
        u_e8  (.done(env_d[8]),  .pass_count(ep8),  .fail_count(ef8));
    ecc_env #(.ID(9),  .N(10), .D(8),  .CODE(1), .SYM(4), .RS_T(2), .SYNC(1))
        u_e9  (.done(env_d[9]),  .pass_count(ep9),  .fail_count(ef9));
    ecc_env #(.ID(10), .N(8),  .D(4),  .CODE(1), .SYM(4), .RS_T(1), .SCRUB(1))
        u_e10 (.done(env_d[10]), .pass_count(ep10), .fail_count(ef10));
    ecc_env #(.ID(11), .N(8),  .D(4),  .CODE(1), .SYM(5), .RS_T(2), .SPLIT(1), .SCRUB(1))
        u_e11 (.done(env_d[11]), .pass_count(ep11), .fail_count(ef11));
    ecc_env #(.ID(12), .N(8),  .D(4),  .CODE(0), .SPLIT(1), .SCRUB(1))
        u_e12 (.done(env_d[12]), .pass_count(ep12), .fail_count(ef12));
    ecc_env #(.ID(13), .N(14), .D(8),  .CODE(1), .SYM(7), .RS_T(2))
        u_e13 (.done(env_d[13]), .pass_count(ep13), .fail_count(ef13));

    always @* begin
        env_pass = ep0 + ep1 + ep2 + ep3 + ep4 + ep5 + ep6 + ep7 + ep8 + ep9 + ep10 + ep11 + ep12 + ep13;
        env_fail = ef0 + ef1 + ef2 + ef3 + ef4 + ef5 + ef6 + ef7 + ef8 + ef9 + ef10 + ef11 + ef12 + ef13;
    end

    //-------------------------------------------------------------------------------------
    // Clock generation — different periods for dual-clock
    //-------------------------------------------------------------------------------------
    initial forever #5ns  wclk = ~wclk;        // 100 MHz (10 ns period)
    initial forever #7ns  rclk = ~rclk;        //  ~71 MHz (14 ns period)

    //-------------------------------------------------------------------------------------
    // Timeout watchdog
    //-------------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #10ms;
        $display("[TEST][ERROR] Simulation timed out at %t", $realtime());
        $finish();
    end : TIMEOUT

    //-------------------------------------------------------------------------------------
    // Helper tasks
    //-------------------------------------------------------------------------------------

    // Initialize all signals to idle
    task automatic idle_all();
        wrst  = 1'b0;
        wadr  = {A{1'b0}};
        wena  = 1'b0;
        wdata = {N{1'b0}};
        rrst  = 1'b0;
        radr  = {A{1'b0}};
        rena  = 1'b0;
    endtask

    // Clear the reference memory
    task automatic clear_ref_mem();
        for (int i = 0; i < D; i++)
            ref_mem[i] = {N{1'b0}};
    endtask

    // Apply resets (active-high)
    task automatic apply_reset();
        wrst = 1'b1;
        rrst = 1'b1;
        repeat (5) @(posedge wclk);
        repeat (5) @(posedge rclk);
        wrst = 1'b0;
        rrst = 1'b0;
        @(posedge wclk);
        @(posedge rclk);
    endtask

    // Write via write port and update reference
    task automatic mem_write(input bit [A-1:0] addr, input bit [N-1:0] data);
        @(posedge wclk);
        wadr  = addr;
        wdata = data;
        wena  = 1'b1;
        @(posedge wclk);
        wena  = 1'b0;
        ref_mem[addr] = data;
    endtask

    // Read via read port (registered — result valid after posedge).
    // Drive the read controls a hair AFTER the posedge so the values are
    // stable well before the next edge, and explicitly sample rdata after
    // the DUT's NBA region has settled.
    task automatic mem_read(input bit [A-1:0] addr);
        @(posedge rclk);
        #1;
        radr = addr;
        rena = 1'b1;
        @(posedge rclk);
        #1;
        rena = 1'b0;
        @(posedge rclk);
        #1;
    endtask

    // Check data helper
    task automatic check_data(
        input string      context_msg,
        input bit [A-1:0] addr,
        input bit [N-1:0] actual,
        input bit [N-1:0] expected
    );
        if (actual === expected) begin
            pass_count++;
            $display("[TEST %0d][PASS] addr=0x%04x: got=0x%02x exp=0x%02x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] addr=0x%04x: got=0x%02x exp=0x%02x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
    endtask

    // u_scrub user-port helpers: drive 1 ns after a wclk edge, sampled on the next edge.
    task automatic scrub_user_write(input bit [SA-1:0] a, input bit [N-1:0] d);
        scrub_wadr = a; scrub_wdata = d; scrub_wena = 1'b1;
        @(posedge wclk); #1;
        scrub_wena = 1'b0;
    endtask

    task automatic scrub_user_read(input bit [SA-1:0] a);
        scrub_radr = a; scrub_rena = 1'b1;
        @(posedge wclk); #1;
        scrub_rena = 1'b0;
    endtask

    // Return 1 ns into the CHECK cycle in which u_scrub would write back a corrected `a`,
    // so stimulus applied next is sampled on that write-back edge.
    task automatic scrub_wait_writeback(input bit [SA-1:0] a);
        int guard;
        guard = 0;
        @(posedge wclk); #1;
        while (!(u_scrub.scrub_check_r && u_scrub.scrub_addr_r == a && u_scrub.scrub_sec) && guard < 1000) begin
            @(posedge wclk); #1;
            guard++;
        end
        if (guard >= 1000) begin
            fail_count++;
            $display("[TEST %0d][FAIL] scrubber never reached the write-back of addr %0d", test_number, a);
        end
    endtask

    // Check ecc status flags
    task automatic check_ecc(
        input string context_msg,
        input bit    actual_sec,
        input bit    expected_sec,
        input bit    actual_ded,
        input bit    expected_ded
    );
        if (actual_sec === expected_sec && actual_ded === expected_ded) begin
            pass_count++;
            $display("[TEST %0d][PASS] sec=%0b(exp %0b) ded=%0b(exp %0b) %s at %t",
                     test_number, actual_sec, expected_sec, actual_ded, expected_ded,
                     context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] sec=%0b(exp %0b) ded=%0b(exp %0b) %s at %t",
                     test_number, actual_sec, expected_sec, actual_ded, expected_ded,
                     context_msg, $realtime());
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns", 0);
        // VCD dumping disabled — with four DUTs and a 1024-entry mem inside the
        // default DUT, a depth-0 dumpvars OOMs vvp within the 10 ms watchdog.
        // Re-enable explicitly (and target a smaller scope) if you need waves.
        // $dumpfile("ecc_memory.vcd");
        // $dumpvars(1, ecc_memory_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();
        clear_ref_mem();
        apply_reset();

        //=================================================================================
        // TEST 1 — Basic write / read-back (no errors)
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Basic write / read-back (no errors)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            // Write a few known values
            a = A'(0); d = 8'hA5;
            mem_write(a, d);
            a = A'(1); d = 8'h5A;
            mem_write(a, d);
            a = A'(2); d = 8'hFF;
            mem_write(a, d);
            a = A'(3); d = 8'h00;
            mem_write(a, d);
            // Allow writes to propagate
            repeat (4) @(posedge rclk);
            // Read back
            for (int i = 0; i < 4; i++) begin
                a = A'(i);
                mem_read(a);
                check_data("(basic)", a, rdata, ref_mem[a]);
                check_ecc("(no error)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 2 — Reset clears read register
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Reset clears read register");
        begin
            // Read a known non-zero location
            mem_write(A'(0), N'('hA5));
            mem_read(A'(0));
            check_data("(before rrst)", A'(0), rdata, ref_mem[0]);
            // rrst clears the read register: rdata = 0 and the zero codeword decodes clean
            @(posedge rclk);
            #1;
            rrst = 1'b1;
            @(posedge rclk);
            #1;
            check_data("(rrst clears the read register)", A'(0), rdata, {N{1'b0}});
            check_ecc("(rrst)", sec, 1'b0, ded, 1'b0);
            // After rrst, rdata stays 0 until the next read
            rrst = 1'b0;
            repeat (3) @(posedge rclk);
            #1;
            check_data("(still clear after rrst, no read)", A'(0), rdata, {N{1'b0}});
            mem_read(A'(0));
            check_data("(read after rrst)", A'(0), rdata, ref_mem[0]);
        end

        //=================================================================================
        // TEST 3 — Sequential write / sequential read-back
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Sequential write / sequential read-back");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            for (int i = 0; i < 32; i++) begin
                a = A'(i + 10);
                d = N'(i * 7 + 3);
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            for (int i = 0; i < 32; i++) begin
                a = A'(i + 10);
                mem_read(a);
                check_data("(seq)", a, rdata, ref_mem[a]);
                check_ecc("(seq, no err)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 4 — Random write / full read-back sweep
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] Random write / full read-back sweep");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            for (int i = 0; i < 64; i++) begin
                a = A'($random());
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            for (int i = 0; i < D; i++) begin
                a = A'(i);
                mem_read(a);
                check_data("(rand)", a, rdata, ref_mem[a]);
                check_ecc("(rand, no err)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 5 — Single-bit error injection → sec=1, data corrected
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Single-bit error injection (SEC)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            // Write known values
            for (int i = 0; i < 8; i++) begin
                a = A'(i + 100);
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            // Inject single-bit errors by flipping one bit in the stored codeword
            for (int i = 0; i < 8; i++) begin
                a = A'(i + 100);
                // Flip bit position (i % C) in the stored codeword
                codeword = u_ECCMemory.mem[a];
                codeword[i % C] = ~codeword[i % C];
                // Force the corrupted codeword back into memory
                u_ECCMemory.mem[a] = codeword;
                // Read — should correct the error
                mem_read(a);
                check_data("(SEC corrected)", a, rdata, ref_mem[a]);
                check_ecc("(SEC flag)", sec, 1'b1, ded, 1'b0);
                // Restore the correct codeword for later tests
                // Re-write to fix memory
                mem_write(a, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 6 — Double-bit error injection → ded=1
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Double-bit error injection (DED)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            int bit0, bit1;
            // Write known values
            for (int i = 0; i < 4; i++) begin
                a = A'(i + 120);
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            // Inject double-bit errors
            for (int i = 0; i < 4; i++) begin
                a = A'(i + 120);
                codeword = u_ECCMemory.mem[a];
                // Flip two different bit positions
                bit0 = (i * 2) % C;
                bit1 = (i * 2 + 1) % C;
                codeword[bit0] = ~codeword[bit0];
                codeword[bit1] = ~codeword[bit1];
                u_ECCMemory.mem[a] = codeword;
                // Read — should detect uncorrectable error
                mem_read(a);
                check_ecc("(DED flag)", sec, 1'b0, ded, 1'b1);
                $display("[TEST %0d][INFO] DED: addr=0x%04x, flipped bits %0d and %0d at %t",
                         test_number, a, bit0, bit1, $realtime());
                // Restore
                mem_write(a, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 7 — Overall-parity-only flip → sec=1, data unaffected
        //=================================================================================
        test_number = 7;
        $display("\n[TEST 7] Overall-parity-only flip (SEC, no data impact)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            a = A'(130);
            d = 8'hAB;
            mem_write(a, d);
            repeat (4) @(posedge rclk);
            // Flip only the overall parity bit (position 0)
            codeword    = u_ECCMemory.mem[a];
            codeword[0] = ~codeword[0];
            u_ECCMemory.mem[a] = codeword;
            // Read — syndrome should be 0, overall parity mismatch → sec=1
            mem_read(a);
            check_data("(parity-only)", a, rdata, ref_mem[a]);
            check_ecc("(parity-only SEC)", sec, 1'b1, ded, 1'b0);
            // Restore
            mem_write(a, ref_mem[a]);
        end

        //=================================================================================
        // TEST 8 — Random stress test (no errors)
        //=================================================================================
        test_number = 8;
        $display("\n[TEST 8] Random stress test (%0d operations, no errors)", RAND_OPS);
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            bit         touched [0:D-1];   // tracks which addresses T8 actually wrote
            // Clear reference + touch-map. Don't clear the DUT memory: prior tests
            // wrote known values there and ref_mem only tracks what THIS test does,
            // so we verify exclusively the addresses T8 wrote.
            clear_ref_mem();
            for (int i = 0; i < D; i++) touched[i] = 1'b0;
            for (int i = 0; i < RAND_OPS; i++) begin
                a = A'($random());
                d = N'($random());
                mem_write(a, d);
                touched[a] = 1'b1;
            end
            repeat (4) @(posedge rclk);
            $display("[TEST 8] Verifying random-write addresses...");
            for (int i = 0; i < D; i++) begin
                if (touched[i]) begin
                    a = A'(i);
                    mem_read(a);
                    check_data("(stress)", a, rdata, ref_mem[a]);
                    check_ecc("(stress, no err)", sec, 1'b0, ded, 1'b0);
                end
            end
        end

        //=================================================================================
        // TEST 9 — Error injection via i_inject_mask (INJECT_PORT=1)
        //=================================================================================
        test_number = 9;
        $display("\n[TEST 9] Error injection via i_inject_mask (INJECT_PORT=1)");
        // Clear inject DUT and write a known value.
        inj_mask  = '0;
        inj_radr  = '0;
        inj_rena  = 1'b0;
        inj_wena  = 1'b0;
        inj_wdata = '0;
        @(posedge wclk);
        inj_radr  = A'(7);
        inj_wdata = N'(8'hA5);
        inj_wena  = 1'b1;
        @(posedge wclk);
        inj_wena  = 1'b0;
        // Read back with no injection — expect clean.
        @(posedge rclk);
        inj_rena = 1'b1;
        @(posedge rclk);
        inj_rena = 1'b0;
        @(posedge rclk);
        check_data("(inject mask=0)", A'(7), inj_rdata, N'(8'hA5));
        check_ecc("(inject mask=0)", inj_sec, 1'b0, inj_ded, 1'b0);
        // Now read again with a one-hot inject_mask — expect sec=1 and corrected data.
        inj_mask = (C'(1)) << 3;     // flip codeword bit 3 (a data position for N=8)
        @(posedge rclk);
        inj_rena = 1'b1;
        @(posedge rclk);
        inj_rena = 1'b0;
        @(posedge rclk);
        check_ecc("(inject one-hot)", inj_sec, 1'b1, inj_ded, 1'b0);
        check_data("(inject corrected)", A'(7), inj_rdata, N'(8'hA5));
        inj_mask = '0;

        //=================================================================================
        // TEST 10 — Latched ECC status outputs (SYNC_STATUS=1)
        //=================================================================================
        test_number = 10;
        $display("\n[TEST 10] Latched outputs (SYNC_STATUS=1) — verify same data still reachable");
        sync_radr  = '0;
        sync_rena  = 1'b0;
        sync_wena  = 1'b0;
        sync_wdata = '0;
        @(posedge wclk);
        sync_radr  = A'(11);
        sync_wdata = N'(8'h5A);
        sync_wena  = 1'b1;
        @(posedge wclk);
        sync_wena  = 1'b0;
        @(posedge rclk);
        sync_rena = 1'b1;
        @(posedge rclk);
        sync_rena = 1'b0;
        // SYNC_STATUS=1 adds one extra cycle of output latency — wait a full cycle longer
        // than the default DUT before sampling.
        @(posedge rclk);
        @(posedge rclk);
        check_data("(sync status)", A'(11), sync_rdata, N'(8'h5A));
        check_ecc("(sync status)", sync_sec, 1'b0, sync_ded, 1'b0);

        //=================================================================================
        // TEST 11 — Scrubber (SCRUB_ENABLE=1, single-clock): inject a single-bit error,
        // let the scrubber walk the small memory, verify the corruption is repaired.
        //=================================================================================
        test_number = 11;
        $display("\n[TEST 11] Scrubber single-bit refresh");
        scrub_wadr  = '0; scrub_wena = 1'b0; scrub_wdata = '0;
        scrub_radr  = '0; scrub_rena = 1'b0;
        scrub_wrst  = 1'b1; scrub_rrst = 1'b1;
        repeat (4) @(posedge wclk);
        scrub_wrst  = 1'b0; scrub_rrst = 1'b0;
        @(posedge wclk);
        // Seed mem[0] with a known value (clean encoding).
        scrub_wadr  = SA'(0);
        scrub_wdata = N'(8'hC3);
        scrub_wena  = 1'b1;
        @(posedge wclk);
        scrub_wena  = 1'b0;
        // Corrupt one data-position bit in mem[0] directly via hierarchical assign.
        @(posedge wclk);
        u_scrub.mem[0][3] = ~u_scrub.mem[0][3];
        @(posedge wclk);
        // Hold user idle so the scrubber runs free for many cycles.
        scrub_wena = 1'b0; scrub_rena = 1'b0;
        repeat (4 * SD * 4) @(posedge wclk);
        // Now read mem[0] through the user port — scrubber should have rewritten the
        // corrected codeword by now, so a fresh read returns clean data with sec=0.
        @(posedge wclk);
        scrub_radr  = SA'(0);
        scrub_rena  = 1'b1;
        @(posedge wclk);
        scrub_rena  = 1'b0;
        @(posedge wclk);
        check_data("(scrubbed)", SA'(0), scrub_rdata, N'(8'hC3));
        check_ecc("(scrubbed)", scrub_sec, 1'b0, scrub_ded, 1'b0);

        //=================================================================================
        // TEST 12 — Scrubber against user traffic (u_scrub, single clock). A user write in
        // the write-back cycle takes the port and the scrubber retries; a user write to the
        // word being scrubbed is not overwritten by the stale correction; user reads neither
        // disturb the scrubber nor see rdata change while the user is idle.
        //=================================================================================
        test_number = 12;
        $display("\n[TEST 12] Scrubber against user traffic");
        begin
            bit [N-1:0] sref [0:SD-1];
            int         nbad;

            @(posedge wclk); #1;
            for (int a = 0; a < SD; a++) begin
                sref[a] = N'(8'h30 + a);
                scrub_user_write(SA'(a), sref[a]);
            end

            // 12a: user write to another word in the write-back cycle
            u_scrub.mem[2][5] = ~u_scrub.mem[2][5];
            scrub_wait_writeback(SA'(2));
            scrub_wadr = SA'(1); scrub_wdata = N'(8'hA5); scrub_wena = 1'b1;
            #1;
            check_data("(12a write-back held off: {o_scrub_correct, o_scrub_busy})", A'(2),
                       N'({scrub_correct, scrub_busy}), N'(2'b01));
            @(posedge wclk); #1;
            scrub_wena = 1'b0;
            sref[1] = N'(8'hA5);
            check_data("(12a scrubber retries the same word)", A'(u_scrub.scrub_addr_r), A'(u_scrub.scrub_addr_r), A'(2));

            // 12b: user write to the word being scrubbed in the write-back cycle
            u_scrub.mem[3][6] = ~u_scrub.mem[3][6];
            scrub_wait_writeback(SA'(3));
            scrub_user_write(SA'(3), N'(8'h5C));
            sref[3] = N'(8'h5C);
            repeat (4 * SD * 4) @(posedge wclk);
            #1;
            for (int a = 0; a < SD; a++) begin
                scrub_user_read(SA'(a));
                check_data("(12a/12b after scrubbing)", A'(a), scrub_rdata, sref[a]);
                check_ecc("(12a/12b after scrubbing)", scrub_sec, 1'b0, scrub_ded, 1'b0);
            end

            // 12c: user reads every cycle while the scrubber repairs another word, then rdata
            // holds while the user is idle and the scrubber repairs a third
            u_scrub.mem[0][3] = ~u_scrub.mem[0][3];
            scrub_radr = SA'(3); scrub_rena = 1'b1;
            nbad = 0;
            repeat (4 * SD * 4) begin
                @(posedge wclk); #1;
                if (scrub_rdata !== sref[3] || scrub_sec !== 1'b0) nbad++;
            end
            scrub_rena = 1'b0;
            check_data("(12c reads during scrubbing: mismatches)", A'(3), N'(nbad), N'(0));
            u_scrub.mem[1][7] = ~u_scrub.mem[1][7];
            repeat (4 * SD * 4) @(posedge wclk);
            #1;
            check_data("(12c rdata holds while idle)", A'(3), scrub_rdata, sref[3]);
            for (int a = 0; a < SD; a++) begin
                scrub_user_read(SA'(a));
                check_data("(12c after scrubbing)", A'(a), scrub_rdata, sref[a]);
                check_ecc("(12c after scrubbing)", scrub_sec, 1'b0, scrub_ded, 1'b0);
            end
        end

        //=================================================================================
        // ecc_env configurations (Hamming split storage, Reed-Solomon, scrubber)
        //=================================================================================
        wait (env_done === 1'b1);
        #1;
        pass_count = pass_count + env_pass;
        fail_count = fail_count + env_fail;
        $display("\n[ecc_env] %0d PASS, %0d FAIL across 14 configurations", env_pass, env_fail);

        //=================================================================================
        // Final report
        //=================================================================================
        repeat (10) @(posedge wclk);
        $display("\n========================================================================");
        $display("  RESULTS: %0d passed, %0d failed", pass_count, fail_count);
        $display("========================================================================");
        if (fail_count == 0) begin
            $display("[TEST][PASS] All tests passed at %t", $realtime());
        end
        else begin
            $display("[TEST][FAIL] %0d checks failed at %t", fail_count, $realtime());
        end
        $finish();
    end

endmodule : ecc_memory_tb
