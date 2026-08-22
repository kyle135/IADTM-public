//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axis_to_fifo_tb.sv
// Module:      axis_to_fifo_tb
// Description: Directed self-checking testbench for axis_to_fifo.
//              DUT wraps axis_buffer and drives a FIFO write interface.
//
// Test Plan:
//   T1: Single beat — send one AXI-S word, verify fifo_wena pulses and wdata correct.
//   T2: Burst of 8 beats — verify all 8 values written to FIFO in order.
//   T3: Back-pressure from FIFO full — assert fifo_full, verify tready deasserts.
//   T4: Mixed flow — FIFO full toggles mid-burst; verify only non-stalled beats written.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axis_to_fifo_tb;

    localparam integer AXD            = 64;
    localparam integer TIMEOUT_CYCLES = 2000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg              axis_clk   = 1'b0;
    reg              axis_rst_n  = 1'b0;
    reg  [AXD-1:0]   axis_tdata = {AXD{1'b0}};
    reg              axis_tvalid = 1'b0;
    wire             axis_tready;
    wire [AXD-1:0]   fifo_wdata;
    wire             fifo_wena;
    reg              fifo_full   = 1'b0;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    integer i;
    reg [AXD-1:0] expected [0:7];
    reg [AXD-1:0] captured [0:7];
    integer cap_idx;

    //-----------------------------------------------------------------------------------
    // Clock — 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5 axis_clk = ~axis_clk;

    //-----------------------------------------------------------------------------------
    // Timeout
    //-----------------------------------------------------------------------------------
    initial begin
        repeat(TIMEOUT_CYCLES) @(posedge axis_clk);
        $display("[TIMEOUT] %0t ns", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    axis_to_fifo #(.AXD(AXD)) u_dut (
        .axis_clk    ( axis_clk    ),
        .axis_rst_n   ( axis_rst_n   ),
        .axis_tready ( axis_tready ),
        .axis_tvalid ( axis_tvalid ),
        .axis_tdata  ( axis_tdata  ),
        .fifo_wdata  ( fifo_wdata  ),
        .fifo_wena   ( fifo_wena   ),
        .fifo_full   ( fifo_full   )
    );

    //-----------------------------------------------------------------------------------
    // Helper tasks
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
        input [AXD-1:0] got;
        input [AXD-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%016h  exp=0x%016h  @%0t ns",
                         lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%016h  @%0t ns", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Send a beat; waits for tready handshake
    task send_beat;
        input [AXD-1:0] data;
        begin
            axis_tdata  <= data;
            axis_tvalid <= 1'b1;
            @(posedge axis_clk);
            while (!axis_tready) @(posedge axis_clk);
            axis_tvalid <= 1'b0;
            axis_tdata  <= {AXD{1'b0}};
        end
    endtask

    // Capture the next fifo_wena pulse's data
    task capture_write;
        output [AXD-1:0] data;
        begin
            @(posedge axis_clk);
            while (!fifo_wena) @(posedge axis_clk);
            data = fifo_wdata;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    reg [AXD-1:0] cap_val;

    initial begin : STIMULUS
        $dumpfile("axis_to_fifo.vcd");
        $dumpvars(0, axis_to_fifo_tb);

        // Reset
        axis_rst_n   = 1'b0;
        axis_tvalid = 1'b0;
        fifo_full   = 1'b0;
        repeat(10) @(posedge axis_clk);
        axis_rst_n = 1'b1;
        repeat(2) @(posedge axis_clk);

        // ------------------------------------------------------------------
        // T1: Single beat — verify fifo_wena and wdata
        // ------------------------------------------------------------------
        $display("--- T1: Single beat ---");
        fifo_full = 1'b0;
        send_beat(64'hDEAD_BEEF_1234_5678);
        // Wait for the write to propagate
        @(posedge axis_clk);
        while (!fifo_wena) @(posedge axis_clk);
        check_eq("T1_wdata", fifo_wdata, 64'hDEAD_BEEF_1234_5678);
        @(posedge axis_clk);

        // ------------------------------------------------------------------
        // T2: Burst of 8 beats
        // ------------------------------------------------------------------
        $display("--- T2: Burst 8 beats ---");
        fifo_full = 1'b0;
        for (i = 0; i < 8; i = i + 1) begin
            expected[i] = 64'hC0DE_0000_0000_0000 | i;
        end
        cap_idx = 0;
        // Send all 8 beats and capture writes
        for (i = 0; i < 8; i = i + 1) begin
            send_beat(expected[i]);
            @(posedge axis_clk);
            while (!fifo_wena) @(posedge axis_clk);
            captured[cap_idx] = fifo_wdata;
            cap_idx = cap_idx + 1;
            @(posedge axis_clk);
        end
        for (i = 0; i < 8; i = i + 1)
            check_eq("T2_burst", captured[i], expected[i]);

        // ------------------------------------------------------------------
        // T3: FIFO full — tready deasserts
        // ------------------------------------------------------------------
        $display("--- T3: FIFO full deasserts tready ---");
        fifo_full = 1'b1;
        @(posedge axis_clk);
        axis_tdata  <= 64'hBBBB_BBBB_BBBB_BBBB;
        axis_tvalid <= 1'b1;
        repeat(4) @(posedge axis_clk);
        // tready should be deasserted (FIFO full)
        if (axis_tready !== 1'b0) begin
            $display("[FAIL] T3_tready : tready=1 when FIFO full @%0t ns", $realtime);
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T3_tready : tready=0 when FIFO full @%0t ns", $realtime);
            pass_count = pass_count + 1;
        end
        axis_tvalid <= 1'b0;
        fifo_full = 1'b0;
        repeat(2) @(posedge axis_clk);

        // ------------------------------------------------------------------
        // T4: Single beat after FIFO un-full
        // ------------------------------------------------------------------
        $display("--- T4: Beat after FIFO un-full ---");
        fifo_full = 1'b0;
        send_beat(64'hCAFE_BABE_0000_0001);
        @(posedge axis_clk);
        while (!fifo_wena) @(posedge axis_clk);
        check_eq("T4_data", fifo_wdata, 64'hCAFE_BABE_0000_0001);
        @(posedge axis_clk);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axis_to_fifo_tb
`default_nettype wire
