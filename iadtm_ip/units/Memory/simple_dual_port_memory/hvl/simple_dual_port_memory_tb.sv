//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
//
// Module:          simple_dual_port_memory_tb
// Description:     Complete testbench for simple_dual_port_memory — simple dual-port RAM with
//                  independent write-clock and read-clock domains. One port is write-only,
//                  the other is read-only.
//
// Test Plan:
//   Test 1 — Sequential write / sequential read-back
//   Test 2 — Random write / full read-back sweep
//   Test 3 — Overwrite: write, read, overwrite, verify new value
//   Test 4 — Read-enable gating: rena=0 holds previous output
//   Test 5 — Concurrent write and read to different addresses
//   Test 6 — Random stress test: many random writes then full verification
//
//-------------------------------------------------------------------------------------------------
module simple_dual_port_memory_tb;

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
    // Write interface                          //------------------------------------------
    bit          wclk;                          // Write clock
    bit  [A-1:0] wadr;                          // Write address
    bit          wena;                          // Write enable
    bit  [D-1:0] wdat;                          // Write data
    // Read interface                           //------------------------------------------
    bit          rclk;                          // Read clock
    bit  [A-1:0] radr;                          // Read address
    bit          rena;                          // Read enable
    wire [D-1:0] rdat;                          // Read data (registered)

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
    simple_dual_port_memory
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .D          ( D                     ), // Data bus width in bits
        .N          ( N                     ), // Number of RAM entries
        .A          ( A                     )  // Address bus width in bits
    )                                          //------------------------------------------
    u_SimpleDualPortMemory                     //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Write Interface                     // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .wclk       ( wclk                  ), // [I][1]   Write clock
        .wadr       ( wadr                  ), // [I][A]   Write address
        .wena       ( wena                  ), // [I][1]   Write enable
        .wdat       ( wdat                  ), // [I][D]   Write data
        //-------------------------------------//------------------------------------------
        // Read Interface                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .rclk       ( rclk                  ), // [I][1]   Read clock
        .radr       ( radr                  ), // [I][A]   Read address
        .rena       ( rena                  ), // [I][1]   Read enable
        .rdat       ( rdat                  )  // [O][D]   Read data
    );

    //-------------------------------------------------------------------------------------
    // Clock generation — different periods to exercise dual-clock
    //-------------------------------------------------------------------------------------
    initial forever #5ns  wclk = ~wclk;        // 100 MHz (10 ns period)
    initial forever #7ns  rclk = ~rclk;        //  ~71 MHz (14 ns period)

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
        wadr = {A{1'b0}};
        wena = 1'b0;
        wdat = {D{1'b0}};
        radr = {A{1'b0}};
        rena = 1'b0;
    endtask

    // Clear the reference memory
    task automatic clear_ref_mem();
        for (int i = 0; i < N; i++)
            ref_mem[i] = {D{1'b0}};
    endtask

    // Write via write port and update reference
    task automatic mem_write(input bit [A-1:0] addr, input bit [D-1:0] data);
        @(posedge wclk);
        wadr = addr;
        wdat = data;
        wena = 1'b1;
        @(posedge wclk);
        wena = 1'b0;
        ref_mem[addr] = data;
    endtask

    // Read via read port (registered — result valid after the posedge)
    task automatic mem_read(input bit [A-1:0] addr);
        @(posedge rclk);
        radr = addr;
        rena = 1'b1;
        @(posedge rclk);
        rena = 1'b0;
    endtask

    // Check helper — compare actual vs expected, report pass/fail
    task automatic check(
        input string      context_msg,
        input bit [A-1:0] addr,
        input bit [D-1:0] actual,
        input bit [D-1:0] expected
    );
        if (actual === expected) begin
            pass_count++;
            $display("[TEST %0d][PASS] addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns");
        $dumpfile("simple_dual_port_memory.vcd");
        $dumpvars(0, simple_dual_port_memory_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();
        clear_ref_mem();

        // Wait for memory initialization to settle
        repeat (5) @(posedge wclk);

        //=================================================================================
        // TEST 1 — Sequential write / sequential read-back
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Sequential write / sequential read-back");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            // Write 32 sequential addresses
            for (int i = 0; i < 32; i++) begin
                a = A'(i);
                d = D'(i * 32'hDEAD_0001);
                mem_write(a, d);
            end
            // Allow write to propagate across clock domains
            repeat (4) @(posedge rclk);
            // Read back all 32
            for (int i = 0; i < 32; i++) begin
                a = A'(i);
                mem_read(a);
                check("(seq wr/rd)", a, rdat, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 2 — Random write / full read-back sweep
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Random write / full read-back sweep");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            for (int i = 0; i < 64; i++) begin
                a = A'($random());
                d = D'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            // Read all N locations
            for (int i = 0; i < N; i++) begin
                a = A'(i);
                mem_read(a);
                check("(rand wr)", a, rdat, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 3 — Overwrite: write, read, overwrite, verify new value
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Overwrite test");
        begin
            bit [A-1:0] a;
            bit [D-1:0] d1, d2;
            for (int i = 0; i < 16; i++) begin
                a  = A'(i + 128);
                d1 = D'($random());
                d2 = D'($random());
                // Write first value
                mem_write(a, d1);
                repeat (2) @(posedge rclk);
                mem_read(a);
                check("(first write)", a, rdat, d1);
                // Overwrite with second value
                mem_write(a, d2);
                repeat (2) @(posedge rclk);
                mem_read(a);
                check("(overwrite)", a, rdat, d2);
            end
        end

        //=================================================================================
        // TEST 4 — Read-enable gating: rena=0 holds previous output
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] Read-enable gating");
        begin
            bit [A-1:0] a1, a2;
            bit [D-1:0] d1, d2, held;
            // Write two known values
            a1 = A'(200);
            d1 = 32'hCAFE_BABE;
            a2 = A'(201);
            d2 = 32'hDEAD_BEEF;
            mem_write(a1, d1);
            mem_write(a2, d2);
            repeat (2) @(posedge rclk);
            // Read first address — lock in a value
            mem_read(a1);
            held = rdat;
            check("(initial read)", a1, rdat, d1);
            // Now present a different address with rena=0 — output should hold
            @(posedge rclk);
            radr = a2;
            rena = 1'b0;      // Disabled!
            @(posedge rclk);
            check("(rena=0, hold)", a2, rdat, held);
            // Now read with rena=1 — should get the new address
            mem_read(a2);
            check("(rena=1, new)", a2, rdat, d2);
        end

        //=================================================================================
        // TEST 5 — Concurrent write and read to different addresses
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Concurrent write and read to different addresses");
        begin
            bit [A-1:0] wa, ra;
            bit [D-1:0] wd;
            // Pre-write a known pattern
            for (int i = 0; i < 16; i++) begin
                wa = A'(i + 64);
                wd = D'(32'hA000_0000 + i);
                mem_write(wa, wd);
            end
            repeat (4) @(posedge rclk);
            // Concurrently write new addresses while reading old ones
            for (int i = 0; i < 16; i++) begin
                wa = A'(i + 80);   // New write target
                ra = A'(i + 64);   // Old read target
                wd = D'($random());
                fork
                    begin
                        @(posedge wclk);
                        wadr = wa;
                        wdat = wd;
                        wena = 1'b1;
                        @(posedge wclk);
                        wena = 1'b0;
                    end
                    begin
                        mem_read(ra);
                    end
                join
                ref_mem[wa] = wd;
                check("(concurrent rd)", ra, rdat, ref_mem[ra]);
            end
            // Verify the new writes
            repeat (4) @(posedge rclk);
            for (int i = 0; i < 16; i++) begin
                ra = A'(i + 80);
                mem_read(ra);
                check("(concurrent wr verify)", ra, rdat, ref_mem[ra]);
            end
        end

        //=================================================================================
        // TEST 6 — Random stress test
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Random stress test (%0d operations)", RAND_OPS);
        begin
            bit [A-1:0] a;
            bit [D-1:0] d;
            // Clear reference
            clear_ref_mem();
            // Random writes
            for (int i = 0; i < RAND_OPS; i++) begin
                a = A'($random());
                d = D'($random());
                mem_write(a, d);
            end
            // Allow writes to propagate
            repeat (4) @(posedge rclk);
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

endmodule : simple_dual_port_memory_tb
