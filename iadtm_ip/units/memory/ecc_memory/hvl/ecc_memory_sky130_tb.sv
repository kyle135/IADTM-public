//-------------------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
// Company Name:    It's All Digital To Me
// Author:          Kyle D. Gilsdorf
//
// Module:          ecc_memory_sky130_tb
// Description:     ecc_memory on the Sky130 hard-macro path (`SKY130_SRAM`, N = 8, D = 1024),
//                  with the OpenRAM behavioural model of sky130_sram_1kbyte_1rw1r_8x1024_8
//                  (hvl/sky130_sram/) in place of the black box (VER-044). Three DUTs on
//                  independent clocks (wclk 10 ns, rclk 14 ns): u_scrub with SCRUB_ENABLE = 1,
//                  u_plain with the default options and u_sync with SYNC_STATUS = 1, as the
//                  LibreLane build has it. Faults are placed in the macros' own
//                  arrays. Run with `make verilator_sky130`.
//
// Test Plan (u_scrub unless noted):
//   S1 — the DUTs map onto two macro instances each (the generate branch is taken)
//   S2 — fill all 1024 words, read back: data exact, sec = ded = 0; padding bits 15:13 are 0
//   S3 — rdata holds while rena is low; rrst clears it until the next read
//   S4 — idle scrubbing: single-bit faults in 64 words (both macros, all 13 codeword bits) are
//        written back, the stored codewords match the clean ones bit for bit, o_scrub_correct
//        pulses once per fault; a double-bit fault is left alone and reads ded = 1
//   S5 — random user writes, reads and new faults while the scrubber runs: every read returns
//        the written data without ded, user writes pre-empt write-backs, and once idle every
//        fault is repaired and every stored codeword is clean
//   S6 — u_plain: fill, read back, a single-bit fault reads sec = 1, a double-bit one ded = 1
//   S7 — u_sync: a read every clock, over words with no, one and two faults: rdata, sec and ded
//        come one rclk after u_plain's, hold while rena is low, and rrst clears them
//
//-------------------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ecc_memory_sky130_tb;

    localparam int N  = 8;
    localparam int D  = 1024;
    localparam int A  = 10;
    localparam int C  = 13;
    localparam int NF = 64;                           // single-bit faults in S4

    //-----------------------------------------------------------------------------
    // Clocks and DUT signals
    //-----------------------------------------------------------------------------
    reg wclk = 1'b0;
    reg rclk = 1'b0;
    always #5 wclk = ~wclk;
    always #7 rclk = ~rclk;

    reg          wrst, rrst;
    reg  [A-1:0] wadr, radr;
    reg          wena, rena;
    reg  [N-1:0] wdata;

    wire [N-1:0] s_rdata, p_rdata;
    wire         s_sec, s_ded, p_sec, p_ded;
    wire         s_busy, s_correct;
    wire [A-1:0] s_saddr;
    wire         p_busy_unused, p_correct_unused;
    wire [A-1:0] p_saddr_unused;

    ecc_memory #(.N(N), .D(D), .SCRUB_ENABLE(1)) u_scrub (
        .wclk(wclk), .wrst(wrst), .wadr(wadr), .wena(wena), .wdata(wdata),
        .rclk(rclk), .rrst(rrst), .radr(radr), .rena(rena), .rdata(s_rdata),
        .sec(s_sec), .ded(s_ded), .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(s_busy), .o_scrub_addr(s_saddr), .o_scrub_correct(s_correct)
    );

    ecc_memory #(.N(N), .D(D)) u_plain (
        .wclk(wclk), .wrst(wrst), .wadr(wadr), .wena(wena), .wdata(wdata),
        .rclk(rclk), .rrst(rrst), .radr(radr), .rena(rena), .rdata(p_rdata),
        .sec(p_sec), .ded(p_ded), .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(p_busy_unused), .o_scrub_addr(p_saddr_unused),
        .o_scrub_correct(p_correct_unused)
    );

    wire [N-1:0] y_rdata;
    wire         y_sec, y_ded;
    wire         y_busy_unused, y_correct_unused;
    wire [A-1:0] y_saddr_unused;

    ecc_memory #(.N(N), .D(D), .SYNC_STATUS(1)) u_sync (
        .wclk(wclk), .wrst(wrst), .wadr(wadr), .wena(wena), .wdata(wdata),
        .rclk(rclk), .rrst(rrst), .radr(radr), .rena(rena), .rdata(y_rdata),
        .sec(y_sec), .ded(y_ded), .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(y_busy_unused), .o_scrub_addr(y_saddr_unused),
        .o_scrub_correct(y_correct_unused)
    );

    //-----------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;
    reg [N-1:0]  refm  [0:D-1];
    reg [15:0]   clean [0:D-1];                      // stored macro words of the clean codewords
    bit          pend  [0:D-1];                      // u_scrub word holds a correctable fault
    int          corr_count    = 0;
    int          preempt_count = 0;
    reg [31:0]   seed = 32'h5EED_0044;

    always @(posedge wclk) begin
        if (s_correct) corr_count++;
        if (u_scrub.scrub_check_r && u_scrub.scrub_sec && wena && !wrst) preempt_count++;
    end

    task automatic check(input bit ok, input string tag, input string msg);
        if (ok) pass_count++;
        else begin
            fail_count++;
            if (fail_count <= 20) $display("[%s][FAIL] %s @%0t", tag, msg, $realtime);
        end
    endtask

    function automatic [31:0] rnd();
        seed = seed ^ (seed << 13);
        seed = seed ^ (seed >> 17);
        seed = seed ^ (seed << 5);
        return seed;
    endfunction

    //-----------------------------------------------------------------------------
    // Access to the macros' arrays (bit b of the codeword is in slice b / 8)
    //-----------------------------------------------------------------------------
    function automatic [15:0] s_word(input int a);
        return {u_scrub.gen_sky130_sram.gen_slice[1].ram.mem[a],
                u_scrub.gen_sky130_sram.gen_slice[0].ram.mem[a]};
    endfunction

    function automatic [15:0] p_word(input int a);
        return {u_plain.gen_sky130_sram.gen_slice[1].ram.mem[a],
                u_plain.gen_sky130_sram.gen_slice[0].ram.mem[a]};
    endfunction

    task automatic s_flip(input int a, input int b);
        if (b < 8) u_scrub.gen_sky130_sram.gen_slice[0].ram.mem[a][b]     = ~u_scrub.gen_sky130_sram.gen_slice[0].ram.mem[a][b];
        else       u_scrub.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8] = ~u_scrub.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8];
    endtask

    task automatic p_flip(input int a, input int b);
        if (b < 8) u_plain.gen_sky130_sram.gen_slice[0].ram.mem[a][b]     = ~u_plain.gen_sky130_sram.gen_slice[0].ram.mem[a][b];
        else       u_plain.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8] = ~u_plain.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8];
    endtask

    task automatic y_flip(input int a, input int b);
        if (b < 8) u_sync.gen_sky130_sram.gen_slice[0].ram.mem[a][b]     = ~u_sync.gen_sky130_sram.gen_slice[0].ram.mem[a][b];
        else       u_sync.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8] = ~u_sync.gen_sky130_sram.gen_slice[1].ram.mem[a][b - 8];
    endtask

    //-----------------------------------------------------------------------------
    // User port. Inputs change 1 ns after a clock edge. The macro writes on the falling
    // edge after the write's rising edge, so wr() returns after that falling edge.
    // A read's data is valid DELAY (3 ns) after the falling edge of its rclk cycle;
    // rd() returns 1 ns before the next rising edge.
    //-----------------------------------------------------------------------------
    task automatic wr(input int a, input bit [N-1:0] d);
        @(posedge wclk); #1;
        wadr = a[A-1:0]; wdata = d; wena = 1'b1;
        @(posedge wclk); #1;
        wena = 1'b0;
        @(negedge wclk); #1;
        refm[a] = d;
    endtask

    task automatic rd(input int a);
        @(posedge rclk); #1;
        radr = a[A-1:0]; rena = 1'b1;
        @(posedge rclk); #1;
        rena = 1'b0;
        #12;                                          // 1 ns before the next rclk edge
    endtask

    //-----------------------------------------------------------------------------
    // Main
    //-----------------------------------------------------------------------------
    initial begin
        int a, b, b2, i, nfault;
        bit ok;
        reg [31:0] r;

        wrst = 1'b1; rrst = 1'b1; wena = 1'b0; rena = 1'b0;
        wadr = '0; radr = '0; wdata = '0;
        repeat (4) @(posedge wclk);
        repeat (2) @(posedge rclk);
        #1; wrst = 1'b0; rrst = 1'b0;

        //--- S1 ---------------------------------------------------------------------
        check($bits(u_scrub.gen_sky130_sram.macro_rdat) == 16 &&
              $bits(u_plain.gen_sky130_sram.macro_rdat) == 16, "S1", "macro path not elaborated");

        //--- S2 ---------------------------------------------------------------------
        for (a = 0; a < D; a++) begin
            r = rnd();
            wr(a, r[N-1:0]);
        end
        repeat (4) @(posedge wclk);
        for (a = 0; a < D; a++) begin
            clean[a] = s_word(a);
            check(clean[a][15:13] == 3'b000, "S2", $sformatf("padding of %0d is %b", a, clean[a][15:13]));
            check(p_word(a) == clean[a], "S2", $sformatf("u_plain stores %h at %0d, u_scrub %h", p_word(a), a, clean[a]));
        end
        for (a = 0; a < D; a++) begin
            rd(a);
            check(s_rdata == refm[a] && !s_sec && !s_ded, "S2",
                  $sformatf("u_scrub read %0d: rdata=%h exp %h sec=%b ded=%b", a, s_rdata, refm[a], s_sec, s_ded));
        end
        check(corr_count == 0, "S2", $sformatf("%0d write-backs on clean data", corr_count));

        //--- S3 ---------------------------------------------------------------------
        rd(77);
        check(s_rdata == refm[77], "S3", "read of 77");
        repeat (5) begin
            @(posedge rclk); #13;
            check(s_rdata == refm[77] && !s_ded, "S3",
                  $sformatf("rdata did not hold with rena low: %h exp %h", s_rdata, refm[77]));
        end
        @(posedge rclk); #1; rrst = 1'b1;
        @(posedge rclk); #1; rrst = 1'b0;
        @(posedge rclk); #13;
        check(s_rdata == '0 && !s_sec && !s_ded, "S3",
              $sformatf("after rrst: rdata=%h sec=%b ded=%b", s_rdata, s_sec, s_ded));
        rd(78);
        check(s_rdata == refm[78], "S3", "read after rrst");

        //--- S4 ---------------------------------------------------------------------
        for (a = 0; a < D; a++) pend[a] = 1'b0;
        corr_count = 0;
        nfault     = 0;
        for (i = 0; i < NF; i++) begin
            r = rnd();
            a = (i * 16 + r[3:0]) % (D - 1);          // spread over the array, never D - 1
            b = i % C;                                // every codeword bit, both macros
            if (!pend[a]) begin
                s_flip(a, b);
                pend[a] = 1'b1;
                nfault++;
            end
        end
        s_flip(D - 1, 2); s_flip(D - 1, 11);          // uncorrectable, both macros
        repeat (3 * 2 * D) @(posedge wclk);
        @(negedge wclk); #1;
        check(corr_count == nfault, "S4", $sformatf("%0d write-backs, expected %0d", corr_count, nfault));
        ok = 1'b1;
        for (a = 0; a < D - 1; a++)
            if (s_word(a) != clean[a]) begin
                ok = 1'b0;
                if (fail_count < 20) $display("[S4] word %0d stored %h, clean %h", a, s_word(a), clean[a]);
            end
        check(ok, "S4", "stored codewords not clean after scrubbing");
        check(s_word(D - 1) == (clean[D - 1] ^ 16'h0804), "S4", "uncorrectable word was written");
        for (a = 0; a < D; a++) pend[a] = 1'b0;
        rd(D - 1);
        check(s_ded && !s_sec, "S4", $sformatf("double fault read sec=%b ded=%b", s_sec, s_ded));
        wr(D - 1, refm[D - 1]);                       // rewrite it clean
        clean[D - 1] = s_word(D - 1);

        //--- S5 ---------------------------------------------------------------------
        preempt_count = 0;
        corr_count    = 0;
        nfault        = 0;
        for (i = 0; i < 6000; i++) begin
            r = rnd();
            a = r[17:8] % 32;                         // a small window, so traffic meets faults
            case (r[1:0])
                2'd0: if (!pend[a]) begin
                    @(negedge wclk); #1;
                    s_flip(a, r[23:20] % C);
                    pend[a] = 1'b1;
                    nfault++;
                end
                2'd1: begin
                    wr(a, r[31:24]);
                    pend[a] = 1'b0;
                    clean[a] = s_word(a);
                end
                2'd2: begin
                    rd(a);
                    check(s_rdata == refm[a] && !s_ded, "S5",
                          $sformatf("read of %0d: rdata=%h exp %h ded=%b", a, s_rdata, refm[a], s_ded));
                end
                default: repeat (r[5:4]) @(posedge wclk);
            endcase
        end
        repeat (3 * 2 * D) @(posedge wclk);
        @(negedge wclk); #1;
        ok = 1'b1;
        for (a = 0; a < D; a++)
            if (s_word(a) != clean[a]) begin
                ok = 1'b0;
                if (fail_count < 20) $display("[S5] word %0d stored %h, clean %h", a, s_word(a), clean[a]);
            end
        check(ok, "S5", "stored codewords not clean once idle");
        for (a = 0; a < 32; a++) begin
            rd(a);
            check(s_rdata == refm[a] && !s_sec && !s_ded, "S5",
                  $sformatf("final read of %0d: rdata=%h exp %h sec=%b ded=%b", a, s_rdata, refm[a], s_sec, s_ded));
        end
        check(preempt_count > 0, "S5", "no user write pre-empted a write-back");
        check(corr_count > 0 && corr_count <= nfault, "S5",
              $sformatf("%0d write-backs for %0d faults", corr_count, nfault));
        $display("[S5] %0d faults, %0d write-backs, %0d pre-empted", nfault, corr_count, preempt_count);

        //--- S6 ---------------------------------------------------------------------
        for (a = 0; a < 16; a++) begin
            rd(a);
            check(p_rdata == refm[a] && !p_sec && !p_ded, "S6",
                  $sformatf("u_plain read %0d: rdata=%h exp %h", a, p_rdata, refm[a]));
        end
        p_flip(5, 9);
        rd(5);
        check(p_rdata == refm[5] && p_sec && !p_ded, "S6",
              $sformatf("single fault: rdata=%h exp %h sec=%b ded=%b", p_rdata, refm[5], p_sec, p_ded));
        p_flip(6, 0); p_flip(6, 12);
        rd(6);
        check(p_ded && !p_sec, "S6", $sformatf("double fault: sec=%b ded=%b", p_sec, p_ded));

        //--- S7 ---------------------------------------------------------------------
        for (a = 0; a < 64; a++) begin                // word a: a % 3 faults
            wr(a, refm[a] ^ 8'h5A);
            if (a % 3 >= 1) y_flip(a, a % C);
            if (a % 3 == 2) y_flip(a, (a + 5) % C);
        end
        repeat (4) @(posedge wclk);
        @(posedge rclk); #1; rena = 1'b1; radr = '0;
        for (i = 1; i < 260; i++) begin
            @(posedge rclk); #1;                      // edge i takes the address of read i - 1
            radr = A'(i % 64);
            #12;                                      // 1 ns before edge i + 1, when the macro shows read i - 1
            if (i >= 2) begin                         // edge i registered the result of read i - 2
                a = (i - 2) % 64;
                check(y_sec == (a % 3 == 1) && y_ded == (a % 3 == 2) && (a % 3 == 2 || y_rdata == refm[a]), "S7",
                      $sformatf("word %0d: rdata=%h exp %h sec=%b ded=%b", a, y_rdata, refm[a], y_sec, y_ded));
            end
        end
        rena = 1'b0;                                  // the last read taken was word 258 % 64 = 2
        rd(4);
        check(y_ded, "S7", "word 2 not at the output just before the next edge");
        repeat (4) begin
            @(posedge rclk); #13;
            check(y_rdata == refm[4] && y_sec && !y_ded, "S7",
                  $sformatf("does not hold with rena low: rdata=%h exp %h sec=%b", y_rdata, refm[4], y_sec));
        end
        rrst = 1'b1;
        @(posedge rclk); #1; rrst = 1'b0;
        check(y_rdata == '0 && !y_sec && !y_ded, "S7", "rrst does not clear the registered outputs");
        @(posedge rclk); #1;
        check(y_rdata == '0 && !y_sec && !y_ded, "S7", "old data back after rrst");

        //--- Summary ----------------------------------------------------------------
        $display("[TEST] PASS: %0d  FAIL: %0d", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST][PASS] All tests passed at %t", $realtime());
        else                 $display("[TEST][FAIL] %0d checks failed", fail_count);
        $finish;
    end

    initial begin
        #50ms;
        $display("[TEST][TIMEOUT]");
        $finish;
    end

endmodule : ecc_memory_sky130_tb
`default_nettype wire
