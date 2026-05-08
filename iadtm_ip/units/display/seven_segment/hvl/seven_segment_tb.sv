// ============================================================================
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        seven_segment_tb.sv
// Module:      seg_display_tb
// Description: iverilog-compatible directed TB for seg_display
//              (4-digit 7-segment LED driver with internal slowclock divider).
//
// Strategy:
//   - Override slowclock MSB parameter via defparam from 16 to 2 so that
//     clk_800Hz has an 8-system-clock period instead of 2^17 clocks.
//   - Sync on @(posedge u_seg.clk_800Hz) to sample DUT outputs.
//
// Tests:
//   T1 - RED    state: digits spell "STOP" (P,O,T,S at positions 0-3)
//   T2 - YELLOW state: digits spell "RUN-" (empty,N,U,R at positions 0-3)
//   T3 - GREEN  state: digits spell "GO--" (empty,empty,O,G at positions 0-3)
//   T4 - DEFAULT state: digits spell "NONE" (E,N,O,N at positions 0-3)
//   T5 - dp_dis is always 1'b1
//   T6 - Async reset forces idle outputs immediately
// ============================================================================
`timescale 1ns/1ps

module seg_display_tb;

    // -------------------------------------------------------------------------
    // Override slowclock divisor: MSB=2 → counter[2:0], period=8 sys clocks
    // -------------------------------------------------------------------------
    defparam u_seg.my_clock.MSB = 2;

    // -------------------------------------------------------------------------
    // DUT signal declarations
    // -------------------------------------------------------------------------
    reg        clk;
    reg        reset_b;
    reg  [2:0] traffic_state;
    wire       dp_dis;
    wire [3:0] dis_control;
    wire [6:0] led_dis;

    // -------------------------------------------------------------------------
    // Traffic-state encoding (matches DUT parameters)
    // -------------------------------------------------------------------------
    localparam [2:0] RED    = 3'b100;
    localparam [2:0] YELLOW = 3'b010;
    localparam [2:0] GREEN  = 3'b001;

    // -------------------------------------------------------------------------
    // Expected LED segment patterns (from DUT gfedcba parameter list)
    // -------------------------------------------------------------------------
    localparam [6:0] SEG_P     = 7'b0001100;
    localparam [6:0] SEG_O     = 7'b1000000;
    localparam [6:0] SEG_T     = 7'b0000111;
    localparam [6:0] SEG_S     = 7'b0010010;
    localparam [6:0] SEG_R     = 7'b0101111;
    localparam [6:0] SEG_U     = 7'b1000001;
    localparam [6:0] SEG_N     = 7'b0101011;
    localparam [6:0] SEG_G     = 7'b0010000;
    localparam [6:0] SEG_E     = 7'b0000110;
    localparam [6:0] SEG_EMPTY = 7'b1111111;

    // -------------------------------------------------------------------------
    // Scoreboard
    // -------------------------------------------------------------------------
    integer pass_count;
    integer fail_count;

    // -------------------------------------------------------------------------
    // System clock: 10 ns period
    // -------------------------------------------------------------------------
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    seg_display u_seg (
        .clk          (clk          ),
        .reset_b      (reset_b      ),
        .traffic_state(traffic_state),
        .dp_dis       (dp_dis       ),
        .dis_control  (dis_control  ),
        .led_dis      (led_dis      )
    );

    // -------------------------------------------------------------------------
    // Check tasks (no string type, no default args - iverilog compatible)
    // -------------------------------------------------------------------------
    task check_seg;
        input [127:0] lbl;
        input [6:0]   expected;
        input [6:0]   got;
        begin
            if (expected !== got) begin
                $display("[FAIL] %0s led_dis : exp=7'b%b got=7'b%b", lbl, expected, got);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s led_dis : 7'b%b", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_dis;
        input [127:0] lbl;
        input [3:0]   expected;
        input [3:0]   got;
        begin
            if (expected !== got) begin
                $display("[FAIL] %0s dis_ctrl: exp=4'b%b got=4'b%b", lbl, expected, got);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s dis_ctrl: 4'b%b", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    initial begin
        pass_count    = 0;
        fail_count    = 0;
        reset_b       = 1'b0;
        traffic_state = 3'b000;

        // Assert reset for a few system clocks, then release
        repeat (4) @(posedge clk);
        reset_b = 1'b1;

        // =====================================================================
        // T1 - RED state: P, O, T, S at positions 0-3
        // =====================================================================
        traffic_state = RED;
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T1_RED_d0", 4'b1110, dis_control);
        check_seg("T1_RED_d0", SEG_P,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T1_RED_d1", 4'b1101, dis_control);
        check_seg("T1_RED_d1", SEG_O,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T1_RED_d2", 4'b1011, dis_control);
        check_seg("T1_RED_d2", SEG_T,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T1_RED_d3", 4'b0111, dis_control);
        check_seg("T1_RED_d3", SEG_S,   led_dis);

        // =====================================================================
        // T2 - YELLOW state: empty, N, U, R at positions 0-3
        // =====================================================================
        traffic_state = YELLOW;
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T2_YLW_d0", 4'b1110, dis_control);
        check_seg("T2_YLW_d0", SEG_EMPTY, led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T2_YLW_d1", 4'b1101, dis_control);
        check_seg("T2_YLW_d1", SEG_N,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T2_YLW_d2", 4'b1011, dis_control);
        check_seg("T2_YLW_d2", SEG_U,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T2_YLW_d3", 4'b0111, dis_control);
        check_seg("T2_YLW_d3", SEG_R,   led_dis);

        // =====================================================================
        // T3 - GREEN state: empty, empty, O, G at positions 0-3
        // =====================================================================
        traffic_state = GREEN;
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T3_GRN_d0", 4'b1110, dis_control);
        check_seg("T3_GRN_d0", SEG_EMPTY, led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T3_GRN_d1", 4'b1101, dis_control);
        check_seg("T3_GRN_d1", SEG_EMPTY, led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T3_GRN_d2", 4'b1011, dis_control);
        check_seg("T3_GRN_d2", SEG_O,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T3_GRN_d3", 4'b0111, dis_control);
        check_seg("T3_GRN_d3", SEG_G,   led_dis);

        // =====================================================================
        // T4 - DEFAULT state (3'b000): E, N, O, N at positions 0-3
        // =====================================================================
        traffic_state = 3'b000;
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T4_DEF_d0", 4'b1110, dis_control);
        check_seg("T4_DEF_d0", SEG_E,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T4_DEF_d1", 4'b1101, dis_control);
        check_seg("T4_DEF_d1", SEG_N,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T4_DEF_d2", 4'b1011, dis_control);
        check_seg("T4_DEF_d2", SEG_O,   led_dis);
        @(posedge u_seg.clk_800Hz); #1;
        check_dis("T4_DEF_d3", 4'b0111, dis_control);
        check_seg("T4_DEF_d3", SEG_N,   led_dis);

        // =====================================================================
        // T5 - dp_dis should always be 1 (combinational assign dp_dis=1'b1)
        // =====================================================================
        if (dp_dis !== 1'b1) begin
            $display("[FAIL] T5_dp_dis : expected 1 got %b", dp_dis);
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T5_dp_dis : 1'b1");
            pass_count = pass_count + 1;
        end

        // =====================================================================
        // T6 - Async reset: negedge reset_b forces idle outputs immediately
        // =====================================================================
        traffic_state = RED;
        repeat (2) @(posedge clk);
        reset_b = 1'b0;
        #1;
        check_dis("T6_rst_dis", 4'b1111,   dis_control);
        check_seg("T6_rst_seg", SEG_EMPTY, led_dis);
        reset_b = 1'b1;

        // =====================================================================
        // Summary
        // =====================================================================
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $display("[TEST] FAILED");
        $finish;
    end

endmodule : seg_display_tb
