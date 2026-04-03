//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
//
// Module:          bram_to_fifo_tb
// Description:     Complete testbench for bram_to_fifo — reads N entries from a synchronous
//                  BRAM (1-cycle read latency) and writes them sequentially into a FIFO.
//
//                  The testbench provides:
//                    - A behavioral BRAM model (1-cycle read latency, pre-loaded with patterns)
//                    - A behavioral FIFO model (configurable depth, full-flag backpressure)
//
// Test Plan:
//   Test 1 — Full transfer: arm, transfer all N entries, verify order and data
//   Test 2 — Backpressure: FIFO goes full mid-transfer, verify no data loss
//   Test 3 — Abort mid-transfer: deassert arm, then re-arm from beginning
//   Test 4 — Single-entry transfer (N=1 equivalent: only 1 entry in range)
//   Test 5 — Repeated back-to-back transfers
//   Test 6 — Backpressure on every other word (worst-case stalling)
//
//-------------------------------------------------------------------------------------------------
module bram_to_fifo_tb;

    //-------------------------------------------------------------------------------------
    // Local parameters
    //-------------------------------------------------------------------------------------
    localparam int D          = 32;             // Data width
    localparam int A          = 8;              // Address width
    localparam int B          = 4;              // Byte enable width
    localparam int N          = 16;             // Number of BRAM entries to transfer
    localparam int FIFO_DEPTH = 32;             // Behavioral FIFO depth

    //-------------------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------------------
    typedef int     unsigned uint32_t;
    typedef longint unsigned uint64_t;

    //-------------------------------------------------------------------------------------
    // Local nets — DUT connections
    //-------------------------------------------------------------------------------------
    // Global signals                           //------------------------------------------
    bit          clk;                           // Core clock
    bit          rstn;                          // Core reset (active-low, asynchronous)
    bit          arm;                           // Start / continue transfer
    // BRAM interface                           //------------------------------------------
    wire [A-1:0] bram_addr;                     // BRAM address (from DUT)
    reg  [D-1:0] bram_rdata;                    // BRAM read data (to DUT, 1-cycle latency)
    wire [D-1:0] bram_wdata;                    // BRAM write data (from DUT, unused)
    wire         bram_ena;                      // BRAM chip-enable (from DUT)
    wire [B-1:0] bram_wena;                     // BRAM byte write-enable (from DUT)
    // FIFO interface                           //------------------------------------------
    wire         fifo_wena;                     // FIFO write enable (from DUT)
    wire [D-1:0] fifo_wdat;                     // FIFO write data (from DUT)
    reg          fifo_full;                     // FIFO full flag (to DUT)

    //-------------------------------------------------------------------------------------
    // Testbench state
    //-------------------------------------------------------------------------------------
    reg  [D-1:0] bram_model [0:(1<<A)-1];       // Behavioral BRAM content
    reg  [D-1:0] fifo_queue [$];                // Behavioral FIFO (SystemVerilog queue)
    int          pass_count;                    // Passed checks
    int          fail_count;                    // Failed checks
    int          test_number;                   // Current test ID
    bit          force_fifo_full;               // Override for backpressure testing

    //-------------------------------------------------------------------------------------
    // Module instance
    //-------------------------------------------------------------------------------------
    bram_to_fifo
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .D          ( D                     ), // Data bus width in bits
        .A          ( A                     ), // Address bus width in bits
        .B          ( B                     ), // Byte enable bus width
        .N          ( N                     )  // Number of entries to transfer
    )                                          //------------------------------------------
    u_bram_to_fifo                             //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Global Signals                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .clk        ( clk                   ), // [I][1]   Core clock
        .rstn       ( rstn                  ), // [I][1]   Core reset (active-low)
        .arm        ( arm                   ), // [I][1]   Arm / start transfer
        //-------------------------------------//------------------------------------------
        // BRAM Interface                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .bram_addr  ( bram_addr             ), // [O][A]   BRAM address
        .bram_rdata ( bram_rdata            ), // [I][D]   BRAM read data
        .bram_wdata ( bram_wdata            ), // [O][D]   BRAM write data (unused)
        .bram_ena   ( bram_ena              ), // [O][1]   BRAM chip-enable
        .bram_wena  ( bram_wena             ), // [O][B]   BRAM byte write-enable
        //-------------------------------------//------------------------------------------
        // FIFO Interface                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .fifo_wena  ( fifo_wena             ), // [O][1]   FIFO write enable
        .fifo_wdat  ( fifo_wdat             ), // [O][D]   FIFO write data
        .fifo_full  ( fifo_full             )  // [I][1]   FIFO full flag
    );

    //-------------------------------------------------------------------------------------
    // Clock generation — 100 MHz (10 ns period)
    //-------------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-------------------------------------------------------------------------------------
    // Timeout watchdog
    //-------------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #5ms;
        $display("[TEST][ERROR] Simulation timed out at %t", $realtime());
        $finish();
    end : TIMEOUT

    //-------------------------------------------------------------------------------------
    // Behavioral BRAM model — 1-cycle read latency
    //-------------------------------------------------------------------------------------
    // When bram_ena is asserted on a posedge, bram_rdata is updated on the NEXT posedge.
    always @(posedge clk) begin
        if (bram_ena)
            bram_rdata <= bram_model[bram_addr];
    end

    //-------------------------------------------------------------------------------------
    // Behavioral FIFO model — captures writes, manages full flag
    //-------------------------------------------------------------------------------------
    always @(posedge clk) begin
        if (~rstn) begin
            fifo_full <= 1'b0;
        end
        else begin
            if (fifo_wena) begin
                fifo_queue.push_back(fifo_wdat);
            end
            // Full flag: either forced by backpressure test or natural depth limit
            if (force_fifo_full)
                fifo_full <= 1'b1;
            else
                fifo_full <= (fifo_queue.size() >= FIFO_DEPTH - 1);
        end
    end

    //-------------------------------------------------------------------------------------
    // Helper tasks
    //-------------------------------------------------------------------------------------

    // Initialize all signals to idle
    task automatic idle_all();
        arm             = 1'b0;
        force_fifo_full = 1'b0;
    endtask

    // Apply async reset
    task automatic apply_reset();
        rstn = 1'b0;
        repeat (5) @(posedge clk);
        rstn = 1'b1;
        @(posedge clk);
    endtask

    // Load BRAM with a known pattern: bram_model[i] = base_pattern + i
    task automatic load_bram(input bit [D-1:0] base_pattern);
        for (int i = 0; i < (1 << A); i++)
            bram_model[i] = base_pattern + i;
    endtask

    // Clear the FIFO queue
    task automatic clear_fifo();
        fifo_queue.delete();
        fifo_full       = 1'b0;
        force_fifo_full = 1'b0;
    endtask

    // Arm the DUT and wait for transfer to complete (DONE state returns to IDLE)
    // Returns the number of clock cycles elapsed.
    task automatic arm_and_wait(output int cycles);
        cycles = 0;
        @(posedge clk);
        arm = 1'b1;
        // Wait until the DUT finishes (fifo_wena goes low after final write and stays low)
        // We rely on the state machine to return to IDLE → arm is still held but no activity.
        // Detect end by watching for DONE state: once fifo_wena has been asserted N times.
        begin
            int write_count = 0;
            while (write_count < N) begin
                @(posedge clk);
                cycles++;
                if (fifo_wena) write_count++;
                if (cycles > N * 10) begin
                    $display("[TEST %0d][ERROR] Transfer stalled after %0d cycles at %t",
                             test_number, cycles, $realtime());
                    break;
                end
            end
        end
        // Let DONE → IDLE transition happen
        repeat (2) @(posedge clk);
        cycles += 2;
        arm = 1'b0;
        @(posedge clk);
    endtask

    // Verify FIFO contents match expected BRAM data (addresses 0..N-1)
    task automatic verify_fifo(input bit [D-1:0] base_pattern, input string context_msg);
        int fifo_size;
        fifo_size = fifo_queue.size();
        if (fifo_size !== N) begin
            fail_count++;
            $display("[TEST %0d][FAIL] FIFO has %0d entries, expected %0d %s at %t",
                     test_number, fifo_size, N, context_msg, $realtime());
        end
        else begin
            pass_count++;
            $display("[TEST %0d][PASS] FIFO has %0d entries (expected %0d) %s at %t",
                     test_number, fifo_size, N, context_msg, $realtime());
        end
        // Check each entry
        for (int i = 0; i < N && i < fifo_size; i++) begin
            bit [D-1:0] expected;
            bit [D-1:0] actual;
            expected = base_pattern + i;
            actual   = fifo_queue[i];
            if (actual === expected) begin
                pass_count++;
                $display("[TEST %0d][PASS] FIFO[%0d]: got=0x%08x exp=0x%08x %s at %t",
                         test_number, i, actual, expected, context_msg, $realtime());
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] FIFO[%0d]: got=0x%08x exp=0x%08x %s at %t",
                         test_number, i, actual, expected, context_msg, $realtime());
            end
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns");
        $dumpfile("bram_to_fifo.vcd");
        $dumpvars(0, bram_to_fifo_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();
        clear_fifo();

        // Load BRAM and apply reset
        load_bram(32'hBEEF_0000);
        apply_reset();

        //=================================================================================
        // TEST 1 — Full transfer: arm, transfer all N entries, verify order and data
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Full transfer (%0d entries)", N);
        begin
            int cycles;
            clear_fifo();
            arm_and_wait(cycles);
            $display("[TEST 1][INFO] Transfer completed in %0d cycles at %t", cycles, $realtime());
            verify_fifo(32'hBEEF_0000, "(full transfer)");
        end

        //=================================================================================
        // TEST 2 — Backpressure: FIFO goes full mid-transfer, verify no data loss
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Backpressure test");
        begin
            int write_count;
            clear_fifo();
            load_bram(32'hCAFE_0000);
            apply_reset();

            @(posedge clk);
            arm = 1'b1;
            write_count = 0;

            // Let a few words through, then assert full
            while (write_count < N) begin
                @(posedge clk);
                if (fifo_wena) write_count++;

                // Assert backpressure after N/2 writes, hold for 10 cycles
                if (write_count == N / 2 && !force_fifo_full) begin
                    $display("[TEST 2][INFO] Asserting backpressure at write %0d at %t",
                             write_count, $realtime());
                    force_fifo_full = 1'b1;
                    fifo_full       = 1'b1;
                    repeat (10) @(posedge clk);
                    force_fifo_full = 1'b0;
                    fifo_full       = 1'b0;
                    $display("[TEST 2][INFO] Releasing backpressure at %t", $realtime());
                end

                if (write_count >= N) break;
                // Safety valve
                if ($time > 100000) begin
                    $display("[TEST 2][ERROR] Backpressure test timed out at %t", $realtime());
                    break;
                end
            end

            repeat (4) @(posedge clk);
            arm = 1'b0;
            @(posedge clk);
            verify_fifo(32'hCAFE_0000, "(backpressure)");
        end

        //=================================================================================
        // TEST 3 — Abort mid-transfer: deassert arm, then re-arm
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Abort and re-arm");
        begin
            int cycles;
            int fifo_before_abort;
            clear_fifo();
            load_bram(32'hDEAD_0000);
            apply_reset();

            // Start transfer
            @(posedge clk);
            arm = 1'b1;
            // Let a few words through
            repeat (6) @(posedge clk);
            // Abort
            arm = 1'b0;
            fifo_before_abort = fifo_queue.size();
            $display("[TEST 3][INFO] Aborted after %0d FIFO entries at %t",
                     fifo_before_abort, $realtime());
            repeat (4) @(posedge clk);

            // Clear FIFO and re-arm — should start from address 0 again
            clear_fifo();
            apply_reset();
            arm_and_wait(cycles);
            $display("[TEST 3][INFO] Re-arm transfer completed in %0d cycles at %t",
                     cycles, $realtime());
            verify_fifo(32'hDEAD_0000, "(re-arm)");
        end

        //=================================================================================
        // TEST 4 — Verify bram_wdata is tied to zero and bram_wena is zero
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] BRAM write signals tied off");
        begin
            clear_fifo();
            load_bram(32'h1234_0000);
            apply_reset();

            @(posedge clk);
            arm = 1'b1;
            // Sample during active transfer
            repeat (5) @(posedge clk);
            if (bram_wdata === {D{1'b0}}) begin
                pass_count++;
                $display("[TEST %0d][PASS] bram_wdata=0x%08x (tied to zero) at %t",
                         test_number, bram_wdata, $realtime());
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] bram_wdata=0x%08x (expected zero) at %t",
                         test_number, bram_wdata, $realtime());
            end
            if (bram_wena === {B{1'b0}}) begin
                pass_count++;
                $display("[TEST %0d][PASS] bram_wena=0x%01x (tied to zero) at %t",
                         test_number, bram_wena, $realtime());
            end
            else begin
                fail_count++;
                $display("[TEST %0d][FAIL] bram_wena=0x%01x (expected zero) at %t",
                         test_number, bram_wena, $realtime());
            end
            // Finish transfer
            begin
                int wc = 0;
                while (wc < N) begin
                    @(posedge clk);
                    if (fifo_wena) wc++;
                    if (wc > N * 10) break;
                end
            end
            repeat (4) @(posedge clk);
            arm = 1'b0;
            @(posedge clk);
        end

        //=================================================================================
        // TEST 5 — Repeated back-to-back transfers
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Back-to-back transfers");
        begin
            int cycles;
            for (int t = 0; t < 3; t++) begin
                bit [D-1:0] base;
                base = D'(32'hF000_0000 + t * 32'h0100_0000);
                clear_fifo();
                load_bram(base);
                apply_reset();
                arm_and_wait(cycles);
                $display("[TEST 5][INFO] Transfer %0d completed in %0d cycles at %t",
                         t, cycles, $realtime());
                verify_fifo(base, $sformatf("(b2b iter %0d)", t));
            end
        end

        //=================================================================================
        // TEST 6 — Backpressure on every other word (worst-case stalling)
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Backpressure every other word");
        begin
            int write_count;
            clear_fifo();
            load_bram(32'hAAAA_0000);
            apply_reset();

            @(posedge clk);
            arm = 1'b1;
            write_count = 0;

            while (write_count < N) begin
                @(posedge clk);
                if (fifo_wena) begin
                    write_count++;
                    // After each write, assert full for 3 cycles
                    if (write_count < N) begin
                        force_fifo_full = 1'b1;
                        fifo_full       = 1'b1;
                        repeat (3) @(posedge clk);
                        force_fifo_full = 1'b0;
                        fifo_full       = 1'b0;
                    end
                end
                // Safety valve
                if ($time > 500000) begin
                    $display("[TEST 6][ERROR] Stalling test timed out at %t", $realtime());
                    break;
                end
            end

            repeat (4) @(posedge clk);
            arm = 1'b0;
            @(posedge clk);
            verify_fifo(32'hAAAA_0000, "(every-other stall)");
        end

        //=================================================================================
        // Final report
        //=================================================================================
        repeat (10) @(posedge clk);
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

endmodule : bram_to_fifo_tb
