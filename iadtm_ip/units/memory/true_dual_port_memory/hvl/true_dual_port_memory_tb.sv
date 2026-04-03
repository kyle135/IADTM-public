//-------------------------------------------------------------------------------------------------
// Copyright:
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
//
// Module:          true_dual_port_memory_tb
// Description:     Complete testbench for TrueDualPortMemory.
//
// Test Plan:
//   Test 1 — Port A write / Port A read-back
//   Test 2 — Port B write / Port B read-back
//   Test 3 — Port A write / Port B read (cross-port visibility)
//   Test 4 — Port B write / Port A read (cross-port visibility)
//   Test 5 — Simultaneous writes to different addresses from both ports
//   Test 6 — Simultaneous reads from different addresses
//   Test 7 — WRITE_FIRST: simultaneous write+read on same port, same address
//   Test 8 — Read enable gating: arena/brena=0 holds previous output
//   Test 9 — Random stress test: random interleaved operations on both ports
//
//-------------------------------------------------------------------------------------------------
module true_dual_port_memory_tb;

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
    // Port A                                   //------------------------------------------
    bit          aclk;                          // Port A clock
    bit  [A-1:0] aadr;                          // Port A address
    bit          awena;                         // Port A write enable
    bit  [D-1:0] awdat;                         // Port A write data
    bit          arena;                         // Port A read enable
    wire [D-1:0] ardat;                         // Port A read data
    // Port B                                   //------------------------------------------
    bit          bclk;                          // Port B clock
    bit  [A-1:0] badr;                          // Port B address
    bit          bwena;                         // Port B write enable
    bit  [D-1:0] bwdat;                         // Port B write data
    bit          brena;                         // Port B read enable
    wire [D-1:0] brdat;                         // Port B read data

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
    TrueDualPortMemory
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .D          ( D                     ), // Data bus width in bits
        .N          ( N                     ), // Number of RAM entries
        .A          ( A                     )  // Address bus width in bits
    )                                          //------------------------------------------
    u_TrueDualPortMemory                       //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Port A Interface                    // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .aclk       ( aclk                  ), // [I][1]   Port A clock
        .aadr       ( aadr                  ), // [I][A]   Port A address
        .awena      ( awena                 ), // [I][1]   Port A write enable
        .awdat      ( awdat                 ), // [I][D]   Port A write data
        .arena      ( arena                 ), // [I][1]   Port A read enable
        .ardat      ( ardat                 ), // [O][D]   Port A read data
        //-------------------------------------//------------------------------------------
        // Port B Interface                    // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .bclk       ( bclk                  ), // [I][1]   Port B clock
        .badr       ( badr                  ), // [I][A]   Port B address
        .bwena      ( bwena                 ), // [I][1]   Port B write enable
        .bwdat      ( bwdat                 ), // [I][D]   Port B write data
        .brena      ( brena                 ), // [I][1]   Port B read enable
        .brdat      ( brdat                 )  // [O][D]   Port B read data
    );

    //-------------------------------------------------------------------------------------
    // Clock generation — different periods to exercise true dual-clock
    //-------------------------------------------------------------------------------------
    initial forever #5ns  aclk = ~aclk;        // 100 MHz (10 ns period)
    initial forever #7ns  bclk = ~bclk;        //  ~71 MHz (14 ns period)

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
        aadr  = {A{1'b0}};
        awena = 1'b0;
        awdat = {D{1'b0}};
        arena = 1'b0;
        badr  = {A{1'b0}};
        bwena = 1'b0;
        bwdat = {D{1'b0}};
        brena = 1'b0;
    endtask

    // Clear the reference memory
    task automatic clear_ref_mem();
        for (int i = 0; i < N; i++)
            ref_mem[i] = {D{1'b0}};
    endtask

    // Write via Port A and update reference
    task automatic port_a_write(input bit [A-1:0] addr, input bit [D-1:0] data);
        @(posedge aclk);
        aadr  = addr;
        awdat = data;
        awena = 1'b1;
        arena = 1'b0;
        @(posedge aclk);
        awena = 1'b0;
        ref_mem[addr] = data;
    endtask

    // Write via Port B and update reference
    task automatic port_b_write(input bit [A-1:0] addr, input bit [D-1:0] data);
        @(posedge bclk);
        badr  = addr;
        bwdat = data;
        bwena = 1'b1;
        brena = 1'b0;
        @(posedge bclk);
        bwena = 1'b0;
        ref_mem[addr] = data;
    endtask

    // Read via Port A (result available after this task returns)
    task automatic port_a_read(input bit [A-1:0] addr);
        @(posedge aclk);
        aadr  = addr;
        awena = 1'b0;
        arena = 1'b1;
        @(posedge aclk);
        arena = 1'b0;
    endtask

    // Read via Port B (result available after this task returns)
    task automatic port_b_read(input bit [A-1:0] addr);
        @(posedge bclk);
        badr  = addr;
        bwena = 1'b0;
        brena = 1'b1;
        @(posedge bclk);
        brena = 1'b0;
    endtask

    // Check helper — compare actual vs expected, report pass/fail
    task automatic check(
        input string      port_name,
        input bit [A-1:0] addr,
        input bit [D-1:0] actual,
        input bit [D-1:0] expected,
        input string      context_msg = ""
    );
        if (actual === expected) begin
            pass_count++;
            $display("[TEST %0d][PASS] %s addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, port_name, addr, actual, expected, context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] %s addr=0x%04x: got=0x%08x exp=0x%08x %s at %t",
                     test_number, port_name, addr, actual, expected, context_msg, $realtime());
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns");
        $dumpfile("TrueDualPortMemory.vcd");
        $dumpvars(0, true_dual_port_memory_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();
        clear_ref_mem();

        // Wait for memory initialization to settle
        repeat (5) @(posedge aclk);

        //=================================================================================
        // TEST 1 — Port A write / Port A read-back
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Port A write / Port A read-back");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            for (int i = 0; i < 16; i++) begin
                addr = A'(i);
                data = D'($random());
                port_a_write(addr, data);
            end
            // Read back all 16 via Port A
            for (int i = 0; i < 16; i++) begin
                addr = A'(i);
                port_a_read(addr);
                check("PortA", addr, ardat, ref_mem[addr]);
            end
        end

        //=================================================================================
        // TEST 2 — Port B write / Port B read-back
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Port B write / Port B read-back");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            for (int i = 16; i < 32; i++) begin
                addr = A'(i);
                data = D'($random());
                port_b_write(addr, data);
            end
            // Read back all 16 via Port B
            for (int i = 16; i < 32; i++) begin
                addr = A'(i);
                port_b_read(addr);
                check("PortB", addr, brdat, ref_mem[addr]);
            end
        end

        //=================================================================================
        // TEST 3 — Port A write / Port B read (cross-port visibility)
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Port A write / Port B read (cross-port)");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            for (int i = 0; i < 16; i++) begin
                addr = A'(i + 32);
                data = D'($random());
                port_a_write(addr, data);
            end
            // Ensure writes are committed
            repeat (2) @(posedge aclk);
            // Read back via Port B
            for (int i = 0; i < 16; i++) begin
                addr = A'(i + 32);
                port_b_read(addr);
                check("PortB(xport)", addr, brdat, ref_mem[addr], "(written by PortA)");
            end
        end

        //=================================================================================
        // TEST 4 — Port B write / Port A read (cross-port visibility)
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] Port B write / Port A read (cross-port)");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            for (int i = 0; i < 16; i++) begin
                addr = A'(i + 48);
                data = D'($random());
                port_b_write(addr, data);
            end
            // Ensure writes are committed
            repeat (2) @(posedge bclk);
            // Read back via Port A
            for (int i = 0; i < 16; i++) begin
                addr = A'(i + 48);
                port_a_read(addr);
                check("PortA(xport)", addr, ardat, ref_mem[addr], "(written by PortB)");
            end
        end

        //=================================================================================
        // TEST 5 — Simultaneous writes to different addresses
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Simultaneous writes to different addresses");
        begin
            bit [A-1:0] addr_a, addr_b;
            bit [D-1:0] data_a, data_b;
            for (int i = 0; i < 16; i++) begin
                addr_a = A'(i + 64);
                addr_b = A'(i + 80);
                data_a = D'($random());
                data_b = D'($random());
                // Drive both ports at the same simulation time
                fork
                    begin
                        @(posedge aclk);
                        aadr  = addr_a;
                        awdat = data_a;
                        awena = 1'b1;
                        arena = 1'b0;
                        @(posedge aclk);
                        awena = 1'b0;
                    end
                    begin
                        @(posedge bclk);
                        badr  = addr_b;
                        bwdat = data_b;
                        bwena = 1'b1;
                        brena = 1'b0;
                        @(posedge bclk);
                        bwena = 1'b0;
                    end
                join
                ref_mem[addr_a] = data_a;
                ref_mem[addr_b] = data_b;
            end
            // Verify via both ports
            repeat (2) @(posedge aclk);
            for (int i = 0; i < 16; i++) begin
                addr_a = A'(i + 64);
                addr_b = A'(i + 80);
                port_a_read(addr_a);
                check("PortA(simW)", addr_a, ardat, ref_mem[addr_a], "(simul write A)");
                port_b_read(addr_b);
                check("PortB(simW)", addr_b, brdat, ref_mem[addr_b], "(simul write B)");
            end
        end

        //=================================================================================
        // TEST 6 — Simultaneous reads from different addresses
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Simultaneous reads from different addresses");
        begin
            bit [A-1:0] addr_a, addr_b;
            for (int i = 0; i < 8; i++) begin
                addr_a = A'(i);        // Written in Test 1
                addr_b = A'(i + 16);   // Written in Test 2
                fork
                    begin
                        @(posedge aclk);
                        aadr  = addr_a;
                        awena = 1'b0;
                        arena = 1'b1;
                        @(posedge aclk);
                        arena = 1'b0;
                    end
                    begin
                        @(posedge bclk);
                        badr  = addr_b;
                        bwena = 1'b0;
                        brena = 1'b1;
                        @(posedge bclk);
                        brena = 1'b0;
                    end
                join
                check("PortA(simR)", addr_a, ardat, ref_mem[addr_a], "(simul read)");
                check("PortB(simR)", addr_b, brdat, ref_mem[addr_b], "(simul read)");
            end
        end

        //=================================================================================
        // TEST 7 — WRITE_FIRST: write+read same port, same address, same cycle
        //=================================================================================
        test_number = 7;
        $display("\n[TEST 7] WRITE_FIRST: write+read same port, same address");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            // Port A WRITE_FIRST
            for (int i = 0; i < 8; i++) begin
                addr = A'(i + 96);
                data = D'($random());
                @(posedge aclk);
                aadr  = addr;
                awdat = data;
                awena = 1'b1;
                arena = 1'b1;           // Read + Write simultaneous
                @(posedge aclk);
                awena = 1'b0;
                arena = 1'b0;
                ref_mem[addr] = data;
                // ardat should reflect the NEW data (WRITE_FIRST)
                check("PortA(WF)", addr, ardat, data, "(WRITE_FIRST)");
            end
            // Port B WRITE_FIRST
            for (int i = 0; i < 8; i++) begin
                addr = A'(i + 104);
                data = D'($random());
                @(posedge bclk);
                badr  = addr;
                bwdat = data;
                bwena = 1'b1;
                brena = 1'b1;           // Read + Write simultaneous
                @(posedge bclk);
                bwena = 1'b0;
                brena = 1'b0;
                ref_mem[addr] = data;
                // brdat should reflect the NEW data (WRITE_FIRST)
                check("PortB(WF)", addr, brdat, data, "(WRITE_FIRST)");
            end
        end

        //=================================================================================
        // TEST 8 — Read enable gating: output holds when rena=0
        //=================================================================================
        test_number = 8;
        $display("\n[TEST 8] Read enable gating");
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data, held_a, held_b;
            // Write a known value and read it via Port A
            addr = A'(112);
            data = 32'hCAFE_BABE;
            port_a_write(addr, data);
            port_a_read(addr);
            held_a = ardat;
            check("PortA(gate)", addr, ardat, data, "(initial read)");

            // Now read a different address with arena=0 → ardat should hold
            @(posedge aclk);
            aadr  = A'(0);              // Different address
            awena = 1'b0;
            arena = 1'b0;               // Read disabled
            @(posedge aclk);
            check("PortA(hold)", A'(0), ardat, held_a, "(rena=0, should hold)");

            // Same test for Port B
            addr = A'(113);
            data = 32'hDEAD_BEEF;
            port_b_write(addr, data);
            port_b_read(addr);
            held_b = brdat;
            check("PortB(gate)", addr, brdat, data, "(initial read)");

            @(posedge bclk);
            badr  = A'(0);
            bwena = 1'b0;
            brena = 1'b0;
            @(posedge bclk);
            check("PortB(hold)", A'(0), brdat, held_b, "(rena=0, should hold)");
        end

        //=================================================================================
        // TEST 9 — Random stress test: interleaved operations
        //=================================================================================
        test_number = 9;
        $display("\n[TEST 9] Random stress test (%0d operations)", RAND_OPS);
        begin
            bit [A-1:0] addr;
            bit [D-1:0] data;
            // Phase 1: Random writes from both ports
            for (int i = 0; i < RAND_OPS; i++) begin
                addr = A'($random());
                data = D'($random());
                if ($random() % 2 == 0) begin
                    port_a_write(addr, data);
                end
                else begin
                    port_b_write(addr, data);
                end
            end
            // Ensure all writes committed
            repeat (4) @(posedge aclk);
            repeat (4) @(posedge bclk);
            // Phase 2: Read back every location and verify
            $display("[TEST 9] Verifying all %0d memory locations...", N);
            for (int i = 0; i < N; i++) begin
                addr = A'(i);
                // Alternate which port reads
                if (i % 2 == 0) begin
                    port_a_read(addr);
                    check("PortA(rand)", addr, ardat, ref_mem[addr]);
                end
                else begin
                    port_b_read(addr);
                    check("PortB(rand)", addr, brdat, ref_mem[addr]);
                end
            end
        end

        //=================================================================================
        // Final report
        //=================================================================================
        repeat (10) @(posedge aclk);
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

endmodule : true_dual_port_memory_tb
