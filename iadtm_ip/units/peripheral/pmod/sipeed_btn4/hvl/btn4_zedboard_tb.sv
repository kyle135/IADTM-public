//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        btn4_zedboard_tb.sv
// Module:      btn4_zedboard_tb
// Description: Self-checking bench for btn4_zedboard (ZedBoard JB + Sipeed PMOD_BTN4, or any
//              key matrix). SCAN_TICK = 10 so one scan of the eight lines is 360 clocks.
//              The bench resolves the JB lines itself: the line the scanner drives is low, a
//              pressed matrix key joins its two lines, a pressed single-line key grounds its
//              line, line 7 (JB10) is grounded throughout like a GND pin, and every other
//              line reads high (pull-up).
//               T1 idle: "--", LEDs 0, and the line grounded from reset is not shown as a key;
//               T2 matrix key JB2-JB9 (lines 1, 6): "29", LD1 and LD6;
//               T3 release: back to "--";
//               T4 single-line key on JB7 (line 4): "b7", LD4;
//               T5 two matrix keys: the pair with the lowest line is shown, all four LEDs lit;
//               T6 a press shorter than STABLE_SCANS scans changes nothing;
//               T7 BTNL / BTNR hold the left / right digit;
//               T8 BTNC: LEDs off, display blank.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module btn4_zedboard_tb;

    localparam int TICK = 10;
    localparam int SCAN = 9 * 4 * TICK;          // 360 clocks
    localparam int STABLE = 16;

    logic       clk = 0;
    logic       btn_c = 1;
    logic [3:0] btn = 4'b0000;                   // {U, D, L, R}
    wire  [7:0] led;
    wire  [6:0] seg;
    wire        sel;
    wire  [7:0] kp;

    always #5 clk = ~clk;

    btn4_zedboard #(.SCAN_TICK(TICK), .STABLE_SCANS(STABLE)) dut (
        .i_clk_100(clk), .i_btn_c(btn_c), .i_btn(btn), .i_sw(8'h00), .o_led(led),
        .o_dt_seg(seg), .o_dt_sel(sel), .io_kp(kp));

    // ------------------------------------------------------------------ key matrix
    logic [7:0] gnd = 8'h80;                     // lines tied to ground (line 7 always)
    logic [2:0] pa [2], pb [2];                  // matrix keys (two possible)
    bit         pon [2] = '{0, 0};

    logic [7:0] low;
    always_comb begin
        low = gnd | ((dut.r_line < 4'd8) ? (8'd1 << dut.r_line[2:0]) : 8'h00);
        for (int pass = 0; pass < 2; pass++)
            for (int k = 0; k < 2; k++)
                if (pon[k] && (low[pa[k]] || low[pb[k]])) begin low[pa[k]] = 1'b1; low[pb[k]] = 1'b1; end
    end
    for (genvar k = 0; k < 8; k++) begin : g_line
        assign kp[k] = (dut.r_line == 4'(k)) ? 1'bz : !low[k];
    end

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    localparam logic [6:0] HEX [16] = '{7'h40, 7'h79, 7'h24, 7'h30, 7'h19, 7'h12, 7'h02, 7'h78,
                                        7'h00, 7'h10, 7'h08, 7'h03, 7'h46, 7'h21, 7'h06, 7'h0E};
    localparam logic [6:0] DASH = 7'h3F, L_B = 7'h03;

    task automatic digits(output logic [6:0] l, output logic [6:0] r);
        l = 7'h7F; r = 7'h7F;
        repeat (420_000) begin
            @(negedge clk);
            if (seg !== 7'h7F) begin if (sel) l = seg; else r = seg; end
        end
    endtask

    task automatic settle(); repeat ((STABLE + 4) * SCAN) @(negedge clk); endtask

    task automatic expect_disp(input string name, input logic [6:0] el, er, input logic [7:0] eled);
        logic [6:0] l, r;
        digits(l, r);
        check($sformatf("%s: display %h %h, expected %h %h; LEDs %h, expected %h", name, l, r, el, er, led, eled),
              l === el && r === er && led === eled);
    endtask

    initial begin
        repeat (20) @(negedge clk);
        btn_c = 0;
        settle(); settle();

        // T1
        expect_disp("T1 idle with JB10 grounded from reset", DASH, DASH, 8'h00);

        // T2 / T3
        pa[0] = 3'd1; pb[0] = 3'd6; pon[0] = 1;
        settle();
        expect_disp("T2 matrix key JB2-JB9", HEX[2], HEX[9], 8'h42);
        pon[0] = 0;
        settle();
        expect_disp("T3 release", DASH, DASH, 8'h00);

        // T4
        gnd[4] = 1'b1;
        settle();
        expect_disp("T4 single-line key on JB7", L_B, HEX[7], 8'h10);
        gnd[4] = 1'b0;
        settle();
        expect_disp("T4 release", DASH, DASH, 8'h00);

        // T5 two matrix keys: lines 2-5 and 0-3 -> pair (0,3) = JB1-JB4
        pa[0] = 3'd2; pb[0] = 3'd5; pon[0] = 1;
        pa[1] = 3'd0; pb[1] = 3'd3; pon[1] = 1;
        settle();
        expect_disp("T5 two keys: lowest pair JB1-JB4 shown", HEX[1], HEX[4], 8'h2D);
        pon[0] = 0; pon[1] = 0;
        settle();

        // T6 short press: STABLE_SCANS - 6 scans
        pa[0] = 3'd1; pb[0] = 3'd2; pon[0] = 1;
        repeat ((STABLE - 6) * SCAN) @(negedge clk);
        pon[0] = 0;
        begin
            int bad = 0;
            repeat ((STABLE + 4) * SCAN) begin @(negedge clk); if (led !== 8'h00) bad++; end
            check($sformatf("T6 a press shorter than %0d scans does not show (%0d clocks lit)", STABLE, bad), bad == 0);
        end
        expect_disp("T6 display unchanged", DASH, DASH, 8'h00);

        // T7 holds, with a key down so the digits differ
        pa[0] = 3'd1; pb[0] = 3'd6; pon[0] = 1;
        settle();
        btn[1] = 1; repeat (5000) @(negedge clk);
        begin int bad = 0; repeat (300_000) begin @(negedge clk); if (sel !== 1'b1 || seg !== HEX[2]) bad++; end
              check($sformatf("T7 BTNL holds the left digit (%0d)", bad), bad == 0); end
        btn[1] = 0; btn[0] = 1; repeat (5000) @(negedge clk);
        begin int bad = 0; repeat (300_000) begin @(negedge clk); if (sel !== 1'b0 || seg !== HEX[9]) bad++; end
              check($sformatf("T7 BTNR holds the right digit (%0d)", bad), bad == 0); end
        btn[0] = 0;

        // T8
        btn_c = 1; repeat (10) @(negedge clk);
        check($sformatf("T8 BTNC: LEDs off, display blank (%h, %h)", led, seg), led === 8'h00 && seg === 7'h7F);
        btn_c = 0;

        $display("btn4_zedboard_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[btn4_zedboard_tb] SIMULATION PASS");
        else begin
            $display("[btn4_zedboard_tb] SIMULATION FAIL");
            $fatal(1, "btn4_zedboard_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : btn4_zedboard_tb

`default_nettype wire
