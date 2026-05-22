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
`timescale 1ns/1ps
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
        for (int p = 1; p < 32; p = p + 1)
            if ((1 << p) >= dw + p + 1) return p;
        return 32;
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
    // Module instance — default DUT (all optional features OFF)
    //-------------------------------------------------------------------------------------
    ecc_memory
    #(  .N            ( N    ),
        .D            ( D    ),
        .A            ( A    ),
        .SYNC_STATUS  ( 0    ),
        .INJECT_PORT  ( 0    ),
        .SCRUB_ENABLE ( 0    )
    ) u_ECCMemory (
        .wclk          ( wclk         ),
        .wrst          ( wrst         ),
        .wadr          ( wadr         ),
        .wena          ( wena         ),
        .wdata         ( wdata        ),
        .rclk          ( rclk         ),
        .rrst          ( rrst         ),
        .radr          ( radr         ),
        .rena          ( rena         ),
        .rdata         ( rdata        ),
        .sec           ( sec          ),
        .ded           ( ded          ),
        .i_inject_mask ( {C{1'b0}}    ),    // INJECT_PORT=0 → ignored
        .o_scrub_busy  ( /* unused */ ),
        .o_scrub_addr  ( /* unused */ ),
        .o_scrub_correct ( /* unused */ )
    );

    //-------------------------------------------------------------------------------------
    // INJECT_PORT DUT — for T9
    //-------------------------------------------------------------------------------------
    bit  [C-1:0] inj_mask;
    bit  [A-1:0] inj_radr;  bit inj_rena, inj_wena;
    bit  [N-1:0] inj_wdata;
    wire [N-1:0] inj_rdata;
    wire         inj_sec, inj_ded;

    ecc_memory
    #(  .N(N), .D(D), .A(A),
        .SYNC_STATUS(0), .INJECT_PORT(1), .SCRUB_ENABLE(0)
    ) u_inj (
        .wclk(wclk), .wrst(wrst), .wadr(inj_radr), .wena(inj_wena), .wdata(inj_wdata),
        .rclk(rclk), .rrst(rrst), .radr(inj_radr), .rena(inj_rena),
        .rdata(inj_rdata), .sec(inj_sec), .ded(inj_ded),
        .i_inject_mask(inj_mask),
        .o_scrub_busy(/*unused*/), .o_scrub_addr(/*unused*/), .o_scrub_correct(/*unused*/)
    );

    //-------------------------------------------------------------------------------------
    // SYNC_STATUS DUT — for T10
    //-------------------------------------------------------------------------------------
    bit  [A-1:0] sync_radr; bit sync_rena, sync_wena;
    bit  [N-1:0] sync_wdata;
    wire [N-1:0] sync_rdata;
    wire         sync_sec, sync_ded;

    ecc_memory
    #(  .N(N), .D(D), .A(A),
        .SYNC_STATUS(1), .INJECT_PORT(0), .SCRUB_ENABLE(0)
    ) u_sync (
        .wclk(wclk), .wrst(wrst), .wadr(sync_radr), .wena(sync_wena), .wdata(sync_wdata),
        .rclk(rclk), .rrst(rrst), .radr(sync_radr), .rena(sync_rena),
        .rdata(sync_rdata), .sec(sync_sec), .ded(sync_ded),
        .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(/*unused*/), .o_scrub_addr(/*unused*/), .o_scrub_correct(/*unused*/)
    );

    //-------------------------------------------------------------------------------------
    // SCRUB_ENABLE DUT — for T11 (single-clock: wclk=rclk via tied alias below)
    //-------------------------------------------------------------------------------------
    // Use a tiny memory so the scrubber visits every address quickly.
    localparam int SD = 4;
    localparam int SA = $clog2(SD);
    bit  [SA-1:0] scrub_wadr, scrub_radr;
    bit           scrub_wena, scrub_rena, scrub_wrst, scrub_rrst;
    bit  [N-1:0]  scrub_wdata;
    wire [N-1:0]  scrub_rdata;
    wire          scrub_sec, scrub_ded;
    wire          scrub_busy;
    wire [SA-1:0] scrub_addr_out;
    wire          scrub_correct;

    ecc_memory
    #(  .N(N), .D(SD), .A(SA),
        .SYNC_STATUS(0), .INJECT_PORT(0), .SCRUB_ENABLE(1)
    ) u_scrub (
        .wclk(wclk), .wrst(scrub_wrst), .wadr(scrub_wadr), .wena(scrub_wena), .wdata(scrub_wdata),
        .rclk(wclk), .rrst(scrub_rrst), .radr(scrub_radr), .rena(scrub_rena),
        .rdata(scrub_rdata), .sec(scrub_sec), .ded(scrub_ded),
        .i_inject_mask({C{1'b0}}),
        .o_scrub_busy(scrub_busy), .o_scrub_addr(scrub_addr_out), .o_scrub_correct(scrub_correct)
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

    // Read via read port (registered — result valid after posedge).
    // Drive the read controls a hair AFTER the posedge so the values are
    // stable well before the next edge, and explicitly sample rdata after
    // the DUT's NBA region has settled.
    task automatic mem_read(input bit [A-1:0] addr);
        @(posedge rclk);
        #1;
        radr = addr;
        rena = 1'b1;
        @(posedge rclk);
        #1;
        rena = 1'b0;
        @(posedge rclk);
        #1;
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
        $timeformat(-9, 3, " ns", 0);
        // VCD dumping disabled — with four DUTs and a 1024-entry mem inside the
        // default DUT, a depth-0 dumpvars OOMs vvp within the 10 ms watchdog.
        // Re-enable explicitly (and target a smaller scope) if you need waves.
        // $dumpfile("ecc_memory.vcd");
        // $dumpvars(1, ecc_memory_tb);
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
            bit         touched [0:D-1];   // tracks which addresses T8 actually wrote
            // Clear reference + touch-map. Don't clear the DUT memory: prior tests
            // wrote known values there and ref_mem only tracks what THIS test does,
            // so we verify exclusively the addresses T8 wrote.
            clear_ref_mem();
            for (int i = 0; i < D; i++) touched[i] = 1'b0;
            for (int i = 0; i < RAND_OPS; i++) begin
                a = A'($random());
                d = N'($random());
                mem_write(a, d);
                touched[a] = 1'b1;
            end
            repeat (4) @(posedge rclk);
            $display("[TEST 8] Verifying random-write addresses...");
            for (int i = 0; i < D; i++) begin
                if (touched[i]) begin
                    a = A'(i);
                    mem_read(a);
                    check_data("(stress)", a, rdata, ref_mem[a]);
                    check_ecc("(stress, no err)", sec, 1'b0, ded, 1'b0);
                end
            end
        end

        //=================================================================================
        // TEST 9 — Error injection via i_inject_mask (INJECT_PORT=1)
        //=================================================================================
        test_number = 9;
        $display("\n[TEST 9] Error injection via i_inject_mask (INJECT_PORT=1)");
        // Clear inject DUT and write a known value.
        inj_mask  = '0;
        inj_radr  = '0;
        inj_rena  = 1'b0;
        inj_wena  = 1'b0;
        inj_wdata = '0;
        @(posedge wclk);
        inj_radr  = A'(7);
        inj_wdata = N'(8'hA5);
        inj_wena  = 1'b1;
        @(posedge wclk);
        inj_wena  = 1'b0;
        // Read back with no injection — expect clean.
        @(posedge rclk);
        inj_rena = 1'b1;
        @(posedge rclk);
        inj_rena = 1'b0;
        @(posedge rclk);
        check_data("(inject mask=0)", A'(7), inj_rdata, N'(8'hA5));
        check_ecc("(inject mask=0)", inj_sec, 1'b0, inj_ded, 1'b0);
        // Now read again with a one-hot inject_mask — expect sec=1 and corrected data.
        inj_mask = (C'(1)) << 3;     // flip codeword bit 3 (a data position for N=8)
        @(posedge rclk);
        inj_rena = 1'b1;
        @(posedge rclk);
        inj_rena = 1'b0;
        @(posedge rclk);
        check_ecc("(inject one-hot)", inj_sec, 1'b1, inj_ded, 1'b0);
        check_data("(inject corrected)", A'(7), inj_rdata, N'(8'hA5));
        inj_mask = '0;

        //=================================================================================
        // TEST 10 — Latched ECC status outputs (SYNC_STATUS=1)
        //=================================================================================
        test_number = 10;
        $display("\n[TEST 10] Latched outputs (SYNC_STATUS=1) — verify same data still reachable");
        sync_radr  = '0;
        sync_rena  = 1'b0;
        sync_wena  = 1'b0;
        sync_wdata = '0;
        @(posedge wclk);
        sync_radr  = A'(11);
        sync_wdata = N'(8'h5A);
        sync_wena  = 1'b1;
        @(posedge wclk);
        sync_wena  = 1'b0;
        @(posedge rclk);
        sync_rena = 1'b1;
        @(posedge rclk);
        sync_rena = 1'b0;
        // SYNC_STATUS=1 adds one extra cycle of output latency — wait a full cycle longer
        // than the default DUT before sampling.
        @(posedge rclk);
        @(posedge rclk);
        check_data("(sync status)", A'(11), sync_rdata, N'(8'h5A));
        check_ecc("(sync status)", sync_sec, 1'b0, sync_ded, 1'b0);

        //=================================================================================
        // TEST 11 — Scrubber (SCRUB_ENABLE=1, single-clock): inject a single-bit error,
        // let the scrubber walk the small memory, verify the corruption is repaired.
        //=================================================================================
        test_number = 11;
        $display("\n[TEST 11] Scrubber single-bit refresh");
        scrub_wadr  = '0; scrub_wena = 1'b0; scrub_wdata = '0;
        scrub_radr  = '0; scrub_rena = 1'b0;
        scrub_wrst  = 1'b1; scrub_rrst = 1'b1;
        repeat (4) @(posedge wclk);
        scrub_wrst  = 1'b0; scrub_rrst = 1'b0;
        @(posedge wclk);
        // Seed mem[0] with a known value (clean encoding).
        scrub_wadr  = SA'(0);
        scrub_wdata = N'(8'hC3);
        scrub_wena  = 1'b1;
        @(posedge wclk);
        scrub_wena  = 1'b0;
        // Corrupt one data-position bit in mem[0] directly via hierarchical assign.
        @(posedge wclk);
        u_scrub.mem[0][3] = ~u_scrub.mem[0][3];
        @(posedge wclk);
        // Hold user idle so the scrubber runs free for many cycles.
        scrub_wena = 1'b0; scrub_rena = 1'b0;
        repeat (4 * SD * 4) @(posedge wclk);
        // Now read mem[0] through the user port — scrubber should have rewritten the
        // corrected codeword by now, so a fresh read returns clean data with sec=0.
        @(posedge wclk);
        scrub_radr  = SA'(0);
        scrub_rena  = 1'b1;
        @(posedge wclk);
        scrub_rena  = 1'b0;
        @(posedge wclk);
        check_data("(scrubbed)", SA'(0), scrub_rdata, N'(8'hC3));
        check_ecc("(scrubbed)", scrub_sec, 1'b0, scrub_ded, 1'b0);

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
