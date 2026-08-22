// =============================================================================
// Copyright (c) 2025 It's All Digital to Me
// File:    axim_uart_tb.sv
// Module:  axim_uart_tb
// Purpose: Self-checking directed testbench for the axim_uart TRANSMITTER path.
//
//   Scope:  axim_uart_transmitter (instantiated directly, bypassing the broken
//           AXI register file and the incomplete axim_uart top-level).
//
//   What is tested:
//     T00  TxD idle-high before first transmission.
//     T01  Byte 0x55 (alternating bits): UART 8N1 framing verified on TxD.
//     T02  Byte 0xAA (alternating bits, complement of T01).
//     T03  Byte 0x00 (all zeros).
//     T04  Byte 0xFF (all ones).
//     T05  Byte 0xA5 (walking-ones mix).
//
//   Method:
//     The TB drives tx_clk manually (no axim_uart_timing_generator used),
//     so the baud rate is simulation-speed chosen.  After loading each byte
//     the TB samples TxD at the midpoint of every bit period and compares
//     against the expected 8N1 frame:
//       [start=0, D0, D1, D2, D3, D4, D5, D6, D7, stop=1]  (LSB first).
//
//   Known deferred RTL work:
//     - axim_uart_registers.sv is a broken copy-paste; the AXI register path
//       is not instantiated in axim_uart.sv.
//     - axim_uart_receiver.sv does not expose a parallel data output, so an
//       RX loopback test is deferred.
// =============================================================================
`default_nettype none
`timescale 1ns / 1ps

module axim_uart_tb;

    // -------------------------------------------------------------------------
    // Simulation parameters
    // -------------------------------------------------------------------------
    parameter int CLK_HALF  = 5;     // 100 MHz system clock (10 ns period)
    parameter int BAUD_HALF = 1000;  // 500 kbaud: baud period = 2 us (fast sim)
    parameter int D         = 8;

    // -------------------------------------------------------------------------
    // DUT ports
    // -------------------------------------------------------------------------
    logic        clk;
    logic        rst_n;
    logic        oversampling_mode = 1'b0;
    logic [15:0] baud_rate         = 16'd115200;   // informational only
    logic        stop_count        = 1'b0;          // 1 stop bit
    logic [1:0]  data_count        = 2'b11;         // 8 data bits
    logic        transmit          = 1'b0;
    logic [7:0]  parallel_in       = 8'h00;
    logic        parallel_in_valid = 1'b0;
    logic        tx_clk;
    wire         TxD;

    // -------------------------------------------------------------------------
    // Test counters
    // -------------------------------------------------------------------------
    int fail_count = 0;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    axim_uart_transmitter
    #( .CLK_FREQ ( 100_000_000 ),
       .D        ( D           ))
    u_DUT (
        .clk               ( clk               ),
        .rst_n              ( rst_n              ),
        .oversampling_mode ( oversampling_mode ),
        .baud_rate         ( baud_rate         ),
        .stop_count        ( stop_count        ),
        .data_count        ( data_count        ),
        .transmit          ( transmit          ),
        .parallel_in       ( parallel_in       ),
        .parallel_in_valid ( parallel_in_valid ),
        .tx_clk            ( tx_clk            ),
        .TxD               ( TxD               )
    );

    // -------------------------------------------------------------------------
    // Clock generation
    // -------------------------------------------------------------------------
    initial clk    = 1'b1;
    always  #(CLK_HALF)  clk    = ~clk;

    initial tx_clk = 1'b0;
    always  #(BAUD_HALF) tx_clk = ~tx_clk;

    // -------------------------------------------------------------------------
    // Timeout
    // -------------------------------------------------------------------------
    initial begin
        #5ms;
        $display("[TEST][ERROR] Timeout at %t", $realtime);
        $finish;
    end

    // =========================================================================
    // Task: send_and_check
    //   Load one byte, then sample TxD at mid-bit for all 10 bit slots of an
    //   8N1 frame (start + D[7:0] LSB-first + stop) and verify against expected.
    //
    //   Timing (t=0 at the tx_clk posedge used as sync anchor):
    //     t = BAUD_HALF            : mid start-bit  (TxD must be 0)
    //     t = BAUD_HALF + 2*k*BAUD_HALF : mid data-bit k  (k = 1..8)
    //     t = BAUD_HALF + 18*BAUD_HALF  : mid stop-bit  (TxD must be 1)
    // =========================================================================
    task automatic send_and_check(input [7:0] byte_val, input int tnum);
        automatic logic [9:0] expected;
        automatic logic       sampled;
        automatic int         errs = 0;

        // Build expected frame: expected[0]=start, expected[1..8]=D[0..7], expected[9]=stop
        expected[0] = 1'b0;
        for (int d = 0; d < 8; d++) expected[d+1] = byte_val[d];
        expected[9] = 1'b1;

        // Synchronise byte load to posedge tx_clk so the start bit spans one
        // full baud period before the next tx_clk posedge fires enable_tx
        @(posedge tx_clk);
        repeat(2) @(posedge clk);    // Pipeline settle margin

        parallel_in       <= byte_val;
        parallel_in_valid <= 1'b1;
        @(posedge clk);
        parallel_in_valid <= 1'b0;

        // Sample all 10 bit slots
        for (int b = 0; b < 10; b++) begin
            if (b == 0)
                #(BAUD_HALF);        // Mid start-bit = BAUD_HALF after sync
            else
                #(2 * BAUD_HALF);    // One full baud period per subsequent bit

            sampled = TxD;

            if (sampled !== expected[b]) begin
                case (b)
                    0:       $display("[T%0d][FAIL] byte=0x%02h  start-bit=%b expected=0",
                                      tnum, byte_val, sampled);
                    9:       $display("[T%0d][FAIL] byte=0x%02h  stop-bit=%b  expected=1",
                                      tnum, byte_val, sampled);
                    default: $display("[T%0d][FAIL] byte=0x%02h  D[%0d]=%b expected=%b",
                                      tnum, byte_val, b-1, sampled, expected[b]);
                endcase
                errs++;
                fail_count++;
            end
        end

        if (errs == 0)
            $display("[T%0d][PASS] byte=0x%02h  10-bit frame PASS", tnum, byte_val);

        // Settle before next byte (pass remainder of stop bit + NULL + IDLE)
        #(BAUD_HALF);
        repeat(4) @(posedge clk);
    endtask

    // =========================================================================
    // Main stimulus
    // =========================================================================
    initial begin
        $timeformat(-9, 3, " ns");
        $dumpfile("axim_uart_tb.vcd");
        $dumpvars(0, axim_uart_tb);
        $dumpon;

        rst_n    = 1'b0;
        transmit = 1'b0;
        repeat(10) @(posedge clk);
        rst_n    = 1'b1;
        repeat(5)  @(posedge clk);

        // T00 – idle-high check
        transmit = 1'b1;
        @(posedge clk);
        if (TxD !== 1'b1) begin
            $display("[T00][FAIL] TxD not MARK (high) in IDLE: got %b", TxD);
            fail_count++;
        end else
            $display("[T00][PASS] TxD is MARK (high) in IDLE.");

        // T01–T05 – directed byte tests
        send_and_check(8'h55, 1);   // 0101_0101 alternating
        send_and_check(8'hAA, 2);   // 1010_1010 complement
        send_and_check(8'h00, 3);   // all zeros
        send_and_check(8'hFF, 4);   // all ones
        send_and_check(8'hA5, 5);   // 1010_0101 mixed

        // Summary
        if (fail_count == 0)
            $display("[TEST][PASS] All tests passed.");
        else
            $display("[TEST][FAIL] %0d failure(s).", fail_count);

        $finish;
    end

endmodule : axim_uart_tb
`default_nettype wire
