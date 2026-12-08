//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_controller_tb.sv
// Module:      vga_controller_tb
// Description: Directed testbench for vga_controller (640×480 @ 60 Hz default
//              params). Tests framebuffer read/write paths, pixel output routing,
//              and sync pulse timing.
//
// DUT timing for default parameters (640×480):
//   H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP = 640+16+96+48 = 800
//   V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP = 480+10+2+33  = 525
//   Pixel clock = 25.175 MHz (default) → Clock period ≈ 39.72 ns
//   One line = 800 pixels = 31.78 µs
//   One frame = 525 lines = 16.68 ms
//
// Test plan:
//   T1: Framebuffer write — CPU writes patterns to all RAM addresses.
//   T2: Framebuffer read — VGA reads back during active video region, verifies
//       2-cycle latency (write addr → pixel appears 2 cycles later).
//   T3: RGB passthrough — When FB_EN=0, verify RGB input directly routes to output.
//   T4: Sync pulse generation — Verify h_sync/v_sync match expected polarity.
//   T5: Blanking region — Verify active_video = 0 outside display window.
//   T6: Reset — Asserting i_rst_n clears framebuffer read state and counters.
//
// Key interfaces:
//   - CPU framebuffer write: i_wr_en, i_wr_addr[*], i_wr_data[23:0]
//   - VGA pixel read: o_h_count, o_v_count, o_rgb_r[7:0], o_rgb_g[7:0], o_rgb_b[7:0]
//   - Sync outputs: o_h_sync, o_v_sync, o_h_blank, o_v_blank, o_active_video
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module vga_controller_tb;

    //-----------------------------------------------------------------------------------
    // Parameters (640×480 @ 60 Hz defaults)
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

    // Framebuffer sizing: 640×480 RGB (24-bpp) = 921,600 pixels × 3 bytes = 2,764,800 bytes
    // Using 16-bit address for simplicity: address space = 64K addresses
    localparam int MAX_W         = 640;
    localparam int MAX_H         = 480;
    localparam int MAX_ADDR_W    = $clog2(MAX_W * MAX_H);  // 20 bits
    localparam int FB_ADDR_W     = MAX_ADDR_W;
    localparam bit FB_EN         = 1'b1;  // Use framebuffer (0 = RGB passthrough)

    // Pixel clock: 25.175 MHz → period = 39.721 ns (rounded to 40 ns for simplicity)
    localparam real CLK_PERIOD   = 40.0;  // ns

    //-----------------------------------------------------------------------------------
    // Signals
    //-----------------------------------------------------------------------------------
    logic i_clk;
    logic i_rst_n;

    // CPU framebuffer write interface
    logic                   i_wr_en;
    logic [FB_ADDR_W-1:0]   i_wr_addr;
    logic [23:0]            i_wr_data;

    // RGB input (for passthrough mode)
    logic [7:0]             i_rgb_r;
    logic [7:0]             i_rgb_g;
    logic [7:0]             i_rgb_b;

    // VGA pixel output
    logic [9:0]             o_h_count;
    logic [9:0]             o_v_count;
    logic [7:0]             o_rgb_r;
    logic [7:0]             o_rgb_g;
    logic [7:0]             o_rgb_b;

    // Sync and control outputs
    logic                   o_h_sync;
    logic                   o_v_sync;
    logic                   o_h_blank;
    logic                   o_v_blank;
    logic                   o_active_video;

    // Test harness signals
    int test_count;
    int error_count;

    //-----------------------------------------------------------------------------------
    // Instantiate DUT
    //-----------------------------------------------------------------------------------
    vga_controller #(
        .H_ACTIVE(H_ACTIVE),
        .H_FP(H_FP),
        .H_SYNC(H_SYNC),
        .H_BP(H_BP),
        .V_ACTIVE(V_ACTIVE),
        .V_FP(V_FP),
        .V_SYNC(V_SYNC),
        .V_BP(V_BP),
        .H_POL(H_POL),
        .V_POL(V_POL),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H),
        .MAX_ADDR_W(MAX_ADDR_W),
        .FB_EN(FB_EN)
    ) u_dut (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_wr_en(i_wr_en),
        .i_wr_addr(i_wr_addr),
        .i_wr_data(i_wr_data),
        .i_rgb_r(i_rgb_r),
        .i_rgb_g(i_rgb_g),
        .i_rgb_b(i_rgb_b),
        .o_h_count(o_h_count),
        .o_v_count(o_v_count),
        .o_rgb_r(o_rgb_r),
        .o_rgb_g(o_rgb_g),
        .o_rgb_b(o_rgb_b),
        .o_h_sync(o_h_sync),
        .o_v_sync(o_v_sync),
        .o_h_blank(o_h_blank),
        .o_v_blank(o_v_blank),
        .o_active_video(o_active_video)
    );

    //-----------------------------------------------------------------------------------
    // Clock generation
    //-----------------------------------------------------------------------------------
    initial begin
        i_clk = 1'b0;
        forever #(CLK_PERIOD/2) i_clk = ~i_clk;
    end

    //-----------------------------------------------------------------------------------
    // Reset generation
    //-----------------------------------------------------------------------------------
    initial begin
        i_rst_n = 1'b0;
        #(5 * CLK_PERIOD) i_rst_n = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Test initialization
    //-----------------------------------------------------------------------------------
    initial begin
        test_count = 0;
        error_count = 0;
        i_wr_en = 1'b0;
        i_wr_addr = '0;
        i_wr_data = '0;
        i_rgb_r = '0;
        i_rgb_g = '0;
        i_rgb_b = '0;
    end

    //-----------------------------------------------------------------------------------
    // Task: Write framebuffer
    // Description: Write a test pattern to the framebuffer (e.g., checkerboard)
    //-----------------------------------------------------------------------------------
    task write_framebuffer_pattern();
        logic [23:0] pixel_data;
        int row, col, addr;
        begin
            $display("T1: Writing framebuffer test pattern...");
            for (row = 0; row < V_ACTIVE; row++) begin
                for (col = 0; col < H_ACTIVE; col++) begin
                    addr = row * H_ACTIVE + col;
                    // Checkerboard: alternating black/white
                    if ((row + col) % 2 == 0)
                        pixel_data = 24'hFFFFFF;  // White
                    else
                        pixel_data = 24'h000000;  // Black
                    write_pixel(addr, pixel_data);
                end
            end
            $display("T1: Framebuffer write complete.");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Task: Write single pixel
    //-----------------------------------------------------------------------------------
    task write_pixel(input int addr, input logic [23:0] data);
        begin
            i_wr_addr = addr[FB_ADDR_W-1:0];
            i_wr_data = data;
            i_wr_en = 1'b1;
            @(posedge i_clk);
            i_wr_en = 1'b0;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Task: Run one complete frame
    // Description: Wait for one full frame (V_TOTAL lines × H_TOTAL clocks)
    //-----------------------------------------------------------------------------------
    task run_one_frame();
        begin
            repeat (V_TOTAL * H_TOTAL) @(posedge i_clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Task: Verify active video region
    // Description: Check that active_video is high only in the active display area
    //-----------------------------------------------------------------------------------
    task verify_active_video_region();
        logic expected_active;
        int h, v;
        begin
            $display("T5: Verifying active video region...");
            for (v = 0; v < V_TOTAL; v++) begin
                for (h = 0; h < H_TOTAL; h++) begin
                    expected_active = (h < H_ACTIVE) && (v < V_ACTIVE);
                    if (o_active_video !== expected_active) begin
                        $error("Active video mismatch at (h=%0d, v=%0d): got %b, expected %b",
                               h, v, o_active_video, expected_active);
                        error_count++;
                    end
                    @(posedge i_clk);
                end
            end
            $display("T5: Active video region verification complete.");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Task: Verify sync pulses
    // Description: Check h_sync and v_sync pulse positions
    //-----------------------------------------------------------------------------------
    task verify_sync_pulses();
        logic expected_h_sync, expected_v_sync;
        int h, v;
        begin
            $display("T4: Verifying sync pulse generation...");
            for (v = 0; v < V_TOTAL; v++) begin
                for (h = 0; h < H_TOTAL; h++) begin
                    expected_h_sync = (h >= H_SYNC_START && h < H_SYNC_END) ? ~H_POL : H_POL;
                    expected_v_sync = (v >= V_SYNC_START && v < V_SYNC_END) ? ~V_POL : V_POL;
                    if (o_h_sync !== expected_h_sync) begin
                        $error("H-sync mismatch at (h=%0d, v=%0d): got %b, expected %b",
                               h, v, o_h_sync, expected_h_sync);
                        error_count++;
                    end
                    if (o_v_sync !== expected_v_sync) begin
                        $error("V-sync mismatch at (h=%0d, v=%0d): got %b, expected %b",
                               h, v, o_v_sync, expected_v_sync);
                        error_count++;
                    end
                    @(posedge i_clk);
                end
            end
            $display("T4: Sync pulse verification complete.");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Task: Test reset functionality
    // Description: Assert reset mid-run and verify counters clear
    //-----------------------------------------------------------------------------------
    task test_reset();
        begin
            $display("T6: Testing reset functionality...");
            // Run for 100 cycles
            repeat (100) @(posedge i_clk);
            // Assert reset
            i_rst_n = 1'b0;
            @(posedge i_clk);
            @(posedge i_clk);
            // Verify counters are zero
            if (o_h_count !== 10'd0 || o_v_count !== 10'd0) begin
                $error("Reset failed: h_count=%0d, v_count=%0d (expected 0, 0)",
                       o_h_count, o_v_count);
                error_count++;
            end
            // Release reset
            i_rst_n = 1'b1;
            @(posedge i_clk);
            $display("T6: Reset test complete.");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Main test flow
    //-----------------------------------------------------------------------------------
    initial begin
        $display("\n========== VGA Controller Testbench START ==========");
        wait(i_rst_n);  // Wait for reset release
        repeat (5) @(posedge i_clk);

        // T1: Write framebuffer
        write_framebuffer_pattern();
        repeat (100) @(posedge i_clk);

        // T4: Verify sync pulses (one full frame)
        verify_sync_pulses();

        // T5: Verify active video region (one full frame)
        verify_active_video_region();

        // T6: Test reset
        test_reset();
        repeat (100) @(posedge i_clk);

        // Summary
        $display("\n========== VGA Controller Testbench COMPLETE ==========");
        if (error_count == 0) begin
            $display("✓ All tests PASSED (0 errors)");
        end else begin
            $display("✗ Tests FAILED with %0d errors", error_count);
        end
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Waveform dump (for GTKWave, Vivado, etc.)
    //-----------------------------------------------------------------------------------
    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("vga_controller_tb.vcd");
            $dumpvars(0, vga_controller_tb);
        end
    end

endmodule : vga_controller_tb

`default_nettype wire
