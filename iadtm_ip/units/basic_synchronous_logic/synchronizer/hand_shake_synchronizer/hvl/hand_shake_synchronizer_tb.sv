//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        hand_shake_synchronizer_tb.sv
// Module:      hand_shake_synchronizer_tb
// Description: Directed testbench for hand_shake_synchronizer.
//
// DUT summary:
//   Source domain (src_clk / src_rst_n active-low):
//     - Assert src_req with src_dat for one cycle.
//     - src_val_r latches; cleared automatically after ack returns.
//     - src_rdy = ~src_val_r & ~src_dst_val_r2 & ~src_dst_val_r1 (handshake done).
//
//   Destination domain (dst_clk / dst_rst_n active-low):
//     - dst_ack pulses high (= dst_val_r) 3 dst_clk cycles after src_val_r
//       has been set.
//     - dst_dat follows the same 3-stage pipeline from src_dat_r.
//
// Test plan:
//   T1: Basic transfer — single req/dat, verify dst_ack goes high and
//       dst_dat matches in dest domain.
//   T2: Data integrity — send 0xDEAD_BEEF, check dst_dat exactly.
//   T3: Second transfer — after src_rdy re-asserts, send a new packet.
//   T4: Destination reset during transfer -- dst_ack and dst_dat clear, then the
//       request still held by the source is delivered again, once.
//   T5: Source reset with the acknowledge still returning -- src_rdy stays low
//       until the destination's echo has drained, then a new packet is delivered
//       once and intact.
//   T6: Both domains reset mid-flight -- everything clears, nothing is X, and the
//       next packet is delivered once and intact.
//   T7: Source reset while the request has not reached the destination -- the
//       request is dropped, never delivered.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module hand_shake_synchronizer_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int  N            = 32;
    // Intentionally asynchronous clocks
    localparam real SRC_PERIOD   = 12.0;   // ~83 MHz
    localparam real DST_PERIOD   = 7.0;    // ~143 MHz
    // Maximum dst_clk cycles to wait for dst_ack (latency is 3 dst-cycles plus jitter)
    localparam int  MAX_WAIT_DST = 20;
    // Maximum src_clk cycles to wait for src_rdy after ack
    localparam int  MAX_WAIT_SRC = 20;

    //-----------------------------------------------------------------------------------
    // Clocks and resets
    //-----------------------------------------------------------------------------------
    reg src_clk  = 1'b0;
    reg dst_clk  = 1'b0;
    reg src_rst_n = 1'b0;   // active-low; start asserted (in reset)
    reg dst_rst_n = 1'b0;

    always #(SRC_PERIOD/2) src_clk = ~src_clk;
    always #(DST_PERIOD/2) dst_clk = ~dst_clk;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg              src_req = 1'b0;
    reg  [N-1:0]     src_dat = '0;
    wire             dst_ack;
    wire [N-1:0]     dst_dat;

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    hand_shake_synchronizer #(.N(N)) u_dut (
        .src_clk  (src_clk ),
        .src_rst_n (src_rst_n),
        .src_req  (src_req ),
        .src_dat  (src_dat ),
        .dst_clk  (dst_clk ),
        .dst_rst_n (dst_rst_n),
        .dst_ack  (dst_ack ),
        .dst_dat  (dst_dat )
    );

    //-----------------------------------------------------------------------------------
    // dst_ack rising edges seen (one per delivered packet)
    //-----------------------------------------------------------------------------------
    int ack_pulses = 0;
    reg ack_q      = 1'b0;
    always @(posedge dst_clk) begin
        ack_q <= dst_ack;
        if (dst_ack && !ack_q) ack_pulses <= ack_pulses + 1;
    end

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%b got=%b at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s", lbl);
            pass_count++;
        end
    endtask

    task automatic check_data(input string lbl, input logic [N-1:0] exp, input logic [N-1:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=0x%08h got=0x%08h at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h", lbl, got);
            pass_count++;
        end
    endtask

    // Wait n src_clk rising edges
    task automatic src_cycles(input int n);
        repeat (n) @(posedge src_clk);
        #1ps;
    endtask

    // Wait n dst_clk rising edges
    task automatic dst_cycles(input int n);
        repeat (n) @(posedge dst_clk);
        #1ps;
    endtask

    // Send one packet from source domain, then wait (in dst domain) for dst_ack.
    // Returns 1 if ack seen within MAX_WAIT_DST cycles, 0 otherwise.
    task automatic send_and_wait(
        input  [N-1:0] data,
        input  string  label,
        output logic   timed_out
    );
        int wait_cnt;
        // --- drive request for 1 src clock ---
        @(posedge src_clk); #1ps;
        src_dat = data;
        src_req = 1'b1;
        @(posedge src_clk); #1ps;
        src_req = 1'b0;
        src_dat = '0;

        // --- poll dst domain for dst_ack ---
        timed_out = 1'b1;
        wait_cnt  = 0;
        while (timed_out && wait_cnt < MAX_WAIT_DST) begin
            @(posedge dst_clk); #1ps;
            if (dst_ack) timed_out = 1'b0;
            wait_cnt++;
        end
    endtask

    // Wait for src_rdy to re-assert (after ack has returned to src domain).
    // Access internal net via hierarchical path.
    task automatic wait_src_rdy(output logic timed_out);
        int cnt;
        timed_out = 1'b1;
        cnt       = 0;
        while (timed_out && cnt < MAX_WAIT_SRC) begin
            @(posedge src_clk); #1ps;
            if (u_dut.src_rdy) timed_out = 1'b0;
            cnt++;
        end
    endtask

    // 1 when no output (or src_rdy) is X or Z
    function automatic logic no_x();
        return (^{dst_ack, dst_dat, u_dut.src_rdy}) !== 1'bx;
    endfunction

    // Wait for src_rdy, send one packet, and check it arrives once and intact.
    task automatic send_checked(input [N-1:0] data, input string lbl);
        logic timed_out;
        int   pulses_start;
        wait_src_rdy(timed_out);
        check({lbl, "_src_rdy"}, 1'b0, timed_out);
        pulses_start = ack_pulses;
        send_and_wait(data, lbl, timed_out);
        check({lbl, "_ack"}, 1'b0, timed_out);
        check_data({lbl, "_dat"}, data, dst_dat);
        wait_src_rdy(timed_out);
        check({lbl, "_handshake_done"}, 1'b0, timed_out);
        dst_cycles(8);
        check({lbl, "_delivered_once"}, 1'b1, (ack_pulses - pulses_start) == 1);
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        logic timed_out;
        int   wait_cnt;
        int   ack_before;

        $dumpfile("hand_shake_synchronizer.vcd");
        $dumpvars(0, hand_shake_synchronizer_tb);

        //----------------------------------------------------------------------
        // Release resets after a few cycles in each domain
        //----------------------------------------------------------------------
        src_cycles(4);
        src_rst_n = 1'b1;
        dst_cycles(4);
        dst_rst_n = 1'b1;

        // Confirm no spurious ack after reset
        dst_cycles(2);
        check("no_ack_after_reset", 1'b0, dst_ack);
        check("no_x_after_reset", 1'b1, no_x());

        //----------------------------------------------------------------------
        // T1: Basic transfer — send 0xA5A5_A5A5
        //----------------------------------------------------------------------
        $display("--- T1: basic transfer ---");
        send_and_wait(32'hA5A5_A5A5, "T1", timed_out);
        if (timed_out) begin
            $display("[FAIL] T1: dst_ack not seen within %0d dst_clk cycles", MAX_WAIT_DST);
            fail_count++;
        end else begin
            $display("[PASS] T1: dst_ack received");
            pass_count++;
            check_data("T1_dat", 32'hA5A5_A5A5, dst_dat);
        end

        // Wait for src_rdy to return (full round-trip handshake done).
        wait_src_rdy(timed_out);
        if (timed_out) begin
            $display("[FAIL] T1: src_rdy not re-asserted within %0d src_clk cycles", MAX_WAIT_SRC);
            fail_count++;
        end else begin
            $display("[PASS] T1: src_rdy re-asserted after ack returned");
            pass_count++;
        end

        // dst_ack tracks dst_val_r, which is the dst-domain echo of src_val_r.
        // It only drops once the round-trip handshake has propagated through
        // the synchronizers and src has cleared src_val_r — i.e. once
        // src_rdy is back high. Check after src_rdy, not one cycle after
        // dst_ack first rose (that earlier sample caught the level signal
        // still asserted, masking the DUT as a bug it doesn't have).
        @(posedge dst_clk); #1ps;
        check("T1_ack_deasserts", 1'b0, dst_ack);

        //----------------------------------------------------------------------
        // T2: Data integrity — send 0xDEAD_BEEF
        //----------------------------------------------------------------------
        $display("--- T2: data integrity ---");
        send_and_wait(32'hDEAD_BEEF, "T2", timed_out);
        if (timed_out) begin
            $display("[FAIL] T2: dst_ack not seen");
            fail_count++;
        end else begin
            $display("[PASS] T2: dst_ack received");
            pass_count++;
            check_data("T2_dat", 32'hDEAD_BEEF, dst_dat);
        end

        // Wait for src_rdy before next packet
        wait_src_rdy(timed_out);
        if (timed_out) begin
            $display("[FAIL] T2: src_rdy timeout");
            fail_count++;
        end else begin
            $display("[PASS] T2: src_rdy re-asserted");
            pass_count++;
        end

        //----------------------------------------------------------------------
        // T3: Second transfer — 0xCAFE_BABE after T2 handshake complete
        //----------------------------------------------------------------------
        $display("--- T3: second transfer ---");
        send_and_wait(32'hCAFE_BABE, "T3", timed_out);
        if (timed_out) begin
            $display("[FAIL] T3: dst_ack not seen");
            fail_count++;
        end else begin
            $display("[PASS] T3: dst_ack received");
            pass_count++;
            check_data("T3_dat", 32'hCAFE_BABE, dst_dat);
        end

        //----------------------------------------------------------------------
        // T4: Destination reset during an in-flight transfer
        //     The source still holds the request, so it is delivered again.
        //----------------------------------------------------------------------
        $display("--- T4: dst reset during transfer ---");
        wait_src_rdy(timed_out);
        check("T4_prev_handshake_done", 1'b0, timed_out);
        ack_before = ack_pulses;
        @(posedge src_clk); #1ps;
        src_dat = 32'h1234_5678;
        src_req = 1'b1;
        @(posedge src_clk); #1ps;
        src_req = 1'b0;
        src_dat = '0;

        // Assert dst_rst_n after 1 dst_clk (interrupt the synchronizer pipeline)
        @(posedge dst_clk); #1ps;
        dst_rst_n = 1'b0;
        @(posedge dst_clk); #1ps;
        check("T4_ack_cleared_by_reset", 1'b0, dst_ack);
        check_data("T4_dat_cleared_by_reset", '0, dst_dat);
        dst_cycles(2);
        dst_rst_n = 1'b1;

        // The request is still pending in the source, so it must come back.
        timed_out = 1'b1;
        wait_cnt  = 0;
        while (timed_out && wait_cnt < MAX_WAIT_DST) begin
            @(posedge dst_clk); #1ps;
            if (dst_ack) timed_out = 1'b0;
            wait_cnt++;
        end
        check("T4_redelivered", 1'b0, timed_out);
        check_data("T4_redelivered_dat", 32'h1234_5678, dst_dat);
        wait_src_rdy(timed_out);
        check("T4_handshake_done", 1'b0, timed_out);
        dst_cycles(4);
        check("T4_ack_deasserts", 1'b0, dst_ack);
        check("T4_delivered_once", 1'b1, (ack_pulses - ack_before) == 1);
        check("T4_no_x", 1'b1, no_x());

        //----------------------------------------------------------------------
        // T5: Source reset while the acknowledge is still returning
        //     src_rdy must stay low until the destination echo has drained, and
        //     the next packet must then be delivered once and intact.
        //----------------------------------------------------------------------
        $display("--- T5: src reset while ack returning ---");
        ack_before = ack_pulses;
        send_and_wait(32'h5A5A_0001, "T5", timed_out);
        check("T5_first_ack", 1'b0, timed_out);
        @(posedge src_clk); #1ps;
        src_rst_n = 1'b0;
        src_cycles(3);
        src_rst_n = 1'b1;
        #1ps;
        check("T5_not_ready_right_after_reset", 1'b0, u_dut.src_rdy);
        wait_src_rdy(timed_out);
        check("T5_src_rdy_returns", 1'b0, timed_out);
        dst_cycles(4);
        check("T5_ack_low", 1'b0, dst_ack);
        check("T5_no_x", 1'b1, no_x());
        check("T5_first_delivered_once", 1'b1, (ack_pulses - ack_before) == 1);
        send_checked(32'h5A5A_0002, "T5_next");

        //----------------------------------------------------------------------
        // T6: Both domains reset mid-flight
        //----------------------------------------------------------------------
        $display("--- T6: both domains reset mid-flight ---");
        ack_before = ack_pulses;
        @(posedge src_clk); #1ps;
        src_dat = 32'hFEED_0006;
        src_req = 1'b1;
        @(posedge src_clk); #1ps;
        src_req = 1'b0;
        src_dat = '0;
        dst_cycles(2);
        src_rst_n = 1'b0;
        dst_rst_n = 1'b0;
        src_cycles(3);
        check("T6_ack_cleared", 1'b0, dst_ack);
        check_data("T6_dat_cleared", '0, dst_dat);
        src_rst_n = 1'b1;
        dst_rst_n = 1'b1;
        #1ps;
        check("T6_not_ready_right_after_reset", 1'b0, u_dut.src_rdy);
        wait_src_rdy(timed_out);
        check("T6_src_rdy_returns", 1'b0, timed_out);
        dst_cycles(8);
        check("T6_no_ack", 1'b0, dst_ack);
        check("T6_request_dropped", 1'b1, ack_pulses == ack_before);
        check("T6_no_x", 1'b1, no_x());
        send_checked(32'hFEED_0007, "T6_next");

        //----------------------------------------------------------------------
        // T7: Source reset before the request reaches the destination
        //     The reset lands 1 ps after src_val_r is set, so the destination
        //     never samples it and the request is dropped.
        //----------------------------------------------------------------------
        $display("--- T7: src reset drops an undelivered request ---");
        ack_before = ack_pulses;
        @(posedge src_clk); #1ps;
        src_dat = 32'hDEAD_0007;
        src_req = 1'b1;
        @(posedge src_clk); #1ps;
        src_req = 1'b0;
        src_dat = '0;
        src_rst_n = 1'b0;
        src_cycles(3);
        src_rst_n = 1'b1;
        wait_src_rdy(timed_out);
        check("T7_src_rdy_returns", 1'b0, timed_out);
        dst_cycles(8);
        check("T7_no_ack", 1'b0, dst_ack);
        check("T7_request_dropped", 1'b1, ack_pulses == ack_before);
        check("T7_no_x", 1'b1, no_x());
        send_checked(32'hBEEF_0007, "T7_next");

        //----------------------------------------------------------------------
        // Summary
        //----------------------------------------------------------------------
        src_cycles(20);
        $display("[SUMMARY] hand_shake_synchronizer_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

    // Timeout watchdog
    initial begin
        #100us;
        $display("[TIMEOUT] hand_shake_synchronizer_tb");
        $finish(1);
    end

endmodule : hand_shake_synchronizer_tb
`default_nettype wire
