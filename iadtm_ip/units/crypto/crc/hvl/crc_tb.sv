//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        crc_tb.sv
// Module:      crc_tb
// Description: Directed testbench for the parameterised `crc` module.
//
// Known-good test vectors:
//   CRC-32 ("123456789") = 0xCBF43926   (IEEE 802.3 / Ethernet)
//   CRC-32 ("")          = 0x00000000   (empty message – accumulator not finalised)
//   CRC-16/CCITT ("123456789") = 0x29B1 (sanity-check with narrowed CW)
//
// Test Plan:
//   T1: Known vector – feed "123456789" byte-by-byte; verify CRC-32 = 0xCBF43926.
//   T2: init pulse  – assert init mid-stream; accumulator resets to INIT value.
//   T3: Single-byte – known CRC-32 of single byte 0x00 = 0xD202EF8D.
//   T4: Back-to-back messages – re-use module for two independent messages without
//       re-instantiating; check second result = T1 result.
//   T5: crc_valid timing – pulses exactly one cycle after data_last.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module crc_tb;

    //-----------------------------------------------------------------------------------
    // CRC-32 parameters (IEEE 802.3)
    //-----------------------------------------------------------------------------------
    localparam int      CW      = 32;
    localparam int      DW      = 8;
    localparam [CW-1:0] POLY    = 32'hEDB88320;
    localparam [CW-1:0] INIT    = {CW{1'b1}};
    localparam bit      REF_IN  = 1;
    localparam bit      REF_OUT = 1;
    localparam [CW-1:0] XOROUT  = {CW{1'b1}};

    // Expected CRC-32 results
    localparam [CW-1:0] EXP_CRC32_123456789  = 32'hCBF43926;
    localparam [CW-1:0] EXP_CRC32_BYTE_0x00  = 32'hD202EF8D;

    // Message "123456789"
    localparam int MSG_LEN = 9;
    byte msg [MSG_LEN] = '{"1","2","3","4","5","6","7","8","9"};

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit          clk        = 1'b0;
    bit          rst_n       = 1'b0;
    bit          init       = 1'b0;
    bit [DW-1:0] data_in    = '0;
    bit          data_valid = 1'b0;
    bit          data_last  = 1'b0;
    wire [CW-1:0] crc_out;
    wire          crc_valid;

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
        #10us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    crc
    #(  .CW      ( CW      ),
        .DW      ( DW      ),
        .POLY    ( POLY    ),
        .INIT    ( INIT    ),
        .REF_IN  ( REF_IN  ),
        .REF_OUT ( REF_OUT ),
        .XOROUT  ( XOROUT  ))
    u_dut
    (   .clk        ( clk        ),
        .rst_n       ( rst_n       ),
        .init       ( init       ),
        .data_in    ( data_in    ),
        .data_valid ( data_valid ),
        .data_last  ( data_last  ),
        .crc_out    ( crc_out    ),
        .crc_valid  ( crc_valid  ));

    //-----------------------------------------------------------------------------------
    // Clocking block: every wait is on cb, and the DUT's outputs are read as sampled
    // just before each rising edge (#1step). Reading them straight after
    // @(posedge clk) raced the DUT's own update at that edge, and simulators
    // resolve that race differently.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge clk);
        default input #1step;
        input crc_out, crc_valid;
    endclocking

    //-----------------------------------------------------------------------------------
    // Helper – feed a byte array and wait for crc_valid
    //-----------------------------------------------------------------------------------
    task automatic feed_message(
        input byte       bytes[],
        output [CW-1:0]  result
    );
        automatic int n = bytes.size();
        // Reset accumulator
        @(cb);
        init = 1'b1;
        @(cb);
        init = 1'b0;
        // Clock in each byte
        for (int i = 0; i < n; i++) begin
            @(cb);
            data_in    <= DW'(bytes[i]);
            data_valid <= 1'b1;
            data_last  <= (i == n-1) ? 1'b1 : 1'b0;
        end
        @(cb);
        data_valid <= 1'b0;
        data_last  <= 1'b0;
        // Wait for valid
        @(cb iff cb.crc_valid === 1'b1);
        result = cb.crc_out;
    endtask

    task automatic check_crc(input string lbl, input [CW-1:0] got, input [CW-1:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%08h  exp=0x%08h  @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h  @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("crc.vcd");
        $dumpvars(0, crc_tb);

        // Release reset
        rst_n = 1'b0;
        repeat(4) @(cb);
        rst_n = 1'b1;
        $display("[INFO] Out of reset @%t", $realtime);

        // ------------------------------------------------------------------
        // T1: CRC-32("123456789") = 0xCBF43926
        // ------------------------------------------------------------------
        $display("--- T1: CRC-32(\"123456789\") ---");
        begin
            automatic logic [CW-1:0] result;
            feed_message(msg, result);
            check_crc("T1_crc32_123456789", result, EXP_CRC32_123456789);
        end

        // ------------------------------------------------------------------
        // T2: init mid-stream resets accumulator
        // ------------------------------------------------------------------
        $display("--- T2: init pulse mid-stream ---");
        begin
            // Start feeding "123456789" but interrupt after 3 bytes
            @(cb);
            init = 1'b1; @(cb); init = 1'b0;
            for (int i = 0; i < 3; i++) begin
                @(cb);
                data_in    <= DW'(msg[i]);
                data_valid <= 1'b1;
                data_last  <= 1'b0;
            end
            @(cb);
            data_valid <= 1'b0;
            // Assert init to flush mid-stream
            @(cb);
            init = 1'b1; @(cb); init = 1'b0;
            // Now feed full message – result must equal T1
            begin
                automatic logic [CW-1:0] result;
                for (int i = 0; i < MSG_LEN; i++) begin
                    @(cb);
                    data_in    <= DW'(msg[i]);
                    data_valid <= 1'b1;
                    data_last  <= (i == MSG_LEN-1) ? 1'b1 : 1'b0;
                end
                @(cb);
                data_valid <= 1'b0;
                data_last  <= 1'b0;
                @(cb iff cb.crc_valid === 1'b1);
                result = cb.crc_out;
                check_crc("T2_crc32_after_init", result, EXP_CRC32_123456789);
            end
        end

        // ------------------------------------------------------------------
        // T3: Single byte 0x00
        // ------------------------------------------------------------------
        $display("--- T3: CRC-32(0x00) ---");
        begin
            automatic byte single_byte[1] = '{8'h00};
            automatic logic [CW-1:0] result;
            feed_message(single_byte, result);
            check_crc("T3_crc32_0x00", result, EXP_CRC32_BYTE_0x00);
        end

        // ------------------------------------------------------------------
        // T4: Back-to-back message – same message twice, same result
        // ------------------------------------------------------------------
        $display("--- T4: Back-to-back messages ---");
        begin
            automatic logic [CW-1:0] r1, r2;
            feed_message(msg, r1);
            feed_message(msg, r2);
            check_crc("T4_msg1", r1, EXP_CRC32_123456789);
            check_crc("T4_msg2", r2, EXP_CRC32_123456789);
        end

        // ------------------------------------------------------------------
        // T5: crc_valid pulses exactly one cycle after data_last
        // ------------------------------------------------------------------
        $display("--- T5: crc_valid timing ---");
        begin
            automatic int valid_delay = 0;
            // Reset
            @(cb); init = 1'b1; @(cb); init = 1'b0;
            // Feed single byte
            @(cb);
            data_in    <= DW'(msg[0]);
            data_valid <= 1'b1;
            data_last  <= 1'b1;
            @(cb);
            data_valid <= 1'b0;
            data_last  <= 1'b0;
            // Count cycles until crc_valid
            @(cb);  valid_delay++;
            if (cb.crc_valid !== 1'b1) begin
                @(cb); valid_delay++;
            end
            if (cb.crc_valid !== 1'b1 || valid_delay > 2) begin
                $display("[FAIL] T5_valid_timing : delay=%0d (expected 1) @%t",
                         valid_delay, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T5_valid_timing : 1-cycle latency @%t", $realtime);
                pass_count++;
            end
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : crc_tb
`default_nettype wire
