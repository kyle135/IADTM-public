//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wish_bone_interface_tb.sv
//  Module:      wish_bone_interface_tb
//  Description:
//      Self-checking bench for the Wishbone B4 protocol checker in `WishBone_if`.
//
//      wbif_env drives one WishBone_if (REPORT = 0) clock by clock. Legal traffic must
//      pass every rule, with the requests and responses counted exactly: stalls, wait
//      states, read data that changes while a read waits, combinational and registered
//      terminations, ERR_I and RTY_I ending a cycle, a new cycle tag after CYC_O falls,
//      and a reset in the middle of a cycle. Then each scenario breaks one rule and must
//      fail that rule the expected number of times, and no other rule. The top level runs
//      a pipelined and a standard env. R_KNOWN is not exercised: Verilator is two-state.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// One checker instance and its scenarios
//---------------------------------------------------------------------------------------
module wbif_env
#(  parameter int ID        = 0,
    parameter int PIPELINED = 1
)  (
    input  wire    clk_i,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam int  NR = 8;                     // WishBone_if R_COUNT
    localparam bit  P  = (PIPELINED != 0);

    reg rst_i = 1'b1;

    WishBone_if #(.D(32), .A(32), .PIPELINED(PIPELINED), .REPORT(0))
        u_wb (.clk_i(clk_i), .rst_i(rst_i));

    //-----------------------------------------------------------------------------------
    // Driver. beat() drives one clock of bus values after an edge; the checker samples
    // them at the next edge. TGC_O follows tgc. Each signal gets at most one <= per time
    // step (verilator#8346).
    //-----------------------------------------------------------------------------------
    logic [2:0] tgc = 3'd0;

    task automatic drive(input bit cyc, input bit stb, input bit we, input logic [31:0] adr,
                         input logic [31:0] dat, input logic [3:0] sel, input logic [2:0] tga,
                         input bit tgd, input bit ack, input bit err, input bit rty,
                         input bit stall);
        u_wb.cyc_o   <= cyc;
        u_wb.stb_o   <= stb;
        u_wb.we_o    <= we;
        u_wb.addr_o  <= adr;
        u_wb.dat_o   <= dat;
        u_wb.sel_o   <= sel;
        u_wb.lock_o  <= 1'b0;
        u_wb.tga_o   <= tga;
        u_wb.tgc_o   <= tgc;
        u_wb.tgd_o   <= tgd;
        u_wb.dat_i   <= ~adr;
        u_wb.tgd_i   <= 1'b0;
        u_wb.ack_i   <= ack;
        u_wb.err_i   <= err;
        u_wb.rty_i   <= rty;
        u_wb.stall_i <= stall;
    endtask

    task automatic beat(input bit cyc = 0, input bit stb = 0, input bit we = 0,
                        input logic [31:0] adr = '0, input logic [31:0] dat = '0,
                        input logic [3:0] sel = 4'hF, input logic [2:0] tga = 3'd0,
                        input bit tgd = 0, input bit ack = 0, input bit err = 0,
                        input bit rty = 0, input bit stall = 0);
        drive(cyc, stb, we, adr, dat, sel, tga, tgd, ack, err, rty, stall);
        @(posedge clk_i);
    endtask

    task automatic idle(input int n);
        repeat (n) beat();
    endtask

    //-----------------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------------
    string       rule_nm [NR] = '{"R_RESET", "R_STB", "R_TERM", "R_HOLD", "R_RSP",
                                  "R_CYC_END", "R_TGC", "R_KNOWN"};
    string       hold_nm [6]  = '{"ADR_O", "WE_O", "SEL_O", "TGA_O", "DAT_O", "TGD_O"};
    int unsigned base [NR];
    int unsigned base_req, base_rsp;

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s @%t", ID, lbl, $realtime);
        end
    endtask

    task automatic mark();
        for (int i = 0; i < NR; i++) base[i] = u_wb.n_fail[i];
        base_req = u_wb.n_req;
        base_rsp = u_wb.n_rsp;
    endtask

    // Since mark(): rule failed n times, rule2 n2 times, and no other rule failed
    // (rule < 0: none failed)
    task automatic expect_fail(input string lbl, input int rule, input int n,
                               input int rule2 = -1, input int n2 = 0);
        bit    ok;
        string got, want;
        ok  = 1'b1;
        got = "";
        for (int i = 0; i < NR; i++) begin
            int d;
            d = int'(u_wb.n_fail[i] - base[i]);
            if (d != ((i == rule) ? n : (i == rule2) ? n2 : 0)) ok = 1'b0;
            if (d != 0) got = {got, $sformatf(" %s x%0d", rule_nm[i], d)};
        end
        if (rule < 0) begin
            check($sformatf("%s: no rule fails (got:%s)", lbl, got), ok);
        end else begin
            want = $sformatf("%s fails %0d times", rule_nm[rule], n);
            if (rule2 >= 0) want = {want, $sformatf(", %s %0d times", rule_nm[rule2], n2)};
            check($sformatf("%s: %s, no other (got:%s)", lbl, want, got), ok);
        end
    endtask

    task automatic expect_count(input string lbl, input int req, input int rsp);
        check($sformatf("%s: %0d requests and %0d responses counted (got %0d, %0d)", lbl,
                        req, rsp, u_wb.n_req - base_req, u_wb.n_rsp - base_rsp),
              u_wb.n_req - base_req == req && u_wb.n_rsp - base_rsp == rsp);
    endtask

    //-----------------------------------------------------------------------------------
    // Legal traffic. Comments name the edge each beat is sampled at.
    //-----------------------------------------------------------------------------------
    task automatic legal_pipelined();
        // A read stalled for two clocks (its DAT_O may change), answered two clocks after
        // it is taken
        mark();
        beat(.cyc(1), .stb(1), .adr('h100), .dat(1), .stall(1));
        beat(.cyc(1), .stb(1), .adr('h100), .dat(2), .stall(1));
        beat(.cyc(1), .stb(1), .adr('h100), .dat(3));                       // taken
        beat(.cyc(1));
        beat(.cyc(1), .ack(1));
        idle(2);
        expect_fail("stalled read", -1, 0);
        expect_count("stalled read", 1, 1);

        // Three writes in one cycle: the first answered in the clock it is taken, the
        // second stalled once, the third taken with the second's ACK_I
        mark();
        beat(.cyc(1), .stb(1), .we(1), .adr('h200), .dat('hA0), .ack(1));
        beat(.cyc(1), .stb(1), .we(1), .adr('h204), .dat('hA1), .stall(1));
        beat(.cyc(1), .stb(1), .we(1), .adr('h204), .dat('hA1));
        beat(.cyc(1), .stb(1), .we(1), .adr('h208), .dat('hA2), .ack(1));
        beat(.cyc(1), .ack(1));
        idle(2);
        expect_fail("pipelined writes", -1, 0);
        expect_count("pipelined writes", 3, 3);

        // ERR_I answers the oldest of two requests in flight while a third is stalled;
        // the cycle ends, the stalled request is withdrawn and the younger one dropped
        mark();
        beat(.cyc(1), .stb(1), .adr('h300));
        beat(.cyc(1), .stb(1), .adr('h304));
        beat(.cyc(1), .stb(1), .adr('h308), .stall(1), .err(1));
        idle(2);
        expect_fail("ERR_I ends the cycle", -1, 0);
        expect_count("ERR_I ends the cycle", 2, 1);

        // RTY_I answers a request in flight in the clock a new one is offered with
        // STALL_I low: the cycle ends, so the new one is not taken
        mark();
        beat(.cyc(1), .stb(1), .adr('h310));
        beat(.cyc(1), .stb(1), .adr('h314), .rty(1));
        idle(2);
        expect_fail("RTY_I as a new request is offered", -1, 0);
        expect_count("RTY_I as a new request is offered", 1, 1);

        // RTY_I in the clock its request is taken; the next cycle has a new TGC_O
        mark();
        tgc = 3'd5;
        beat(.cyc(1), .stb(1), .adr('h400), .rty(1));
        tgc = 3'd6;
        beat();
        beat(.cyc(1), .stb(1), .adr('h400), .ack(1));
        tgc = 3'd0;
        idle(2);
        expect_fail("RTY_I, then a new cycle tag", -1, 0);
        expect_count("RTY_I, then a new cycle tag", 2, 2);

        // RST_I in a cycle: CYC_O may still be high in the first reset clock
        mark();
        beat(.cyc(1), .stb(1), .adr('h500));
        rst_i <= 1'b1;
        beat(.cyc(1));
        beat();
        rst_i <= 1'b0;
        idle(2);
        expect_fail("reset in a cycle", -1, 0);
        expect_count("reset in a cycle", 1, 0);
    endtask

    task automatic legal_standard();
        // A write with two wait states: STB_O held, unchanged, until ACK_I
        mark();
        beat(.cyc(1), .stb(1), .we(1), .adr('h100), .dat('hA0));
        beat(.cyc(1), .stb(1), .we(1), .adr('h100), .dat('hA0));
        beat(.cyc(1), .stb(1), .we(1), .adr('h100), .dat('hA0), .ack(1));
        idle(2);
        expect_fail("write with wait states", -1, 0);
        expect_count("write with wait states", 1, 1);

        // A block of two reads: the first answered at once, a master wait state, then a
        // read that waits a clock (its DAT_O may change)
        mark();
        beat(.cyc(1), .stb(1), .adr('h200), .dat(1), .ack(1));
        beat(.cyc(1));
        beat(.cyc(1), .stb(1), .adr('h204), .dat(2));
        beat(.cyc(1), .stb(1), .adr('h204), .dat(3), .ack(1));
        idle(2);
        expect_fail("block read", -1, 0);
        expect_count("block read", 2, 2);

        // ERR_I, then RTY_I, then a new cycle with a new TGC_O
        mark();
        tgc = 3'd5;
        beat(.cyc(1), .stb(1), .adr('h300), .err(1));
        beat(.cyc(1), .stb(1), .adr('h300), .rty(1));
        tgc = 3'd6;
        beat();
        beat(.cyc(1), .stb(1), .adr('h300), .ack(1));
        tgc = 3'd0;
        idle(2);
        expect_fail("ERR_I and RTY_I", -1, 0);
        expect_count("ERR_I and RTY_I", 3, 3);

        // RST_I in a transfer: STB_O and CYC_O may still be high in the first reset clock
        mark();
        beat(.cyc(1), .stb(1), .adr('h400));
        rst_i <= 1'b1;
        beat(.cyc(1), .stb(1), .adr('h400));
        beat();
        rst_i <= 1'b0;
        idle(2);
        expect_fail("reset in a transfer", -1, 0);
        expect_count("reset in a transfer", 0, 0);
    endtask

    //-----------------------------------------------------------------------------------
    // One broken rule per scenario
    //-----------------------------------------------------------------------------------
    task automatic violations();
        // R_RESET: CYC_O, then STB_O alone, still high in the clock after RST_I. The reset
        // drops the request in flight, so R_CYC_END does not fail when CYC_O falls.
        mark();
        beat(.cyc(1), .stb(1), .adr('h1F0));
        rst_i <= 1'b1;
        beat(.cyc(1));
        beat(.cyc(1));                                                      // fails
        rst_i <= 1'b0;
        idle(2);
        expect_fail("CYC_O held through reset", u_wb.R_RESET, 1);

        mark();
        rst_i <= 1'b1;
        beat();
        beat(.stb(1));                                                      // fails
        rst_i <= 1'b0;
        idle(2);
        expect_fail("STB_O raised in reset", u_wb.R_RESET, 1);

        // R_STB: STB_O without CYC_O
        mark();
        beat(.stb(1), .adr('h100));                                         // fails
        idle(2);
        expect_fail("STB_O without CYC_O", u_wb.R_STB, 1);

        // R_TERM: ACK_I and ERR_I together, for a request taken in that clock
        mark();
        beat(.cyc(1), .stb(1), .adr('h200), .ack(1), .err(1));              // fails
        idle(2);
        expect_fail("ACK_I with ERR_I", u_wb.R_TERM, 1);

        mark();
        beat(.cyc(1), .stb(1), .adr('h204), .err(1), .rty(1));              // fails
        idle(2);
        expect_fail("ERR_I with RTY_I", u_wb.R_TERM, 1);

        // R_HOLD: each field of a waiting write changes in turn, then STB_O goes, before
        // the slave takes the request
        for (int f = 0; f < 6; f++) begin
            mark();
            beat(.cyc(1), .stb(1), .we(1), .adr('h300), .dat('hD0), .stall(P));
            beat(.cyc(1), .stb(1), .we(f != 1), .adr((f == 0) ? 'h304 : 'h300),
                 .sel((f == 2) ? 4'h3 : 4'hF), .tga((f == 3) ? 3'd1 : 3'd0),
                 .dat((f == 4) ? 'hD1 : 'hD0), .tgd(f == 5), .ack(!P));      // fails
            if (P) beat(.cyc(1), .ack(1));
            idle(2);
            expect_fail({hold_nm[f], " changed while waiting"}, u_wb.R_HOLD, 1);
        end

        mark();
        beat(.cyc(1), .stb(1), .adr('h310), .stall(P));
        beat(.cyc(1), .adr('h310));                                         // fails
        idle(2);
        expect_fail("STB_O withdrawn while waiting", u_wb.R_HOLD, 1);

        // R_RSP: a termination with nothing to answer
        mark();
        beat(.cyc(1), .ack(1));                                             // fails
        idle(2);
        expect_fail(P ? "ACK_I with nothing in flight" : "ACK_I with STB_O low",
                    u_wb.R_RSP, 1);

        mark();
        beat(.rty(1));                                                      // fails
        idle(2);
        expect_fail("RTY_I outside a cycle", u_wb.R_RSP, 1);

        mark();
        if (P) begin
            beat(.cyc(1), .stb(1), .adr('h400));
            beat(.cyc(1), .ack(1));
        end else begin
            beat(.cyc(1), .stb(1), .adr('h400), .ack(1));
        end
        beat(.cyc(1), .ack(1));                                             // fails
        idle(2);
        expect_fail("second ACK_I for one request", u_wb.R_RSP, 1);

        // ACK_I with CYC_O low: pipelined, in the clock CYC_O falls with the request still
        // in flight (R_CYC_END fails too); standard, to a strobe without CYC_O (R_STB
        // fails too)
        mark();
        if (P) beat(.cyc(1), .stb(1), .adr('h404));
        beat(.stb(!P), .adr('h404), .ack(1));                               // fails
        idle(2);
        expect_fail("ACK_I with CYC_O low", u_wb.R_RSP, 1,
                    P ? u_wb.R_CYC_END : u_wb.R_STB, 1);

        // R_CYC_END (pipelined): CYC_O falls with a request unanswered
        if (P) begin
            mark();
            beat(.cyc(1), .stb(1), .adr('h500));
            beat(.cyc(1), .stb(1), .adr('h504), .ack(1));
            beat();                                                         // fails
            idle(2);
            expect_fail("CYC_O fell with a request in flight", u_wb.R_CYC_END, 1);
        end

        // R_TGC: TGC_O changes inside a cycle
        mark();
        tgc = 3'd1;
        beat(.cyc(1));
        tgc = 3'd2;
        beat(.cyc(1));                                                      // fails
        tgc = 3'd0;
        idle(2);
        expect_fail("TGC_O changed inside a cycle", u_wb.R_TGC, 1);
    endtask

    //-----------------------------------------------------------------------------------
    // Run when started
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        done       = 1'b0;
        pass_count = 0;
        fail_count = 0;
        drive(0, 0, 0, '0, '0, 4'hF, 3'd0, 0, 0, 0, 0, 0);
        wait (go);
        @(posedge clk_i);
        if (u_wb.R_COUNT != NR) $fatal(1, "WishBone_if has %0d rules, the bench %0d", u_wb.R_COUNT, NR);
        idle(3);
        rst_i <= 1'b0;
        idle(2);
        if (P) legal_pipelined();
        else   legal_standard();
        violations();
        check("no X or Z (R_KNOWN) in a two-state run", u_wb.n_fail[u_wb.R_KNOWN] == 0);
        $display("[env%0d] PIPELINED=%0d: %0d passed, %0d failed", ID, PIPELINED,
                 pass_count, fail_count);
        done = 1'b1;
    end : RUN

endmodule : wbif_env

//---------------------------------------------------------------------------------------
// Top level: the pipelined env, then the standard one
//---------------------------------------------------------------------------------------
module wish_bone_interface_tb;

    bit clk_i = 1'b0;
    initial forever #5ns clk_i = ~clk_i;

    reg     go0 = 0, go1 = 0;
    wire    dn0, dn1;
    integer p0, p1;
    integer f0, f1;

    wbif_env #(.ID(0), .PIPELINED(1))
        e0 (.clk_i(clk_i), .go(go0), .done(dn0), .pass_count(p0), .fail_count(f0));
    wbif_env #(.ID(1), .PIPELINED(0))
        e1 (.clk_i(clk_i), .go(go1), .done(dn1), .pass_count(p1), .fail_count(f1));

    initial begin : TIMEOUT
        #1ms;
        $display("[TIMEOUT] @%t", $realtime);
        $display("[wish_bone_interface_tb] SIMULATION FAIL");
        $finish;
    end : TIMEOUT

    initial begin : MAIN
        integer pass_total, fail_total;
        $timeformat(-9, 3, " ns", 12);
        go0 = 1;  wait (dn0);
        go1 = 1;  wait (dn1);
        pass_total = p0 + p1;
        fail_total = f0 + f1;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_total, fail_total);
        if (fail_total == 0) $display("[wish_bone_interface_tb] SIMULATION PASS");
        else                 $display("[wish_bone_interface_tb] SIMULATION FAIL");
        $finish;
    end : MAIN

endmodule : wish_bone_interface_tb
`default_nettype wire
