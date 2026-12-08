//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_syn_counters_tb.sv
// Module:      vga_syn_counters_tb
// Description: Directed testbench for vga_syn_counters (640×480 @ 60 Hz default params).
//
// DUT timing for default parameters (640×480):
//   H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP = 640+16+96+48 = 800
//   V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP = 480+10+2+33  = 525
//   H_SYNC_START = 656, H_SYNC_END = 752     (HSync pulse: counts 656..751, 96 wide)
//   V_SYNC_START = 490, V_SYNC_END = 492     (VSync pulse: lines  490..491, 2 wide)
//   H_POL=0 → HSync active-low (asserts LOW in sync window)
//   V_POL=0 → VSync active-low (asserts LOW in sync window)
//
// Test plan:
//   T1: h_count wraps — run H_TOTAL cycles, verify h_count returns to 0.
//   T2: h_blank — h_blank asserts at h_count == 640, de-asserts at wrap.
//   T3: h_sync — h_sync low in [656,752), high outside.
//   T4: v_count — after H_TOTAL cycles, v_count increments by 1.
//   T5: v_sync — v_sync low when v_count in [490,492).
//   T6: active_video — high only when both h and v are in active regions.
//   T7: Reset — asserting rst_n mid-run clears both counters to 0.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module vga_syn_counters_tb;

    //-----------------------------------------------------------------------------------
    // DUT parameters (640×480)
    //-----------------------------------------------------------------------------------
    localparam int H_ACTIVE = 640;
    localparam int H_FP     = 16;
    localparam int H_SYNC   = 96;
    localparam int H_BP     = 48;
    localparam int V_ACTIVE = 480;
    localparam int V_FP     = 10;
    localparam int V_SYNC   = 2;
    localparam int V_BP     = 33;
    localparam bit H_POL    = 1'b0;  // active-low sync
    localparam bit V_POL    = 1'b0;

    localparam int H_TOTAL       = H_ACTIVE + H_FP + H_SYNC + H_BP;   // 800
    localparam int V_TOTAL       = V_ACTIVE + V_FP + V_SYNC + V_BP;   // 525
    localparam int H_SYNC_START  = H_ACTIVE + H_FP;                   // 656
    localparam int H_SYNC_END    = H_SYNC_START + H_SYNC;             // 752
    localparam int V_SYNC_START  = V_ACTIVE + V_FP;                   // 490
    localparam int V_SYNC_END    = V_SYNC_START + V_SYNC;             // 492

    localparam real CLK_PERIOD = 40.0;   // 25 MHz pixel clock (40 ns)

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    reg         clk  = 1'b0;
    reg         rst_n = 1'b0;   // active-low reset; start asserted

    wire [10:0] h_count;
    wire [10:0] v_count;
    wire        h_sync;
    wire        v_sync;
    wire        h_blank;
    wire        v_blank;
    wire        active_video;

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    always #(CLK_PERIOD/2) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    vga_syn_counters #(
        .H_ACTIVE (H_ACTIVE),
        .H_FP     (H_FP    ),
        .H_SYNC   (H_SYNC  ),
        .H_BP     (H_BP    ),
        .V_ACTIVE (V_ACTIVE),
        .V_FP     (V_FP    ),
        .V_SYNC   (V_SYNC  ),
        .V_BP     (V_BP    ),
        .H_POL    (H_POL   ),
        .V_POL    (V_POL   )
    ) u_dut (
        .i_clk          (clk         ),
        .i_rst_n        (rst_n       ),
        .o_h_count      (h_count     ),
        .o_v_count      (v_count     ),
        .o_h_sync       (h_sync      ),
        .o_v_sync       (v_sync      ),
        .o_h_blank      (h_blank     ),
        .o_v_blank      (v_blank     ),
        .o_active_video (active_video)
    );

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check1(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%b got=%b at t=%0t (hcnt=%0d vcnt=%0d)",
                     lbl, exp, got, $time, h_count, v_count);
            fail_count++;
        end else begin
            $display("[PASS] %s", lbl);
            pass_count++;
        end
    endtask

    task automatic check11(input string lbl, input logic [10:0] exp, input logic [10:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=%0d got=%0d at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s : %0d", lbl, got);
            pass_count++;
        end
    endtask

    // Advance exactly n pixel clock cycles
    task automatic pclk(input int n);
        repeat (n) @(posedge clk);
        #1ps;
    endtask

    // Run until h_count hits the specified value (at most H_TOTAL cycles)
    task automatic advance_to_hcount(input int target);
        int guard;
        guard = 0;
        while (h_count !== target[10:0] && guard < H_TOTAL + 10) begin
            @(posedge clk);
            #1ps;
            guard++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("vga_syn_counters.vcd");
        $dumpvars(0, vga_syn_counters_tb);

        //----------------------------------------------------------------------
        // Release reset
        //----------------------------------------------------------------------
        pclk(4);
        rst_n = 1'b1;
        @(posedge clk); #1ps;

        // After reset release, counters must be 0
        check11("post_reset_h_count", 11'd0, h_count);
        check11("post_reset_v_count", 11'd0, v_count);

        //----------------------------------------------------------------------
        // T1: h_count wraps at H_TOTAL
        //----------------------------------------------------------------------
        $display("--- T1: h_count wrap ---");
        // Run H_TOTAL - 1 more clocks so the counter reaches H_TOTAL - 1
        pclk(H_TOTAL - 1);
        check11("T1_h_count_at_max", 11'(H_TOTAL - 1), h_count);
        // One more clock: should wrap to 0
        pclk(1);
        check11("T1_h_count_wrapped", 11'd0, h_count);
        // v_count should have incremented from 0 to 1
        check11("T1_v_count_incremented", 11'd1, v_count);

        //----------------------------------------------------------------------
        // T2: h_blank — must assert at h_count == H_ACTIVE, clear at wrap
        //----------------------------------------------------------------------
        $display("--- T2: h_blank ---");
        // We're at h_count=0. Advance to H_ACTIVE - 1 (last active pixel).
        pclk(H_ACTIVE - 1);
        check1("T2_active_before_blank", 1'b0, h_blank);
        // Next clock: h_count == H_ACTIVE → h_blank should assert
        pclk(1);
        check1("T2_h_blank_asserts",    1'b1, h_blank);
        // Stay asserted through FP + SYNC + BP
        pclk(H_FP + H_SYNC + H_BP - 1);
        check1("T2_h_blank_held", 1'b1, h_blank);
        // Next clock: wrap → h_blank de-asserts
        pclk(1);
        check1("T2_h_blank_deasserts", 1'b0, h_blank);

        //----------------------------------------------------------------------
        // T3: h_sync — asserts LOW in [H_SYNC_START, H_SYNC_END)
        //----------------------------------------------------------------------
        $display("--- T3: h_sync ---");
        // h_count is now 0 after the wrap; advance to one before sync start
        pclk(H_SYNC_START - 1);
        check1("T3_h_sync_before_window_high", 1'b1, h_sync);
        // Next clock: h_count == H_SYNC_START → h_sync should go LOW (active-low)
        pclk(1);
        check1("T3_h_sync_asserts_low",  1'b0, h_sync);
        // Advance through sync pulse (96 clocks wide)
        pclk(H_SYNC - 1);
        check1("T3_h_sync_held_low", 1'b0, h_sync);
        // At H_SYNC_END: sync deasserts
        pclk(1);
        check1("T3_h_sync_deasserts_high", 1'b1, h_sync);

        //----------------------------------------------------------------------
        // T4: v_count increment — already checked in T1; run one more line
        //----------------------------------------------------------------------
        $display("--- T4: v_count increments ---");
        begin
            logic [10:0] v_before;
            v_before = v_count;
            // Finish current line (advance to end of this h_count cycle)
            // h_count is now at H_SYNC_END, advance remainder of line
            pclk(H_TOTAL - H_SYNC_END);
            // Now at start of a new line; v_count should be v_before + 1
            check11("T4_v_count_stepped", 11'(v_before + 1), v_count);
        end

        //----------------------------------------------------------------------
        // T5: v_sync — run to the line where V_SYNC_START begins
        //----------------------------------------------------------------------
        $display("--- T5: v_sync ---");
        begin
            // Run to end of v_count = V_SYNC_START - 1 (last active-blank line before vsync)
            // v_count current value
            logic [10:0] cur_v;
            cur_v = v_count;
            // Lines remaining until V_SYNC_START
            // Each line = H_TOTAL clocks; we need (V_SYNC_START - cur_v - 1) more full lines
            // then advance to h_count==0 of V_SYNC_START line.
            begin
                int lines_to_run;
                lines_to_run = int'(V_SYNC_START) - int'(cur_v) - 1;
                if (lines_to_run > 0)
                    pclk(lines_to_run * H_TOTAL);
                // Now on line V_SYNC_START - 1; check v_sync is still high
                check1("T5_v_sync_before_window_high", 1'b1, v_sync);
                // One more full line to reach V_SYNC_START
                pclk(H_TOTAL);
                check1("T5_v_sync_asserts_low", 1'b0, v_sync);
                // Two lines of sync
                pclk(H_TOTAL);
                check1("T5_v_sync_second_line_low", 1'b0, v_sync);
                // One more line → V_SYNC_END → v_sync should de-assert
                pclk(H_TOTAL);
                check1("T5_v_sync_deasserts_high", 1'b1, v_sync);
            end
        end

        //----------------------------------------------------------------------
        // T6: active_video high only in active region
        //----------------------------------------------------------------------
        $display("--- T6: active_video ---");
        begin
            // Run to start of frame (wait for v_count to wrap back to 0)
            int guard;
            guard = 0;
            while ((v_count !== 11'd0 || h_count !== 11'd0) && guard < V_TOTAL * H_TOTAL + 10) begin
                @(posedge clk); #1ps;
                guard++;
            end
            // At (h=0, v=0): active_video should be 1
            check1("T6_active_video_at_origin", 1'b1, active_video);
            // Advance to (H_ACTIVE-1, 0): still active
            pclk(H_ACTIVE - 1);
            check1("T6_active_video_last_active_h", 1'b1, active_video);
            // One more clock: h_count == H_ACTIVE → no longer active
            pclk(1);
            check1("T6_active_video_in_hblank", 1'b0, active_video);
            // Run to (0, V_ACTIVE - 1) last active line, first pixel
            pclk((H_TOTAL - H_ACTIVE) + ((V_ACTIVE - 2) * H_TOTAL));
            check1("T6_active_video_last_line_first_px", 1'b1, active_video);
            // Advance to (0, V_ACTIVE): v_blank → no active_video
            pclk(H_ACTIVE + (H_FP + H_SYNC + H_BP));
            check1("T6_active_video_in_vblank", 1'b0, active_video);
        end

        //----------------------------------------------------------------------
        // T7: reset mid-run
        //----------------------------------------------------------------------
        $display("--- T7: reset mid-run ---");
        // Advance a few lines
        pclk(3 * H_TOTAL + 123);
        // Assert reset
        rst_n = 1'b0;
        @(posedge clk); #1ps;
        check11("T7_h_count_cleared", 11'd0, h_count);
        check11("T7_v_count_cleared", 11'd0, v_count);
        rst_n = 1'b1;

        //----------------------------------------------------------------------
        // Summary
        //----------------------------------------------------------------------
        pclk(10);
        $display("[SUMMARY] vga_syn_counters_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $fatal(1, "vga_syn_counters_tb: %0d checks failed", fail_count);
        $finish;
    end

    // Watchdog: one complete frame plus margin
    initial begin
        #((V_TOTAL * H_TOTAL * 3 + 1000) * CLK_PERIOD * 1ns / 1ns);
        $fatal(1, "vga_syn_counters_tb: simulation exceeded frame budget");
    end

endmodule : vga_syn_counters_tb
`default_nettype wire
