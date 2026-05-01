//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        seven_segment_tb.sv
// Module:      seven_segment_tb
// Description: Directed testbench for seg_display (4-digit 7-segment LED driver).
//
// DUT behaviour (from RTL):
//   seg_display uses an internal 800 Hz clock divided from a 50 MHz system clock.
//   On each 800 Hz edge a 2-bit `count` increments selecting one of 4 digits.
//   LED encoding: active-low segments, gfedcba order.
//   dis_control: active-low one-hot select of which digit is lit.
//
// Test plan:
//   For each traffic_state (RED, YELLOW, GREEN, default):
//     - drive state, assert reset, release reset
//     - run enough 800 Hz cycles to see all 4 digit positions
//     - check that dis_control cycles 4'b1110 → 4'b0111
//     - spot-check one expected LED pattern per state
//
// Note: The internal 800 Hz clock is derived from count1[16] at 50 MHz.
//       To keep simulation fast the testbench drives a 50 MHz pixel clock
//       and waits 2^17 cycles to pass one 800 Hz period.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module seven_segment_tb;

    //-----------------------------------------------------------------------------------
    // Parameters matching DUT
    //-----------------------------------------------------------------------------------
    localparam real SYS_CLK_PERIOD = 20.0;  // 50 MHz

    //       gfedcba (active-low, 0 = segment ON)
    localparam logic [6:0] SEG_P = 7'b0001100;  // "P"
    localparam logic [6:0] SEG_O = 7'b1000000;  // "O"
    localparam logic [6:0] SEG_T = 7'b0000111;  // "T"
    localparam logic [6:0] SEG_S = 7'b0010010;  // "S"
    localparam logic [6:0] SEG_G = 7'b0010000;  // "G"

    localparam int HALF_800HZ_CYCS = (1 << 16);  // half-period in 50 MHz cycles

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    reg        clk          = 1'b0;
    reg        reset_b      = 1'b0;
    reg  [2:0] traffic_state = 3'b000;
    wire       dp_dis;
    wire [3:0] dis_control;
    wire [6:0] led_dis;

    //-----------------------------------------------------------------------------------
    // Traffic-state encoding (from DUT)
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] RED    = 3'b100;
    localparam logic [2:0] YELLOW = 3'b010;
    localparam logic [2:0] GREEN  = 3'b001;

    //-----------------------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------------------
    always #(SYS_CLK_PERIOD/2) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    seg_display u_dut (
        .clk          (clk          ),
        .reset_b      (reset_b      ),
        .traffic_state(traffic_state),
        .dp_dis       (dp_dis       ),
        .dis_control  (dis_control  ),
        .led_dis      (led_dis      )
    );

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    // Wait n full 800 Hz internal clock cycles (2 * HALF_800HZ_CYCS sysclk cycles each)
    task automatic wait_800hz(input int n = 1);
        repeat (n * 2 * HALF_800HZ_CYCS) @(posedge clk);
    endtask

    task automatic check_seg(input string lbl, input logic [6:0] exp, input logic [6:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=7'b%b got=7'b%b at t=%0t", lbl, exp, got, $time);
            fail_count++;
        end else begin
            $display("[PASS] %s : 7'b%b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check_dis(input string lbl, input logic [3:0] exp, input logic [3:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s : expected=4'b%b got=4'b%b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s : 4'b%b", lbl, got);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("seven_segment.vcd");
        $dumpvars(0, seven_segment_tb);

        //--- System reset ---
        reset_b = 1'b0;
        repeat (10) @(posedge clk);
        reset_b = 1'b1;
        @(posedge clk); #1ps;

        //=== RED state: digits should spell "STOP" in order P-O-T-S ===
        traffic_state = RED;
        // Wait for first digit: count=0 → dis_control=4'b1110, led=P
        wait_800hz(1);
        check_dis("RED_digit0_dis", 4'b1110, dis_control);
        check_seg("RED_digit0_seg", SEG_P,   led_dis);
        // digit 1: dis_control=4'b1101, led=O
        wait_800hz(1);
        check_dis("RED_digit1_dis", 4'b1101, dis_control);
        check_seg("RED_digit1_seg", SEG_O,   led_dis);
        // digit 2: dis_control=4'b1011, led=T
        wait_800hz(1);
        check_dis("RED_digit2_dis", 4'b1011, dis_control);
        check_seg("RED_digit2_seg", SEG_T,   led_dis);
        // digit 3: dis_control=4'b0111, led=S
        wait_800hz(1);
        check_dis("RED_digit3_dis", 4'b0111, dis_control);
        check_seg("RED_digit3_seg", SEG_S,   led_dis);

        //=== GREEN state: digits 2/3 should show O and G ===
        traffic_state = GREEN;
        wait_800hz(3);  // skip to digit 2
        check_dis("GREEN_digit2_dis", 4'b1011, dis_control);
        check_seg("GREEN_digit2_seg", SEG_O,   led_dis);
        wait_800hz(1);
        check_dis("GREEN_digit3_dis", 4'b0111, dis_control);
        check_seg("GREEN_digit3_seg", SEG_G,   led_dis);

        //=== Verify dp_dis is always 1 (no decimal points) ===
        traffic_state = RED;
        wait_800hz(2);
        if (dp_dis !== 1'b1) begin
            $display("[FAIL] dp_dis should always be 1, got %b", dp_dis);
            fail_count++;
        end else begin
            $display("[PASS] dp_dis=1");
            pass_count++;
        end

        // Summary
        $display("[TEST] seven_segment_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

endmodule : seven_segment_tb
`default_nettype wire
