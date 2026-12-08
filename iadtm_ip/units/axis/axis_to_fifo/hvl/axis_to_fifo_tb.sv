//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axis_to_fifo_tb.sv
// Module:      axis_to_fifo_tb
// Description: Self-checking testbench for axis_to_fifo. `a2f_env` pairs one parameter set
//              with a random AXI-Stream source and a FIFO model whose registered full flag
//              rises one clock after the write that fills it; every beat the source
//              hands over is matched against what reaches the FIFO write port (data,
//              TLAST, TKEEP, TID), in order and exactly once.
//
// Configurations (run in turn):
//   env0: defaults, no sidebands          env1: TLAST + TKEEP + TID (IDW = 4)
//   env2: TLAST only                      env3: TKEEP + TID (IDW = 8)
//
// Tests (per configuration):
//   T1: Single beat.
//   T2: Burst of 8 beats in order.
//   T3: FIFO full - tready drops once the holding register is occupied, nothing is lost
//       and the stalled words arrive in order when the FIFO drains.
//   T4: Beat after the FIFO drains.
//   T5: Random streams (2000 beats x 4 valid/drain mixes), registered full flag.
//   T6: Full-rate stream into a never-full FIFO - no tready stall.
//   T7: Reset with a word held - the word is discarded and the next stream is exact.
//   Sideband alignment and constant disabled sidebands are checked by every comparison.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module a2f_env
#(  parameter integer ID         = 0,
    parameter integer USE_TLAST  = 0,
    parameter integer USE_TKEEP  = 0,
    parameter integer USE_TID    = 0,
    parameter integer IDW        = 1,
    parameter integer FIFO_DEPTH = 3
)  (
    input  wire    clk,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam integer AXD = 64;
    localparam integer KW  = AXD / 8;
    localparam integer BW  = AXD + 1 + KW + IDW;      // {id, keep, last, data}

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    reg              rst_n  = 1'b0;
    reg              tvalid = 1'b0;
    reg  [AXD-1:0]   tdata  = '0;
    reg              tlast  = 1'b0;
    reg  [KW-1:0]    tkeep  = '0;
    reg  [IDW-1:0]   tid    = '0;
    wire             tready;
    wire [AXD-1:0]   wdata;
    wire             wlast;
    wire [KW-1:0]    wkeep;
    wire [IDW-1:0]   wid;
    wire             wena;
    reg              full   = 1'b0;

    axis_to_fifo
    #(  .AXD(AXD), .USE_TLAST(USE_TLAST), .USE_TKEEP(USE_TKEEP), .USE_TID(USE_TID), .IDW(IDW))
    u_dut
    (   .axis_clk   ( clk    ),
        .axis_rst_n ( rst_n  ),
        .axis_tready( tready ),
        .axis_tvalid( tvalid ),
        .axis_tdata ( tdata  ),
        .axis_tlast ( tlast  ),
        .axis_tkeep ( tkeep  ),
        .axis_tid   ( tid    ),
        .fifo_wdata ( wdata  ),
        .fifo_wlast ( wlast  ),
        .fifo_wkeep ( wkeep  ),
        .fifo_wid   ( wid    ),
        .fifo_wena  ( wena   ),
        .fifo_full  ( full   ));

    //-----------------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------------
    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s @%t", ID, lbl, $realtime);
        end
    endtask

    // Beat as the FIFO side must see it: a disabled sideband reads as its constant
    function automatic [BW-1:0] norm(input [BW-1:0] raw);
        reg [AXD-1:0] d;  reg l;  reg [KW-1:0] k;  reg [IDW-1:0] i;
        begin
            d = raw[AXD-1:0];
            l = (USE_TLAST != 0) ? raw[AXD]          : 1'b0;
            k = (USE_TKEEP != 0) ? raw[AXD+1 +: KW]  : {KW{1'b1}};
            i = (USE_TID   != 0) ? raw[AXD+1+KW +: IDW] : {IDW{1'b0}};
            norm = {i, k, l, d};
        end
    endfunction

    reg  [BW-1:0] expq [$];
    integer       src_left;        // beats still to present
    integer       valid_pct;       // chance a beat is presented in a free slot
    integer       rd_pct;          // chance the FIFO model drains one word per clock
    integer       fcount;          // FIFO model occupancy
    integer       sent_cnt, got_cnt, bad_data, bad_extra, bad_full, stall_cyc;
    reg  [BW-1:0] ex_beat;
    reg  [BW-1:0] raw_beat;
    reg  [BW-1:0] got_beat;

    task automatic clear_counts();
        sent_cnt = 0;  got_cnt = 0;  bad_data = 0;  bad_extra = 0;  bad_full = 0;  stall_cyc = 0;
    endtask

    always @(posedge clk) begin : MODEL
        if (!rst_n) begin
            tvalid <= 1'b0;
            fcount  = 0;
            full   <= 1'b0;
        end else begin
            // FIFO write side
            if (wena) begin
                if (full) begin
                    bad_full = bad_full + 1;
                end else begin
                    got_beat = {wid, wkeep, wlast, wdata};
                    if (expq.size() == 0) begin
                        bad_extra = bad_extra + 1;
                    end else begin
                        ex_beat = expq.pop_front();
                        if (got_beat !== ex_beat) bad_data = bad_data + 1;
                    end
                    got_cnt = got_cnt + 1;
                    fcount  = fcount + 1;
                end
            end
            // AXI-Stream handshake
            if (tvalid && tready) begin
                raw_beat = {tid, tkeep, tlast, tdata};
                expq.push_back(norm(raw_beat));
                sent_cnt = sent_cnt + 1;
            end
            if (tvalid && !tready) stall_cyc = stall_cyc + 1;
            // Next beat
            if (!tvalid || tready) begin
                if (src_left > 0 && ($urandom_range(0, 99) < valid_pct)) begin
                    tvalid <= 1'b1;
                    tdata  <= {$urandom(), $urandom()};
                    tlast  <= ($urandom_range(0, 3) == 0);
                    tkeep  <= $urandom();
                    tid    <= $urandom();
                    src_left = src_left - 1;
                end else begin
                    tvalid <= 1'b0;
                end
            end
            // FIFO drain and registered full flag
            if (fcount > 0 && ($urandom_range(0, 99) < rd_pct)) fcount = fcount - 1;
            full <= (fcount >= FIFO_DEPTH);
        end
    end : MODEL

    task automatic stream(input integer n, input integer vp, input integer rp);
        integer g;
        clear_counts();
        valid_pct = vp;
        rd_pct    = rp;
        src_left  = n;
        g = 0;
        while ((src_left > 0 || tvalid || expq.size() > 0) && g < 200000) begin
            @(posedge clk);
            g = g + 1;
        end
        repeat (4) @(posedge clk);
        check("stream finished", g < 200000);
    endtask

    task automatic score(input string tag, input integer n);
        check({tag, ": all beats handed over"}, sent_cnt == n);
        check({tag, ": all beats written"},     got_cnt  == n);
        check({tag, ": data and sidebands match"}, bad_data == 0);
        check({tag, ": no extra writes"},       bad_extra == 0);
        check({tag, ": never written while full"}, bad_full == 0);
    endtask

    //-----------------------------------------------------------------------------------
    // Suite
    //-----------------------------------------------------------------------------------
    integer g2;

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        src_left = 0;  valid_pct = 100;  rd_pct = 100;  fcount = 0;
        clear_counts();
        wait (go);
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // T1: single beat
        stream(1, 100, 100);
        score("T1 single beat", 1);

        // T2: burst of 8
        stream(8, 100, 100);
        score("T2 burst of 8", 8);

        // T3: FIFO full - hold the FIFO full, tready must drop, then release
        clear_counts();
        valid_pct = 100;  rd_pct = 0;  src_left = 3 * FIFO_DEPTH + 4;
        g2 = 0;
        while (src_left > 0 && g2 < 400) begin @(posedge clk); g2 = g2 + 1; end
        repeat (6) @(posedge clk);
        check("T3 tready low with the FIFO full and a word held", tready === 1'b0);
        check("T3 held-off beats are not lost yet",               got_cnt == FIFO_DEPTH);
        rd_pct = 100;
        g2 = 0;
        while ((tvalid || expq.size() > 0) && g2 < 2000) begin @(posedge clk); g2 = g2 + 1; end
        repeat (4) @(posedge clk);
        score("T3 full then drain", 3 * FIFO_DEPTH + 4);

        // T4: beat after the drain
        stream(1, 100, 100);
        score("T4 beat after un-full", 1);

        // T5: random streams
        stream(2000, 100, 100);   score("T5a saturated",            2000);
        stream(2000, 100,  30);   score("T5b heavy back-pressure",  2000);
        stream(2000,  30, 100);   score("T5c sparse source",        2000);
        stream(2000,  60,  60);   score("T5d mixed",                2000);

        // T6: full-rate stream never stalls when the FIFO is never full
        rd_pct = 100;
        stream(500, 100, 100);
        score("T6 full-rate stream", 500);
        check("T6 tready never low at full rate", stall_cyc == 0);

        // T7: reset with a word held
        clear_counts();
        valid_pct = 100;  rd_pct = 0;  src_left = 2 * FIFO_DEPTH + 2;
        g2 = 0;
        while (src_left > 0 && g2 < 400) begin @(posedge clk); g2 = g2 + 1; end
        repeat (4) @(posedge clk);
        src_left = 0;
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        expq.delete();
        rst_n = 1'b1;
        clear_counts();
        repeat (6) @(posedge clk);
        check("T7 nothing written after reset", got_cnt == 0 && bad_extra == 0);
        stream(200, 80, 70);
        score("T7 stream after reset", 200);

        $display("[env%0d] USE_TLAST=%0d USE_TKEEP=%0d USE_TID=%0d IDW=%0d: %0d passed, %0d failed",
                 ID, USE_TLAST, USE_TKEEP, USE_TID, IDW, pass_count, fail_count);
        done = 1'b1;
    end : SUITE

endmodule : a2f_env

module axis_to_fifo_tb;

    bit clk = 1'b0;
    initial forever #5 clk = ~clk;

    reg  go0 = 0, go1 = 0, go2 = 0, go3 = 0;
    wire dn0, dn1, dn2, dn3;
    integer p0, p1, p2, p3;
    integer f0, f1, f2, f3;

    a2f_env #(.ID(0), .USE_TLAST(0), .USE_TKEEP(0), .USE_TID(0), .IDW(1), .FIFO_DEPTH(3))
        e0 (.clk(clk), .go(go0), .done(dn0), .pass_count(p0), .fail_count(f0));
    a2f_env #(.ID(1), .USE_TLAST(1), .USE_TKEEP(1), .USE_TID(1), .IDW(4), .FIFO_DEPTH(3))
        e1 (.clk(clk), .go(go1), .done(dn1), .pass_count(p1), .fail_count(f1));
    a2f_env #(.ID(2), .USE_TLAST(1), .USE_TKEEP(0), .USE_TID(0), .IDW(1), .FIFO_DEPTH(2))
        e2 (.clk(clk), .go(go2), .done(dn2), .pass_count(p2), .fail_count(f2));
    a2f_env #(.ID(3), .USE_TLAST(0), .USE_TKEEP(1), .USE_TID(1), .IDW(8), .FIFO_DEPTH(4))
        e3 (.clk(clk), .go(go3), .done(dn3), .pass_count(p3), .fail_count(f3));

    initial begin : TIMEOUT
        #20ms;
        $display("[TIMEOUT] @%t", $realtime);
        $display("[TEST] FAILED");
        $finish;
    end : TIMEOUT

    initial begin : MAIN
        integer pass_total, fail_total;
        $timeformat(-9, 3, " ns", 12);
        go0 = 1;  wait (dn0);
        go1 = 1;  wait (dn1);
        go2 = 1;  wait (dn2);
        go3 = 1;  wait (dn3);
        pass_total = p0 + p1 + p2 + p3;
        fail_total = f0 + f1 + f2 + f3;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_total, fail_total);
        if (fail_total == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : MAIN

endmodule : axis_to_fifo_tb
`default_nettype wire
