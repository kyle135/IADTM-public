//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        bram_to_fifo_tb.sv
//  Module:      bram_to_fifo_tb
//  Description:
//      Self-checking testbench for bram_to_fifo. Provides a behavioral 1-cycle-latency
//      BRAM model and a behavioral FIFO model (queue + configurable full flag). Seven
//      directed tests cover the full transfer path, backpressure, mid-transfer abort,
//      write-side tie-offs, back-to-back transfers, worst-case stalling, and the
//      o_busy / o_done status outputs introduced in the 2026-05-02 revision.
//
//      Test plan:
//        Test 1 — Full transfer: arm, transfer all N entries, verify order and data.
//        Test 2 — Backpressure mid-transfer: FIFO goes full, verify no data loss.
//        Test 3 — Abort and re-arm: deassert i_arm mid-transfer, re-arm from addr 0.
//        Test 4 — Write-side tie-offs: o_bram_wdata = 0, o_bram_wena = 0.
//        Test 5 — Back-to-back transfers: three consecutive runs with different data.
//        Test 6 — Backpressure every other word: worst-case stalling.
//        Test 7 — Status outputs: o_busy asserted during transfer, o_done pulses once.
//
//  Date:        2026-05-02
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module bram_to_fifo_tb;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer     D          = 32;     // Data width
    localparam integer     A          = 8;      // Address width (256 entries addressable)
    localparam integer     B          = 4;      // Byte enable width
    localparam integer     N          = 16;     // Number of BRAM entries to transfer
    localparam integer     FIFO_DEPTH = 32;     // Behavioral FIFO depth (entries)
    localparam integer     CLK_HALF   = 5;      // Half-period in ns (100 MHz)

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    // (none required for this testbench)

    //-----------------------------------------------------------------------------------
    // Local nets — DUT connections
    //-----------------------------------------------------------------------------------
    // Clocks / resets / control
    bit              clk;
    bit              rst_n;
    bit              arm;
    wire             busy;
    wire             done;
    // BRAM interface
    wire  [A-1:0]    bram_addr;
    reg   [D-1:0]    bram_rdata;
    wire  [D-1:0]    bram_wdata;
    wire             bram_ena;
    wire  [B-1:0]    bram_wena;
    // FIFO interface
    wire             fifo_wena;
    wire  [D-1:0]    fifo_wdat;
    reg              fifo_full;

    //-----------------------------------------------------------------------------------
    // Testbench state
    //-----------------------------------------------------------------------------------
    reg   [D-1:0]    bram_model [0:(1<<A)-1];  // Behavioral BRAM memory array
    reg   [D-1:0]    fifo_queue [$];            // Behavioral FIFO (SV dynamic queue)
    int              pass_count;
    int              fail_count;
    int              test_number;
    bit              force_fifo_full;           // Injected backpressure override

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    bram_to_fifo
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                 ), // Data bus width in bits
        .A                  ( A                 ), // Address bus width in bits
        .B                  ( B                 ), // Byte enable bus width
        .N                  ( N                 )) // Number of BRAM entries to transfer
    u_bram_to_fifo
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, size and description
        //-----------------------------------------//------------------------------------
        .i_clk              ( clk               ), // [I][1]   Core clock
        .i_rst_n             ( rst_n              ), // [I][1]   Core reset (active-low)
        //-----------------------------------------//------------------------------------
        // Control                                 // Direction, size and description
        //-----------------------------------------//------------------------------------
        .i_arm              ( arm               ), // [I][1]   Arm/start transfer
        .o_busy             ( busy              ), // [O][1]   Transfer in progress
        .o_done             ( done              ), // [O][1]   Transfer complete pulse
        //-----------------------------------------//------------------------------------
        // BRAM read interface                     // Direction, size and description
        //-----------------------------------------//------------------------------------
        .o_bram_addr        ( bram_addr         ), // [O][A]   BRAM read address
        .i_bram_rdata       ( bram_rdata        ), // [I][D]   BRAM read data (1-cy lat)
        .o_bram_wdata       ( bram_wdata        ), // [O][D]   BRAM write data (unused)
        .o_bram_ena         ( bram_ena          ), // [O][1]   BRAM chip-enable
        .o_bram_wena        ( bram_wena         ), // [O][B]   BRAM byte write-enable
        //-----------------------------------------//------------------------------------
        // FIFO write interface                    // Direction, size and description
        //-----------------------------------------//------------------------------------
        .o_fifo_wena        ( fifo_wena         ), // [O][1]   FIFO write enable
        .o_fifo_wdat        ( fifo_wdat         ), // [O][D]   FIFO write data
        .i_fifo_full        ( fifo_full         ));// [I][1]   FIFO full flag

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // (none)

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    // Clock generation — 100 MHz
    initial forever #(CLK_HALF) clk = ~clk;

    // Timeout watchdog
    initial begin : WATCHDOG
        #5ms;
        $display("[TB][ERROR] Simulation timed out at %t", $realtime());
        $finish();
    end : WATCHDOG

    // Behavioral BRAM — 1-cycle read latency
    always_ff @(posedge clk) begin : BRAM_MODEL
        if (bram_ena)
            bram_rdata <= bram_model[bram_addr];
    end : BRAM_MODEL

    // Behavioral FIFO — captures writes, manages full flag.
    // `always` (not `always_ff`) because the test sequences below force
    // fifo_full from procedural code to exercise back-pressure paths; SV
    // LRM forbids multi-drive of an always_ff'd variable and vopt-7061
    // trips on it.
    always @(posedge clk) begin : FIFO_MODEL
        if (!rst_n) begin
            fifo_full <= 1'b0;
        end
        else begin
            if (fifo_wena)
                fifo_queue.push_back(fifo_wdat);
            if (force_fifo_full)
                fifo_full <= 1'b1;
            else
                fifo_full <= (fifo_queue.size() >= FIFO_DEPTH - 1);
        end
    end : FIFO_MODEL

    //-----------------------------------------------------------------------------------
    // Helper tasks
    //-----------------------------------------------------------------------------------

    // Set all stimulus signals to their idle state
    task automatic t_idle_all();
        arm             = 1'b0;
        force_fifo_full = 1'b0;
    endtask : t_idle_all

    // Assert async reset for 5 cycles, then release
    task automatic t_apply_reset();
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    endtask : t_apply_reset

    // Pre-load BRAM model: bram_model[i] = base + i
    task automatic t_load_bram(input bit [D-1:0] base);
        for (int i = 0; i < (1 << A); i++)
            bram_model[i] = D'(base + i);
    endtask : t_load_bram

    // Empty the behavioral FIFO and release backpressure
    task automatic t_clear_fifo();
        fifo_queue.delete();
        fifo_full       = 1'b0;
        force_fifo_full = 1'b0;
    endtask : t_clear_fifo

    // Arm the DUT, wait for all N words to be written, then deassert arm.
    // Returns elapsed clock cycles.
    task automatic t_arm_and_wait(output int cycles);
        int write_count;
        cycles      = 0;
        write_count = 0;
        @(posedge clk);
        arm = 1'b1;
        while (write_count < N) begin
            @(posedge clk);
            cycles++;
            if (fifo_wena) write_count++;
            if (cycles > N * 20) begin
                $display("[TEST %0d][ERROR] Transfer stalled after %0d cycles at %t",
                         test_number, cycles, $realtime());
                break;
            end
        end
        // Allow DONE → IDLE transition
        repeat (2) @(posedge clk);
        cycles += 2;
        arm = 1'b0;
        @(posedge clk);
    endtask : t_arm_and_wait

    // Verify FIFO queue contains exactly N entries matching bram_model[0..N-1]
    task automatic t_verify_fifo(input bit [D-1:0] base, input string ctx);
        int sz;
        sz = fifo_queue.size();
        if (sz !== N) begin
            fail_count++;
            $display("[TEST %0d][FAIL] FIFO depth=%0d expected=%0d %s at %t",
                     test_number, sz, N, ctx, $realtime());
        end
        else begin
            pass_count++;
            $display("[TEST %0d][PASS] FIFO depth=%0d (correct) %s at %t",
                     test_number, sz, ctx, $realtime());
        end
        for (int i = 0; i < N && i < sz; i++) begin
            bit [D-1:0] exp_val;
            bit [D-1:0] got_val;
            exp_val = D'(base + i);
            got_val = fifo_queue[i];
            if (got_val === exp_val) begin
                pass_count++;
                $display("[TEST %0d][PASS] FIFO[%0d] got=0x%08x exp=0x%08x %s",
                         test_number, i, got_val, exp_val, ctx);
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] FIFO[%0d] got=0x%08x exp=0x%08x %s",
                         test_number, i, got_val, exp_val, ctx);
            end
        end
    endtask : t_verify_fifo

    //-----------------------------------------------------------------------------------
    // Main stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("bram_to_fifo.vcd");
        $dumpvars(0, bram_to_fifo_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        t_idle_all();
        t_clear_fifo();
        t_load_bram(32'hBEEF_0000);
        t_apply_reset();

        //===============================================================================
        // TEST 1 — Full transfer: arm, transfer all N entries, verify order and data
        //===============================================================================
        test_number = 1;
        $display("\n[TEST 1] Full transfer (%0d entries)", N);
        begin
            int cycles;
            t_clear_fifo();
            t_arm_and_wait(cycles);
            $display("[TEST 1][INFO] Completed in %0d cycles", cycles);
            t_verify_fifo(32'hBEEF_0000, "(full transfer)");
        end

        //===============================================================================
        // TEST 2 — Backpressure mid-transfer: verify no data loss
        //===============================================================================
        test_number = 2;
        $display("\n[TEST 2] Backpressure mid-transfer");
        begin
            int wc;
            bit bp_done;
            t_clear_fifo();
            t_load_bram(32'hCAFE_0000);
            t_apply_reset();
            @(posedge clk);
            arm = 1'b1;
            wc  = 0;
            bp_done = 1'b0;  // one-shot: only assert backpressure once
            while (wc < N) begin
                @(posedge clk);
                if (fifo_wena) wc++;
                if (wc == N / 2 && !bp_done) begin
                    $display("[TEST 2][INFO] Asserting backpressure at write %0d", wc);
                    force_fifo_full = 1'b1;
                    fifo_full       = 1'b1;
                    repeat (10) @(posedge clk);
                    force_fifo_full = 1'b0;
                    fifo_full       = 1'b0;
                    bp_done         = 1'b1;
                    $display("[TEST 2][INFO] Releasing backpressure");
                end
                if (wc >= N) break;
                if ($time > 200_000) begin
                    $display("[TEST 2][ERROR] Timed out at %t", $realtime());
                    break;
                end
            end
            // Drop arm immediately to keep the DUT from auto-rearming (S_IDLE
            // re-enters S_PREFETCH if i_arm is still high), which would
            // double the FIFO count and trip the depth check below.
            arm = 1'b0;
            repeat (4) @(posedge clk);
            t_verify_fifo(32'hCAFE_0000, "(backpressure)");
        end

        //===============================================================================
        // TEST 3 — Abort mid-transfer and re-arm from address 0
        //===============================================================================
        test_number = 3;
        $display("\n[TEST 3] Abort and re-arm");
        begin
            int cycles;
            t_clear_fifo();
            t_load_bram(32'hDEAD_0000);
            t_apply_reset();
            @(posedge clk);
            arm = 1'b1;
            repeat (6) @(posedge clk);
            arm = 1'b0;
            $display("[TEST 3][INFO] Aborted: %0d FIFO entries queued at %t",
                     fifo_queue.size(), $realtime());
            repeat (4) @(posedge clk);
            t_clear_fifo();
            t_apply_reset();
            t_arm_and_wait(cycles);
            $display("[TEST 3][INFO] Re-arm completed in %0d cycles", cycles);
            t_verify_fifo(32'hDEAD_0000, "(re-arm)");
        end

        //===============================================================================
        // TEST 4 — o_bram_wdata tied to zero, o_bram_wena tied to zero
        //===============================================================================
        test_number = 4;
        $display("\n[TEST 4] BRAM write-side tie-offs");
        begin
            t_clear_fifo();
            t_load_bram(32'h1234_0000);
            t_apply_reset();
            @(posedge clk);
            arm = 1'b1;
            repeat (5) @(posedge clk);
            if (bram_wdata === {D{1'b0}}) begin
                pass_count++;
                $display("[TEST %0d][PASS] o_bram_wdata=0x%08x (tied zero)", test_number, bram_wdata);
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_bram_wdata=0x%08x (expected zero)", test_number, bram_wdata);
            end
            if (bram_wena === {B{1'b0}}) begin
                pass_count++;
                $display("[TEST %0d][PASS] o_bram_wena=0x%0x (tied zero)", test_number, bram_wena);
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_bram_wena=0x%0x (expected zero)", test_number, bram_wena);
            end
            begin
                int wc;
                wc = 0;
                while (wc < N) begin
                    @(posedge clk);
                    if (fifo_wena) wc++;
                    if (wc > N * 20) break;
                end
            end
            repeat (4) @(posedge clk);
            arm = 1'b0;
            @(posedge clk);
        end

        //===============================================================================
        // TEST 5 — Back-to-back transfers
        //===============================================================================
        test_number = 5;
        $display("\n[TEST 5] Back-to-back transfers");
        begin
            int cycles;
            for (int t = 0; t < 3; t++) begin
                bit [D-1:0] base;
                base = D'(32'hF000_0000 + t * 32'h0100_0000);
                t_clear_fifo();
                t_load_bram(base);
                t_apply_reset();
                t_arm_and_wait(cycles);
                $display("[TEST 5][INFO] Run %0d completed in %0d cycles", t, cycles);
                t_verify_fifo(base, $sformatf("(b2b run %0d)", t));
            end
        end

        //===============================================================================
        // TEST 6 — Worst-case stalling: backpressure after every word
        //===============================================================================
        test_number = 6;
        $display("\n[TEST 6] Backpressure every other word");
        begin
            int wc;
            t_clear_fifo();
            t_load_bram(32'hAAAA_0000);
            t_apply_reset();
            @(posedge clk);
            arm = 1'b1;
            wc  = 0;
            while (wc < N) begin
                @(posedge clk);
                if (fifo_wena) begin
                    wc++;
                    if (wc < N) begin
                        force_fifo_full = 1'b1;
                        fifo_full       = 1'b1;
                        repeat (3) @(posedge clk);
                        force_fifo_full = 1'b0;
                        fifo_full       = 1'b0;
                    end
                end
                if ($time > 500_000) begin
                    $display("[TEST 6][ERROR] Timed out at %t", $realtime());
                    break;
                end
            end
            // Drop arm immediately — same auto-rearm avoidance as TEST 2/7.
            arm = 1'b0;
            repeat (4) @(posedge clk);
            t_verify_fifo(32'hAAAA_0000, "(every-other stall)");
        end

        //===============================================================================
        // TEST 7 — o_busy asserted during transfer; o_done pulses exactly once
        //===============================================================================
        test_number = 7;
        $display("\n[TEST 7] o_busy / o_done status outputs");
        begin
            int busy_deasserted_early;
            int done_pulse_count;
            int wc;
            busy_deasserted_early = 0;
            done_pulse_count      = 0;

            t_clear_fifo();
            t_load_bram(32'h5A5A_0000);
            t_apply_reset();

            // Check o_busy is low before arm
            @(posedge clk);
            if (busy !== 1'b0) begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_busy asserted before i_arm at %t",
                         test_number, $realtime());
            end
            else begin
                pass_count++;
                $display("[TEST %0d][PASS] o_busy deasserted before i_arm", test_number);
            end

            // Arm and monitor busy/done throughout transfer.
            @(posedge clk);
            arm = 1'b1;
            // Wait one cycle so the FSM has actually left S_IDLE before the
            // loop's first !busy check (the FSM samples i_arm via NBA so
            // busy is still 0 on the same cycle arm rises).
            @(posedge clk);
            wc  = 0;
            while (wc < N) begin
                @(posedge clk);
                if (fifo_wena) wc++;
                // o_busy must be high while transfer is in progress
                if (!busy) busy_deasserted_early++;
                // Count o_done pulses
                if (done) done_pulse_count++;
                if (wc > N * 20) break;
            end

            // Drop arm the moment the last fifo_wena fires; the DUT's S_IDLE
            // re-arms immediately if i_arm is still high when the FSM
            // returns from S_DONE, which would re-enter S_PREFETCH on the
            // very next cycle and look like "o_busy still asserted /
            // o_done never pulsed" from the outside.
            arm = 1'b0;

            // Advance one cycle into S_DONE so we can latch the o_done pulse.
            @(posedge clk);
            if (done) done_pulse_count++;

            // One more cycle to land in S_IDLE before checking the idle state.
            @(posedge clk);

            // Check o_busy is low after returning to idle
            if (busy !== 1'b0) begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_busy still asserted after transfer at %t",
                         test_number, $realtime());
            end
            else begin
                pass_count++;
                $display("[TEST %0d][PASS] o_busy deasserted after transfer", test_number);
            end

            if (busy_deasserted_early != 0) begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_busy dropped %0d times during transfer",
                         test_number, busy_deasserted_early);
            end
            else begin
                pass_count++;
                $display("[TEST %0d][PASS] o_busy held high throughout transfer", test_number);
            end

            if (done_pulse_count == 1) begin
                pass_count++;
                $display("[TEST %0d][PASS] o_done pulsed exactly once", test_number);
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] o_done pulsed %0d times (expected 1)",
                         test_number, done_pulse_count);
            end
        end

        //===============================================================================
        // Final report
        //===============================================================================
        repeat (10) @(posedge clk);
        $display("\n========================================================================");
        $display("  RESULTS: %0d passed, %0d failed", pass_count, fail_count);
        $display("========================================================================");
        if (fail_count == 0)
            $display("[TB][PASS] All tests passed at %t", $realtime());
        else
            $display("[TB][FAIL] %0d checks failed at %t", fail_count, $realtime());
        $finish();
    end : STIMULUS

endmodule : bram_to_fifo_tb
`default_nettype wire
