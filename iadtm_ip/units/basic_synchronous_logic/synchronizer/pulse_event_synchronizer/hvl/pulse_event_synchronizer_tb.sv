// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        pulse_event_synchronizer_tb.sv
// Description: Directed/random self-checking testbench for `pulse_event_synchronizer`.
//
//   Nine harnesses run at once: each MODE (toggle, handshake, counter) at three clock
//   ratios (source 3x faster, equal-ish, source 3x slower). Each harness drives random
//   events at 30 % density, then a back-to-back burst, then isolated events, and keeps
//   a scoreboard:
//     offered   = accepted + dropped   (o_src_drop marks every refused event)
//     delivered = accepted             (after draining; nothing lost or invented)
//     delivered <= accepted at every destination event (no spurious event)
//     busy falls again after traffic stops (no lock-up)
//     every isolated event offered while idle is accepted
//   and in counter mode with the faster destination, no event is dropped at all.

`timescale 1ns/1ps
`default_nettype none
/* verilator lint_off DECLFILENAME */
/* verilator lint_off BLKSEQ */

module pes_harness #(
    parameter int  MODE     = 0,
    parameter int  CW       = 4,
    parameter real SRC_HALF = 5.0,
    parameter real DST_HALF = 5.0,
    parameter bit  NO_DROPS = 1'b0,             // expect zero drops
    parameter int  SEED     = 1
) (
    output logic done,
    output int   fails
);
    logic src_clk, dst_clk, src_rst_n, dst_rst_n, ev;
    wire  busy, drop, dst_ev;
    int   offered, accepted, dropped, delivered, spurious;
    int   iso_refused;
    string name;

    pulse_event_synchronizer #(.MODE(MODE), .CW(CW)) u_dut (
        .i_src_clk   (src_clk),
        .i_src_rst_n (src_rst_n),
        .i_src_event (ev),
        .o_src_busy  (busy),
        .o_src_drop  (drop),
        .i_dst_clk   (dst_clk),
        .i_dst_rst_n (dst_rst_n),
        .o_dst_event (dst_ev)
    );

    initial begin src_clk = 1'b0; dst_clk = 1'b0; end
    always #(SRC_HALF * 1ns) src_clk = ~src_clk;
    always #(DST_HALF * 1ns) dst_clk = ~dst_clk;

    // Scoreboard, sampled on each domain's rising edge
    always @(posedge src_clk) if (src_rst_n && ev) begin
        offered++;
        if (drop) dropped++; else accepted++;
        if (drop !== busy) begin
            $display("FAIL %s: drop (%b) != busy (%b) with an event", name, drop, busy);
            fails++;
        end
    end
    always @(posedge dst_clk) if (dst_rst_n && dst_ev) begin
        delivered++;
        if (delivered > accepted) spurious++;
    end

    task automatic check(input bit cond, input string label);
        if (!cond) begin $display("FAIL %s: %s", name, label); fails++; end
        else              $display("PASS %s: %s", name, label);
    endtask

    task automatic drain();
        int n = 0;
        repeat (40) @(posedge src_clk);
        while (busy && n < 1000) begin @(posedge src_clk); n++; end
        repeat (40) @(posedge dst_clk);
    endtask

    initial begin : RUN
        int unsigned rng;
        name = $sformatf("mode%0d src%0.1f/dst%0.1f", MODE, 2*SRC_HALF, 2*DST_HALF);
        rng = SEED;
        done = 1'b0; fails = 0; ev = 1'b0;
        offered = 0; accepted = 0; dropped = 0; delivered = 0; spurious = 0;
        iso_refused = 0;
        src_rst_n = 1'b0; dst_rst_n = 1'b0;
        repeat (4) @(posedge src_clk);
        repeat (4) @(posedge dst_clk);
        @(posedge src_clk); #0.1ns src_rst_n = 1'b1;
        @(posedge dst_clk); #0.1ns dst_rst_n = 1'b1;
        repeat (4) @(posedge src_clk);

        // 1. Random traffic, 30 % density
        repeat (3000) begin
            @(posedge src_clk); #0.1ns;
            rng = rng * 1103515245 + 12345;
            ev = ((rng >> 16) % 100) < 30;
        end
        @(posedge src_clk); #0.1ns ev = 1'b0;

        // 2. Back-to-back burst
        repeat (200) begin @(posedge src_clk); #0.1ns ev = 1'b1; end
        @(posedge src_clk); #0.1ns ev = 1'b0;
        drain();
        check(!busy, "busy falls after traffic stops");

        // 3. Isolated events: each offered while idle must be accepted
        repeat (20) begin
            @(posedge src_clk); #0.1ns;
            if (busy) iso_refused++;
            ev = 1'b1;
            @(posedge src_clk); #0.1ns ev = 1'b0;
            drain();
        end
        check(iso_refused == 0, "idle after each isolated event");

        check(offered == accepted + dropped,
              $sformatf("offered %0d = accepted %0d + dropped %0d", offered, accepted, dropped));
        check(delivered == accepted,
              $sformatf("delivered %0d = accepted %0d", delivered, accepted));
        check(spurious == 0, "no delivery ahead of acceptance");
        if (NO_DROPS) check(dropped == 0, $sformatf("no drops (%0d)", dropped));
        else          check(dropped > 0 || MODE == 2,
                            $sformatf("burst exercised the busy path (%0d drops)", dropped));
        done = 1'b1;
    end : RUN
endmodule : pes_harness

module pulse_event_synchronizer_tb;
    localparam int N = 9;
    logic [N-1:0] done;
    int           fails [N];

    // MODE 0: toggle
    pes_harness #(.MODE(0), .SRC_HALF(2.0), .DST_HALF(6.0), .SEED(11)) h0 (done[0], fails[0]);
    pes_harness #(.MODE(0), .SRC_HALF(5.0), .DST_HALF(4.3), .SEED(12)) h1 (done[1], fails[1]);
    pes_harness #(.MODE(0), .SRC_HALF(6.0), .DST_HALF(2.0), .SEED(13)) h2 (done[2], fails[2]);
    // MODE 1: handshake
    pes_harness #(.MODE(1), .SRC_HALF(2.0), .DST_HALF(6.0), .SEED(21)) h3 (done[3], fails[3]);
    pes_harness #(.MODE(1), .SRC_HALF(5.0), .DST_HALF(4.3), .SEED(22)) h4 (done[4], fails[4]);
    pes_harness #(.MODE(1), .SRC_HALF(6.0), .DST_HALF(2.0), .SEED(23)) h5 (done[5], fails[5]);
    // MODE 2: counter; with the faster destination it must never drop
    pes_harness #(.MODE(2), .SRC_HALF(2.0), .DST_HALF(6.0), .SEED(31)) h6 (done[6], fails[6]);
    pes_harness #(.MODE(2), .SRC_HALF(5.0), .DST_HALF(4.3), .NO_DROPS(1), .SEED(32))
        h7 (done[7], fails[7]);
    pes_harness #(.MODE(2), .SRC_HALF(6.0), .DST_HALF(2.0), .NO_DROPS(1), .SEED(33))
        h8 (done[8], fails[8]);

    initial begin : SUMMARY
        int total;
        wait (&done);
        total = 0;
        for (int i = 0; i < N; i++) total += fails[i];
        if (total == 0) $display("[PULSE_EVENT_SYNC_TB] ALL TESTS PASSED (%0d harnesses)", N);
        else            $display("[PULSE_EVENT_SYNC_TB] %0d CHECK(S) FAILED", total);
        $finish;
    end : SUMMARY

    initial begin
        #5ms;
        $display("[PULSE_EVENT_SYNC_TB] TIMEOUT");
        $finish;
    end
endmodule : pulse_event_synchronizer_tb

`default_nettype wire
