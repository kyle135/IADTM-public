//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
//
// Module:          SimpleMemory_tb
// Description:     Complete testbench for SimpleMemory — single-port RAM with combinational
//                  (asynchronous) read and synchronous write, with active-low async reset.
//
// Test Plan:
//   Test 1 — Reset initializes memory to zero
//   Test 2 — Sequential write / combinational read-back
//   Test 3 — Random write / full read-back sweep
//   Test 4 — Overwrite: write, verify, overwrite, verify new value
//   Test 5 — Write-enable gating: wena=0 must not alter memory
//   Test 6 — Random stress test: many random writes then full verification
//
//-------------------------------------------------------------------------------------------------
module SimpleMemory_tb;

    //-------------------------------------------------------------------------------------
    // Local parameters
    //-------------------------------------------------------------------------------------
    localparam int D         = 32;              // Data width
    localparam int N         = 256;             // Memory depth (smaller for faster sim)
    localparam int A         = $clog2(N);       // Address width
    localparam int RAND_OPS  = 500;             // Number of random operations in stress test

    //-------------------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------------------
    typedef int     unsigned uint32_t;
    typedef longint unsigned uint64_t;

    //-------------------------------------------------------------------------------------
    // Local nets — DUT connections
    //-------------------------------------------------------------------------------------
    bit          clk;                           // Core clock
    bit          rstn;                          // Core reset (active-low, asynchronous)
    bit  [A-1:0] addr;                          // Address (shared read/write)
    bit          wena;                          // Write enable
    bit  [D-1:0] wdat;                          // Write data
    bit          rena;                          // Read enable (unused by DUT)
    wire [D-1:0] rdat;                          // Read data (combinational)

    //-------------------------------------------------------------------------------------
    // Testbench state
    //-------------------------------------------------------------------------------------
    bit  [D-1:0] ref_mem [0:N-1];              // Reference memory model
    int          pass_count;                    // Passed checks
    int          fail_count;                    // Failed checks
    int          test_number;                   // Current test ID

    //-------------------------------------------------------------------------------------
    // Module instance
    //-------------------------------------------------------------------------------------
    SimpleMemory
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .D          ( D                     ), // Data bus width in bits
        .N          ( N                     ), // Number of RAM entries
        .A          ( A                     )  // Address bus width in bits
    )                                          //------------------------------------------
    u_SimpleMemory                             //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Global Signals                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .clk        ( clk                   ), // [I][1]   Core clock
        .rstn       ( rstn                  ), // [I][1]   Core reset (active-low)
        //-------------------------------------//------------------------------------------
        // RAM Interface                       // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .addr       ( addr                  ), // [I][A]   Address
        .wena       ( wena                  ), // [I][1]   Write enable
        .wdat       ( wdat                  ), // [I][D]   Write data
        .rena       ( rena                  ), // [I][1]   Read enable (unused)
        .rdat       ( rdat                  )  // [O][D]   Read data (combinational)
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
    // Helper tasks
    //-------------------------------------------------------------------------------------

    // Initialize all signals to idle
    task automatic idle_all();
        addr = {A{1'b0}};
        wena = 1'b0;
        wdat = {D{1'b0}};
        rena = 1'b0;
    endtask

    // Clear the reference memory
    task automatic clear_ref_mem();
        for (int i = 0; i < N; i++)
            ref_mem[i] = {D{1'b0}};
    endtask

    // Apply reset (active-low, asynchronous)
    task automatic apply_reset();
        rstn = 1'b0;
        repeat (5) @(posedge clk);
        rstn = 1'b1;
        @(posedge clk);
    endtask

    // Synchronous write: sets up signals and lets the write take effect
    task automatic mem_write(input bit [A-1:0] a, input bit [D-1:0] d);
        @(posedge clk);
        addr = a;
        wdat = d;
        wena = 1'b1;
        @(posedge clk);
        wena = 1'b0;
        ref_mem[a] = d;
    endtask

    // Combinational read: drive address, let comb path settle, then sample
    task automatic mem_read(input bit [A-1:0] a);
        addr = a;
        rena = 1'b1;
        #1;  // Allow combinational path to settle
    endtask

    // Check helper — compare actual vs expected, report pass/fail
    task automatic check(
        input string      context_msg,
        input bit [A-1:0] a,
        input bit [D-1:0] actual,
        input bit [D-1:0] expected
    );
        if (actual === expected) begin
            pass_count++;
            $display("[TEST %0d][PASS] addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, a, actual, expected, context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, a, actual, expected, context_msg, $realtime());
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns");
        $dumpfile("SimpleMemory.vcd");
        $dumpvars(0, SimpleMemory_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();

        //=================================================================================
        // TEST 1 — Reset initializes memory to zero
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Reset initializes memory to zero");
        begin
            clear_ref_mem();
            apply_reset();
            // Read several locations — all should be zero
            for (int i = 0; i < 16; i++) begin
                mem_read(A'(i));
                check("(post-reset)", A'(i), rdat, {D{1'b0}});
            end
        end

        //=================================================================================
        // TEST 2 — Sequential write / combinational read-back
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Sequential write / combinational read-back");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            for (int i = 0; i < 32; i++) begin
                a = A'(i);
                d = D'(i * 32'hDEAD_0001);
                mem_write(a, d);
            end
            // Read back all 32 — combinational, so result is immediate
            for (int i = 0; i < 32; i++) begin
                a = A'(i);
                mem_read(a);
                check("(seq wr/rd)", a, rdat, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 3 — Random write / full read-back sweep
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Random write / full read-back sweep");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            for (int i = 0; i < 64; i++) begin
                a = A'($random());
                d = D'($random());
                mem_write(a, d);
            end
            // Read all N locations
            for (int i = 0; i < N; i++) begin
                a = A'(i);
                mem_read(a);
                check("(rand wr)", a, rdat, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 4 — Overwrite: write, verify, overwrite, verify new value
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] Overwrite test");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d1, d2;
            for (int i = 0; i < 16; i++) begin
                a  = A'(i + 128);
                d1 = D'($random());
                d2 = D'($random());
                // Write first value
                mem_write(a, d1);
                mem_read(a);
                check("(first write)", a, rdat, d1);
                // Overwrite with second value
                mem_write(a, d2);
                mem_read(a);
                check("(overwrite)", a, rdat, d2);
            end
        end

        //=================================================================================
        // TEST 5 — Write-enable gating: wena=0 must not alter memory
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Write-enable gating");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d_orig, d_bad;
            a      = A'(200);
            d_orig = 32'hCAFE_BABE;
            d_bad  = 32'hBAD0_DEAD;
            // Write a known value
            mem_write(a, d_orig);
            mem_read(a);
            check("(before gate)", a, rdat, d_orig);
            // Attempt write with wena=0
            @(posedge clk);
            addr = a;
            wdat = d_bad;
            wena = 1'b0;  // Disabled!
            @(posedge clk);
            // Original value should still be present
            mem_read(a);
            check("(wena=0)", a, rdat, d_orig);
        end

        //=================================================================================
        // TEST 6 — Random stress test
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Random stress test (%0d operations)", RAND_OPS);
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            // Reset to clean state
            apply_reset();
            clear_ref_mem();
            // Random writes
            for (int i = 0; i < RAND_OPS; i++) begin
                a = A'($random());
                d = D'($random());
                mem_write(a, d);
            end
            // Read back every location and verify
            $display("[TEST 6] Verifying all %0d memory locations...", N);
            for (int i = 0; i < N; i++) begin
                a = A'(i);
                mem_read(a);
                check("(stress)", a, rdat, ref_mem[a]);
            end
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

endmodule : SimpleMemory_tb
