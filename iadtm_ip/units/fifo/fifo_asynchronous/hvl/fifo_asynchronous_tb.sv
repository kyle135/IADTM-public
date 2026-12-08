//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        fifo_asynchronous_tb.sv
// Module:      fifo_asynchronous_tb
// Description: Self-checking testbench for fifo_asynchronous (the UVM environment is
//              fifo_asynchronous_uvm_tb).
//
// Each environment runs one depth, width and pair of unrelated clocks. A writer and a
// reader, each in its own clock domain, drive on falling edges and sample 1 ns later
// (the FIFO acts on rising edges), so no process reads a signal on the edge it
// changes. Every write carries a unique value, and every read is checked, in order,
// against a scoreboard queue. On every clock the flags are checked in the direction
// the design must guarantee, against the true occupancy (writes minus reads that have
// taken effect):
//   o_full low         -> occupancy < N         o_empty low        -> occupancy >= 1
//   o_almost_full low  -> occupancy < WL        o_almost_empty low -> occupancy > RL
// and, once both domains have been quiet for a few clocks, every flag equals its
// exact value. Phases: reset; fill to full with no reads, the writer kept asking after
// o_full rises (exactly N writes accepted); drain to empty; random traffic in both
// domains at several rates; a reset of both domains while the FIFO holds data; final
// drain.
//   E0: N = 16,   D = 32, 10 ns / 10 ns clocks, 3 ns apart
//   E1: N = 4,    D = 8,  writer  3 ns, reader 17 ns
//   E2: N = 8,    D = 8,  writer 17 ns, reader  3 ns
//   E3: N = 32,   D = 16, 10.00 ns / 10.13 ns: the edges drift through each other
//   E4: N = 1024, D = 32 (the defaults), 7 ns / 5 ns
//   E5: N = 2,    D = 4,  5 ns / 7 ns: the smallest FIFO
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module fifo_asynchronous_env
#(  parameter int  ID       = 0,
    parameter int  D        = 32,
    parameter int  N        = 16,
    parameter int  WL       = N - 1,
    parameter int  RL       = 1,
    parameter real WCLK_NS  = 10.0,
    parameter real RCLK_NS  = 10.0,
    parameter real RCLK_OFS = 0.0,
    parameter int  N_OPS    = 3000
)  (
    output reg     done,
    output integer n_pass,
    output integer n_fail
);
    reg            wclk = 1'b0, rclk = 1'b0;
    reg            wrst_n = 1'b0, rrst_n = 1'b0;
    reg            wena = 1'b0, rena = 1'b0;
    reg  [D-1:0]   wdat = '0;
    wire [D-1:0]   rdat;
    wire           full, almost_full, empty, almost_empty;

    initial forever #(WCLK_NS / 2.0) wclk = ~wclk;
    initial begin
        #(RCLK_OFS);
        forever #(RCLK_NS / 2.0) rclk = ~rclk;
    end

    fifo_asynchronous #(.D(D), .N(N), .WL(WL), .RL(RL)) u_dut
    (   .i_wclk         ( wclk         ),
        .i_wrst_n       ( wrst_n       ),
        .i_wena         ( wena         ),
        .i_wdat         ( wdat         ),
        .o_full         ( full         ),
        .o_almost_full  ( almost_full  ),
        .i_rclk         ( rclk         ),
        .i_rrst_n       ( rrst_n       ),
        .i_rena         ( rena         ),
        .o_rdat         ( rdat         ),
        .o_empty        ( empty        ),
        .o_almost_empty ( almost_empty ));

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            n_pass = n_pass + 1;
        end else begin
            n_fail = n_fail + 1;
            if (n_fail <= 6) $display("[FAIL] E%0d (N=%0d D=%0d): %s @%t", ID, N, D, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Shared state. w_done / r_done count writes and reads that have taken effect (their
    // clock edge has passed); the queue holds the values written and not yet read.
    //-----------------------------------------------------------------------------------
    logic [D-1:0]  q [$];
    longint        w_done = 0, r_done = 0;
    longint        w_total = 0;                         // writes accepted, all phases
    logic [D-1:0]  seq = '0;
    int            wr_pct = 0, rd_pct = 0;              // enable rate per domain, percent
    bit            run = 1'b0;                          // writer and reader active
    bit            in_reset = 1'b1;
    integer        bad_full = 0, bad_afull = 0, bad_empty = 0, bad_aempty = 0, bad_data = 0;
    longint        n_reads_checked = 0;

    function automatic longint occupancy();
        occupancy = w_done - r_done;
    endfunction

    // Writer: decide on the falling edge, sample the flags 1 ns later; the write takes
    // effect on the next rising edge if o_full was low.
    always @(negedge wclk) begin : WRITER
        bit accepted;
        if (!in_reset) begin
            wena  = run && ($urandom_range(0, 99) < wr_pct);
            wdat  = seq;
            #1;
            if (!full        && occupancy() >= N)  bad_full  = bad_full + 1;
            if (!almost_full && occupancy() >= WL) bad_afull = bad_afull + 1;
            accepted = wena && !full;
            if (accepted) begin
                q.push_back(seq);
                seq = seq + 1'b1;
                w_total = w_total + 1;
            end
            @(posedge wclk);
            if (accepted) w_done = w_done + 1;
        end
    end

    // Reader: decide on the falling edge, sample 1 ns later; a read takes effect on the
    // next rising edge if o_empty was low, and its data is on o_rdat after that edge.
    always @(negedge rclk) begin : READER
        bit           accepted;
        logic [D-1:0] expect_d;
        if (!in_reset) begin
            rena = run && ($urandom_range(0, 99) < rd_pct);
            #1;
            if (!empty        && occupancy() < 1)   bad_empty  = bad_empty + 1;
            if (!almost_empty && occupancy() <= RL) bad_aempty = bad_aempty + 1;
            accepted = rena && !empty;
            if (accepted) expect_d = (q.size() > 0) ? q.pop_front() : 'x;
            @(posedge rclk);
            if (accepted) begin
                r_done = r_done + 1;
                #1;
                if (rdat !== expect_d) begin
                    bad_data = bad_data + 1;
                    if (bad_data <= 3) $display("[FAIL] E%0d: read %0d returned %h, expected %h", ID, r_done, rdat, expect_d);
                end
                n_reads_checked = n_reads_checked + 1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequence helpers
    //-----------------------------------------------------------------------------------
    real slow_ns;
    initial slow_ns = (WCLK_NS > RCLK_NS) ? WCLK_NS : RCLK_NS;

    task automatic settle();                            // both domains quiet long enough to sync
        #(8.0 * slow_ns);
    endtask

    task automatic exact_flags(input string lbl);
        longint o;
        begin
            o = occupancy();
            check($sformatf("%s: o_full = %0b with %0d of %0d entries", lbl, full, o, N), full === (o == N));
            check($sformatf("%s: o_empty = %0b with %0d entries", lbl, empty, o), empty === (o == 0));
            check($sformatf("%s: o_almost_full = %0b with %0d entries (WL %0d)", lbl, almost_full, o, WL), almost_full === (o >= WL));
            check($sformatf("%s: o_almost_empty = %0b with %0d entries (RL %0d)", lbl, almost_empty, o, RL), almost_empty === (o <= RL));
        end
    endtask

    task automatic do_reset();
        begin
            run = 1'b0;
            settle();
            in_reset = 1'b1;
            wena   = 1'b0;
            rena   = 1'b0;
            wrst_n = 1'b0;
            rrst_n = 1'b0;
            #(4.0 * slow_ns);
            q.delete();
            w_done = 0;
            r_done = 0;
            @(negedge wclk) wrst_n = 1'b1;
            @(negedge rclk) rrst_n = 1'b1;
            #(4.0 * slow_ns);
            in_reset = 1'b0;
        end
    endtask

    task automatic traffic(input int wp, input int rp, input longint n_writes);
        longint w0;
        begin
            w0     = w_done;
            wr_pct = wp;
            rd_pct = rp;
            run    = 1'b1;
            while (w_done - w0 < n_writes) #(slow_ns);
            run    = 1'b0;
        end
    endtask

    task automatic drain();
        longint g;
        begin
            wr_pct = 0;
            rd_pct = 100;
            run    = 1'b1;
            g      = 0;
            while ((occupancy() != 0 || !empty) && g < 8 * N + 1000) begin #(slow_ns); g = g + 1; end
            run    = 1'b0;
            settle();
        end
    endtask

    longint w_fill, g;

    initial begin : RUN
        done   = 1'b0;
        n_pass = 0;
        n_fail = 0;
        // Reset
        #(3.0 * slow_ns);
        check("in reset: empty, almost empty, not full", empty === 1'b1 && almost_empty === 1'b1 && full === 1'b0);
        @(negedge wclk) wrst_n = 1'b1;
        @(negedge rclk) rrst_n = 1'b1;
        #(4.0 * slow_ns);
        in_reset = 1'b0;
        exact_flags("after reset");

        // Fill with no reads; the writer keeps asking after o_full rises, and exactly N
        // writes are accepted
        wr_pct = 100;
        rd_pct = 0;
        run    = 1'b1;
        g      = 0;
        while (w_done < N && g < 4 * N + 100) begin #(WCLK_NS); g = g + 1; end
        settle();
        run    = 1'b0;
        settle();
        w_fill = w_done;
        check($sformatf("fill: %0d writes accepted, expected %0d", w_fill, N), w_fill == N);
        exact_flags("full");

        // Drain
        drain();
        check("drain: every write read back", r_done == w_done);
        exact_flags("empty");

        // Random traffic at several rates
        traffic(50, 50, N_OPS / 4);
        traffic(90, 30, N_OPS / 4);
        traffic(30, 90, N_OPS / 4);
        traffic(100, 100, N_OPS / 4);
        drain();
        exact_flags("after traffic");

        // Reset of both domains while the FIFO holds data, then more traffic
        wr_pct = 70; rd_pct = 40; run = 1'b1;
        #(slow_ns * 50);
        do_reset();
        exact_flags("after a reset with data in the FIFO");
        traffic(60, 60, N_OPS / 4);
        drain();
        exact_flags("final");

        check($sformatf("read data in order (%0d reads)", n_reads_checked), bad_data == 0 && n_reads_checked > 0);
        check("o_full low only with fewer than N entries", bad_full == 0);
        check("o_almost_full low only below WL entries", bad_afull == 0);
        check("o_empty low only with an entry to read", bad_empty == 0);
        check("o_almost_empty low only above RL entries", bad_aempty == 0);
        $display("E%0d (N=%0d D=%0d, %.2f / %.2f ns): %0d writes, %0d reads checked, %0d PASS, %0d FAIL",
                 ID, N, D, WCLK_NS, RCLK_NS, w_total, n_reads_checked, n_pass, n_fail);
        done = 1'b1;
    end

endmodule : fifo_asynchronous_env


//---------------------------------------------------------------------------------------
// Top
//---------------------------------------------------------------------------------------
module fifo_asynchronous_tb;

    localparam int N_ENV = 6;

    wire [N_ENV-1:0] done;
    wire [31:0]      n_pass [0:N_ENV-1];
    wire [31:0]      n_fail [0:N_ENV-1];

    fifo_asynchronous_env #(.ID(0), .N(16),   .D(32), .WL(12),   .RL(3), .WCLK_NS(10.0), .RCLK_NS(10.0),  .RCLK_OFS(3.0))
        u_e0 (.done(done[0]), .n_pass(n_pass[0]), .n_fail(n_fail[0]));
    fifo_asynchronous_env #(.ID(1), .N(4),    .D(8),  .WL(3),    .RL(1), .WCLK_NS(3.0),  .RCLK_NS(17.0))
        u_e1 (.done(done[1]), .n_pass(n_pass[1]), .n_fail(n_fail[1]));
    fifo_asynchronous_env #(.ID(2), .N(8),    .D(8),  .WL(6),    .RL(2), .WCLK_NS(17.0), .RCLK_NS(3.0))
        u_e2 (.done(done[2]), .n_pass(n_pass[2]), .n_fail(n_fail[2]));
    fifo_asynchronous_env #(.ID(3), .N(32),   .D(16), .WL(28),   .RL(4), .WCLK_NS(10.0), .RCLK_NS(10.13), .RCLK_OFS(1.7))
        u_e3 (.done(done[3]), .n_pass(n_pass[3]), .n_fail(n_fail[3]));
    fifo_asynchronous_env #(.ID(4), .N(1024), .D(32),                    .WCLK_NS(7.0),  .RCLK_NS(5.0),   .N_OPS(6000))
        u_e4 (.done(done[4]), .n_pass(n_pass[4]), .n_fail(n_fail[4]));
    fifo_asynchronous_env #(.ID(5), .N(2),    .D(4),  .WL(1),    .RL(0), .WCLK_NS(5.0),  .RCLK_NS(7.0))
        u_e5 (.done(done[5]), .n_pass(n_pass[5]), .n_fail(n_fail[5]));

    integer i, total_pass, total_fail;

    initial begin : FINISH
        wait (&done === 1'b1);
        #1;
        total_pass = 0;
        total_fail = 0;
        for (i = 0; i < N_ENV; i = i + 1) begin
            total_pass = total_pass + n_pass[i];
            total_fail = total_fail + n_fail[i];
        end
        $display("SUMMARY: %0d PASS, %0d FAIL", total_pass, total_fail);
        if (total_fail == 0 && total_pass > 0) $display("[TEST] PASSED");
        else                                   $display("[TEST] FAILED");
        $finish;
    end

    initial begin : WATCHDOG
        #100_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : fifo_asynchronous_tb
`default_nettype wire
