//-------------------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
//
// Module:          ecc_memory_tb
// Description:     Complete testbench for ecc_memory — dual-clock memory with SECDED ecc.
//                  Verifies encoder, decoder, single-error correction, and double-error
//                  detection by injecting bit flips directly into the internal memory array.
//
// Test Plan:
//   Test 1 — Basic write / read-back (no errors)
//   Test 2 — Reset clears read register
//   Test 3 — Sequential write / sequential read-back
//   Test 4 — Random write / full read-back sweep
//   Test 5 — Single-bit error injection → sec=1, data corrected
//   Test 6 — Double-bit error injection → ded=1
//   Test 7 — Overall-parity-only flip → sec=1, data unaffected
//   Test 8 — Random stress test with no errors
//
//-------------------------------------------------------------------------------------------------
module ecc_memory_tb;

    //-------------------------------------------------------------------------------------
    // Local parameters
    //-------------------------------------------------------------------------------------
    localparam int N         = 8;               // Data width in bits
    localparam int D         = 256;             // Memory depth (smaller for faster sim)
    localparam int A         = $clog2(D);       // Address width
    localparam int RAND_OPS  = 200;             // Number of random operations in stress test

    //-------------------------------------------------------------------------------------
    // Compile-time Hamming parameter computation (mirrors DUT)
    //-------------------------------------------------------------------------------------
    function automatic int calc_parity_bits(int dw);
        for (int p = 1; /* forever */; p = p + 1)
            if ((1 << p) >= dw + p + 1) return p;
    endfunction

    localparam int P  = calc_parity_bits(N);    // Hamming parity bits
    localparam int C  = N + P + 1;              // Total codeword width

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
    bit          wrst;                          // Write reset (active-high)
    bit  [A-1:0] wadr;                          // Write address
    bit          wena;                          // Write enable
    bit  [N-1:0] wdata;                         // Write data
    // Read interface                           //------------------------------------------
    bit          rclk;                          // Read clock
    bit          rrst;                          // Read reset (active-high)
    bit  [A-1:0] radr;                          // Read address
    bit          rena;                          // Read enable
    wire [N-1:0] rdata;                         // Read data (corrected)
    // ecc status                               //------------------------------------------
    wire         sec;                           // Single Error Corrected
    wire         ded;                           // Double Error Detected

    //-------------------------------------------------------------------------------------
    // Testbench state
    //-------------------------------------------------------------------------------------
    bit  [N-1:0] ref_mem [0:D-1];              // Reference memory model
    int          pass_count;                    // Passed checks
    int          fail_count;                    // Failed checks
    int          test_number;                   // Current test ID

    //-------------------------------------------------------------------------------------
    // Module instance
    //-------------------------------------------------------------------------------------
    ecc_memory
    #(  //-------------------------------------//------------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//------------------------------------------
        .N          ( N                     ), // Data width in bits
        .D          ( D                     ), // Memory depth
        .A          ( A                     )  // Address width in bits
    )                                          //------------------------------------------
    u_ECCMemory                                //------------------------------------------
    (   //-------------------------------------//------------------------------------------
        // Write Interface                     // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .wclk       ( wclk                  ), // [I][1]   Write clock
        .wrst       ( wrst                  ), // [I][1]   Write reset (active-high)
        .wadr       ( wadr                  ), // [I][A]   Write address
        .wena       ( wena                  ), // [I][1]   Write enable
        .wdata      ( wdata                 ), // [I][N]   Write data
        //-------------------------------------//------------------------------------------
        // Read Interface                      // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .rclk       ( rclk                  ), // [I][1]   Read clock
        .rrst       ( rrst                  ), // [I][1]   Read reset (active-high)
        .radr       ( radr                  ), // [I][A]   Read address
        .rena       ( rena                  ), // [I][1]   Read enable
        .rdata      ( rdata                 ), // [O][N]   Read data (corrected)
        //-------------------------------------//------------------------------------------
        // ecc Status                          // Direction, size and descriptions
        //-------------------------------------//------------------------------------------
        .sec        ( sec                   ), // [O][1]   Single Error Corrected
        .ded        ( ded                   )  // [O][1]   Double Error Detected
    );

    //-------------------------------------------------------------------------------------
    // Clock generation — different periods for dual-clock
    //-------------------------------------------------------------------------------------
    initial forever #5ns  wclk = ~wclk;        // 100 MHz (10 ns period)
    initial forever #7ns  rclk = ~rclk;        //  ~71 MHz (14 ns period)

    //-------------------------------------------------------------------------------------
    // Timeout watchdog
    //-------------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #10ms;
        $display("[TEST][ERROR] Simulation timed out at %t", $realtime());
        $finish();
    end : TIMEOUT

    //-------------------------------------------------------------------------------------
    // Helper tasks
    //-------------------------------------------------------------------------------------

    // Initialize all signals to idle
    task automatic idle_all();
        wrst  = 1'b0;
        wadr  = {A{1'b0}};
        wena  = 1'b0;
        wdata = {N{1'b0}};
        rrst  = 1'b0;
        radr  = {A{1'b0}};
        rena  = 1'b0;
    endtask

    // Clear the reference memory
    task automatic clear_ref_mem();
        for (int i = 0; i < D; i++)
            ref_mem[i] = {N{1'b0}};
    endtask

    // Apply resets (active-high)
    task automatic apply_reset();
        wrst = 1'b1;
        rrst = 1'b1;
        repeat (5) @(posedge wclk);
        repeat (5) @(posedge rclk);
        wrst = 1'b0;
        rrst = 1'b0;
        @(posedge wclk);
        @(posedge rclk);
    endtask

    // Write via write port and update reference
    task automatic mem_write(input bit [A-1:0] addr, input bit [N-1:0] data);
        @(posedge wclk);
        wadr  = addr;
        wdata = data;
        wena  = 1'b1;
        @(posedge wclk);
        wena  = 1'b0;
        ref_mem[addr] = data;
    endtask

    // Read via read port (registered — result valid after posedge)
    task automatic mem_read(input bit [A-1:0] addr);
        @(posedge rclk);
        radr = addr;
        rena = 1'b1;
        @(posedge rclk);
        rena = 1'b0;
        // Need one more cycle for combinational decoder to settle on registered codeword
        @(posedge rclk);
    endtask

    // Check data helper
    task automatic check_data(
        input string      context_msg,
        input bit [A-1:0] addr,
        input bit [N-1:0] actual,
        input bit [N-1:0] expected
    );
        if (actual === expected) begin
            pass_count++;
            $display("[TEST %0d][PASS] addr=0x%04x: got=0x%02x exp=0x%02x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] addr=0x%04x: got=0x%02x exp=0x%02x %s at %t",
                     test_number, addr, actual, expected, context_msg, $realtime());
        end
    endtask

    // Check ecc status flags
    task automatic check_ecc(
        input string context_msg,
        input bit    actual_sec,
        input bit    expected_sec,
        input bit    actual_ded,
        input bit    expected_ded
    );
        if (actual_sec === expected_sec && actual_ded === expected_ded) begin
            pass_count++;
            $display("[TEST %0d][PASS] sec=%0b(exp %0b) ded=%0b(exp %0b) %s at %t",
                     test_number, actual_sec, expected_sec, actual_ded, expected_ded,
                     context_msg, $realtime());
        end
        else begin
            fail_count++;
            $display("[TEST %0d][FAIL] sec=%0b(exp %0b) ded=%0b(exp %0b) %s at %t",
                     test_number, actual_sec, expected_sec, actual_ded, expected_ded,
                     context_msg, $realtime());
        end
    endtask

    //-------------------------------------------------------------------------------------
    // Main stimulus
    //-------------------------------------------------------------------------------------
    initial begin
        // Setup
        $timeformat(-9, 3, " ns");
        $dumpfile("ecc_memory.vcd");
        $dumpvars(0, ecc_memory_tb);
        $dumpon;

        pass_count = 0;
        fail_count = 0;
        idle_all();
        clear_ref_mem();
        apply_reset();

        //=================================================================================
        // TEST 1 — Basic write / read-back (no errors)
        //=================================================================================
        test_number = 1;
        $display("\n[TEST 1] Basic write / read-back (no errors)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            // Write a few known values
            a = A'(0); d = 8'hA5;
            mem_write(a, d);
            a = A'(1); d = 8'h5A;
            mem_write(a, d);
            a = A'(2); d = 8'hFF;
            mem_write(a, d);
            a = A'(3); d = 8'h00;
            mem_write(a, d);
            // Allow writes to propagate
            repeat (4) @(posedge rclk);
            // Read back
            for (int i = 0; i < 4; i++) begin
                a = A'(i);
                mem_read(a);
                check_data("(basic)", a, rdata, ref_mem[a]);
                check_ecc("(no error)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 2 — Reset clears read register
        //=================================================================================
        test_number = 2;
        $display("\n[TEST 2] Reset clears read register");
        begin
            // Read a known non-zero location
            mem_read(A'(0));
            // Now assert read reset
            @(posedge rclk);
            rrst = 1'b1;
            @(posedge rclk);
            @(posedge rclk);
            // rdata should be zero after reset (internal read_cw is cleared)
            // Note: sec/ded are combinational on read_cw, so they reflect the zeroed codeword
            $display("[TEST 2][INFO] After rrst=1: rdata=0x%02x at %t", rdata, $realtime());
            rrst = 1'b0;
            @(posedge rclk);
        end

        //=================================================================================
        // TEST 3 — Sequential write / sequential read-back
        //=================================================================================
        test_number = 3;
        $display("\n[TEST 3] Sequential write / sequential read-back");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            for (int i = 0; i < 32; i++) begin
                a = A'(i + 10);
                d = N'(i * 7 + 3);
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            for (int i = 0; i < 32; i++) begin
                a = A'(i + 10);
                mem_read(a);
                check_data("(seq)", a, rdata, ref_mem[a]);
                check_ecc("(seq, no err)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 4 — Random write / full read-back sweep
        //=================================================================================
        test_number = 4;
        $display("\n[TEST 4] Random write / full read-back sweep");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            for (int i = 0; i < 64; i++) begin
                a = A'($random());
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            for (int i = 0; i < D; i++) begin
                a = A'(i);
                mem_read(a);
                check_data("(rand)", a, rdata, ref_mem[a]);
                check_ecc("(rand, no err)", sec, 1'b0, ded, 1'b0);
            end
        end

        //=================================================================================
        // TEST 5 — Single-bit error injection → sec=1, data corrected
        //=================================================================================
        test_number = 5;
        $display("\n[TEST 5] Single-bit error injection (SEC)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            // Write known values
            for (int i = 0; i < 8; i++) begin
                a = A'(i + 100);
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            // Inject single-bit errors by flipping one bit in the stored codeword
            for (int i = 0; i < 8; i++) begin
                a = A'(i + 100);
                // Flip bit position (i % C) in the stored codeword
                codeword = u_ECCMemory.mem[a];
                codeword[i % C] = ~codeword[i % C];
                // Force the corrupted codeword back into memory
                u_ECCMemory.mem[a] = codeword;
                // Read — should correct the error
                mem_read(a);
                check_data("(SEC corrected)", a, rdata, ref_mem[a]);
                check_ecc("(SEC flag)", sec, 1'b1, ded, 1'b0);
                // Restore the correct codeword for later tests
                // Re-write to fix memory
                mem_write(a, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 6 — Double-bit error injection → ded=1
        //=================================================================================
        test_number = 6;
        $display("\n[TEST 6] Double-bit error injection (DED)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            int bit0, bit1;
            // Write known values
            for (int i = 0; i < 4; i++) begin
                a = A'(i + 120);
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            // Inject double-bit errors
            for (int i = 0; i < 4; i++) begin
                a = A'(i + 120);
                codeword = u_ECCMemory.mem[a];
                // Flip two different bit positions
                bit0 = (i * 2) % C;
                bit1 = (i * 2 + 1) % C;
                codeword[bit0] = ~codeword[bit0];
                codeword[bit1] = ~codeword[bit1];
                u_ECCMemory.mem[a] = codeword;
                // Read — should detect uncorrectable error
                mem_read(a);
                check_ecc("(DED flag)", sec, 1'b0, ded, 1'b1);
                $display("[TEST %0d][INFO] DED: addr=0x%04x, flipped bits %0d and %0d at %t",
                         test_number, a, bit0, bit1, $realtime());
                // Restore
                mem_write(a, ref_mem[a]);
            end
        end

        //=================================================================================
        // TEST 7 — Overall-parity-only flip → sec=1, data unaffected
        //=================================================================================
        test_number = 7;
        $display("\n[TEST 7] Overall-parity-only flip (SEC, no data impact)");
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            reg [C-1:0] codeword;
            a = A'(130);
            d = 8'hAB;
            mem_write(a, d);
            repeat (4) @(posedge rclk);
            // Flip only the overall parity bit (position 0)
            codeword    = u_ECCMemory.mem[a];
            codeword[0] = ~codeword[0];
            u_ECCMemory.mem[a] = codeword;
            // Read — syndrome should be 0, overall parity mismatch → sec=1
            mem_read(a);
            check_data("(parity-only)", a, rdata, ref_mem[a]);
            check_ecc("(parity-only SEC)", sec, 1'b1, ded, 1'b0);
            // Restore
            mem_write(a, ref_mem[a]);
        end

        //=================================================================================
        // TEST 8 — Random stress test (no errors)
        //=================================================================================
        test_number = 8;
        $display("\n[TEST 8] Random stress test (%0d operations, no errors)", RAND_OPS);
        begin
            bit [A-1:0] a;
            bit [N-1:0] d;
            // Clear reference and re-initialize
            clear_ref_mem();
            for (int i = 0; i < RAND_OPS; i++) begin
                a = A'($random());
                d = N'($random());
                mem_write(a, d);
            end
            repeat (4) @(posedge rclk);
            $display("[TEST 8] Verifying all %0d memory locations...", D);
            for (int i = 0; i < D; i++) begin
                a = A'(i);
                mem_read(a);
                check_data("(stress)", a, rdata, ref_mem[a]);
                check_ecc("(stress, no err)", sec, 1'b0, ded, 1'b0);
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

endmodule : ecc_memory_tb
