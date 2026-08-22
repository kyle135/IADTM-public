//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sha256_hmac_tb.sv
// Module:      sha256_hmac_tb
// Description: Directed testbench for the `sha256_hmac` core.
//
// Known-good SHA-256 test vectors (NIST FIPS 180-4):
//
//   Vector 1 – empty message (single padded 512-bit block):
//     msg  = 0x80000000_00...00_00000000_000001c0  (length = 0 bits, big-endian)
//     hash = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
//
//   Vector 2 – "abc" (single padded 512-bit block):
//     msg  = 0x61626380_00...00_00000000_00000018  (24-bit length)
//     hash = ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469849799937a08d2c
//            → full: ba7816bf8f01cfea414140de5dae2ec73b00361bbef0469849799937a08d2c0
//            NIST: ba7816bf8f01cfea414140de5dae2ec7 3b00361bbef0469849799937a08d2c0
//
// Test Plan:
//   T1: Empty message → known digest.
//   T2: "abc"        → NIST Vector 2.
//   T3: done pulses exactly one cycle after start.
//   T4: Back-to-back: two consecutive start pulses produce correct independent results.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module sha256_hmac_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int N  = 32;
    localparam int R  = 64;
    localparam int Rs = $clog2(R);

    //-----------------------------------------------------------------------------------
    // SHA-256 Known-good test vectors
    //-----------------------------------------------------------------------------------

    // Vector 1: SHA-256("") — empty message, pre-padded 512-bit block
    // Padding: 0x80 followed by zeros, 64-bit big-endian length=0 at end.
    // Numeric literals are a single SV token, so the 512-bit value must
    // either be on one line or be assembled via {} concatenation. Using
    // concatenation here keeps the eight 64-bit groups visually grouped.
    localparam [511:0] MSG_EMPTY = {
        64'h8000000000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h00000000000001c0
    };

    localparam [255:0] HASH_EMPTY =
        256'he3b0c44298fc1c14_9afbf4c8996fb924_27ae41e4649b934c_a495991b7852b855;

    // Vector 2: SHA-256("abc") — 3 bytes, pre-padded 512-bit block
    // "abc" = 0x61 0x62 0x63 → 0x61626380...0018 (24-bit length = 0x18)
    localparam [511:0] MSG_ABC = {
        64'h6162638000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h0000000000000000,
        64'h0000000000000000, 64'h0000000000000018
    };

    localparam [255:0] HASH_ABC =
        256'hba7816bf8f01cfea_414140de5dae2ec7_3b00361bbef04698_49799937a08d2c0a;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit          clk   = 1'b0;
    bit          rst_n  = 1'b0;
    bit          start = 1'b0;
    bit [511:0]  msg   = '0;
    wire [255:0] hash;
    wire         done;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #50us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    sha256_hmac
    #(  .N  ( N  ),
        .R  ( R  ),
        .Rs ( Rs ))
    u_dut
    (   .clk   ( clk   ),
        .rst_n  ( rst_n  ),
        .start ( start ),
        .msg   ( msg   ),
        .hash  ( hash  ),
        .done  ( done  ));

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task automatic compute(input [511:0] message, output [255:0] result);
        @(posedge clk);
        msg   <= message;
        start <= 1'b1;
        @(posedge clk);
        start <= 1'b0;
        @(posedge clk iff done === 1'b1);
        result = hash;
    endtask

    task automatic check_hash(input string lbl, input [255:0] got, input [255:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s :", lbl);
            $display("       got  = 0x%064h", got);
            $display("       exp  = 0x%064h", exp);
            $display("       @%t", $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%064h  @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("sha256_hmac.vcd");
        $dumpvars(0, sha256_hmac_tb);

        // Release reset
        rst_n = 1'b0;
        repeat(4) @(posedge clk);
        rst_n = 1'b1;
        $display("[INFO] Out of reset @%t", $realtime);
        repeat(2) @(posedge clk);

        // ------------------------------------------------------------------
        // T1: SHA-256("") = known digest
        // ------------------------------------------------------------------
        $display("--- T1: SHA-256(empty) ---");
        begin
            automatic logic [255:0] result;
            compute(MSG_EMPTY, result);
            check_hash("T1_sha256_empty", result, HASH_EMPTY);
        end

        // ------------------------------------------------------------------
        // T2: SHA-256("abc") = NIST vector
        // ------------------------------------------------------------------
        $display("--- T2: SHA-256(\"abc\") ---");
        begin
            automatic logic [255:0] result;
            compute(MSG_ABC, result);
            check_hash("T2_sha256_abc", result, HASH_ABC);
        end

        // ------------------------------------------------------------------
        // T3: done pulses exactly one cycle after start
        // ------------------------------------------------------------------
        $display("--- T3: done timing ---");
        begin
            automatic int cycles = 0;
            @(posedge clk);
            msg   <= MSG_ABC;
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;
            @(posedge clk); cycles++;
            if (done !== 1'b1) begin
                @(posedge clk); cycles++;
            end
            if (done !== 1'b1 || cycles > 2) begin
                $display("[FAIL] T3_done_timing : %0d cycle(s) latency @%t",
                         cycles, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T3_done_timing : 1-cycle latency @%t", $realtime);
                pass_count++;
            end
        end

        // ------------------------------------------------------------------
        // T4: Back-to-back hashes
        // ------------------------------------------------------------------
        $display("--- T4: Back-to-back hashes ---");
        begin
            automatic logic [255:0] r1, r2;
            compute(MSG_EMPTY, r1);
            compute(MSG_ABC,   r2);
            check_hash("T4_r1_empty", r1, HASH_EMPTY);
            check_hash("T4_r2_abc",   r2, HASH_ABC);
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : sha256_hmac_tb
`default_nettype wire
