//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        led8_demo_tb.sv
// Module:      led8_demo_tb
// Description: Self-checking bench for led8_demo (iCESugar PMOD-LED and Sipeed PMOD_LEDx8;
//              sipeed_led8 builds the same file). STEP_CLKS = 64 so the animation steps
//              every 64 clocks; the 10 ms button sampling (500,000 clocks) is fixed in the
//              design and kept as is.
//               T1 ChAS: one LED lit, sweeping 0..7..0 one position per step;
//               T2 BTN0 press -> Cnt: the LEDs count up once per step;
//               T3 HAnd: LED k follows SWk (two clocks of synchroniser);
//               T4 ALL: every LED lit; a further press wraps back to ChAS;
//               T5 a press that bounces for 3 ms still advances one mode;
//               T6 board LD0..LD7 always equal the module LEDs (module pins active low;
//                  a second instance with ACTIVE_LOW = 0 drives them active high);
//               T7 the 7-segment display spells each mode name.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module led8_demo_tb;

    localparam int STEP = 64;
    localparam int DTICK = 500_000;

    logic       clk = 0;
    logic       btn0 = 0;
    logic [7:0] sw = 8'h00;
    wire  [7:0] pmod_led, led, pmod_hi, led_hi;
    wire  [6:0] seg, seg_hi;
    wire  [3:0] an, an_hi;
    wire        dp, dp_hi;

    always #10 clk = ~clk;

    led8_demo #(.STEP_CLKS(STEP)) dut (
        .mclk(clk), .btn0(btn0), .sw(sw), .pmod_led(pmod_led), .led(led), .seg(seg), .dp(dp), .an(an));
    led8_demo #(.ACTIVE_LOW(0), .STEP_CLKS(STEP)) dut_hi (
        .mclk(clk), .btn0(btn0), .sw(sw), .pmod_led(pmod_hi), .led(led_hi), .seg(seg_hi), .dp(dp_hi), .an(an_hi));

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // T6 runs on every clock
    int mirror_bad = 0;
    always @(negedge clk) if (pmod_led !== ~led || pmod_hi !== led_hi || led_hi !== led) mirror_bad++;

    task automatic press();
        btn0 = 1; repeat (3 * DTICK) @(negedge clk);
        btn0 = 0; repeat (3 * DTICK) @(negedge clk);
    endtask

    // LED pattern sampled once per step, mid-step
    task automatic samples(input int n, output logic [7:0] q [$]);
        q.delete();
        repeat (n) begin repeat (STEP) @(negedge clk); q.push_back(led); end
    endtask

    // 7-segment glyphs left to right, captured over one full refresh cycle
    task automatic glyphs(output logic [6:0] g [4]);
        repeat (4 * 65536 + 4) begin
            @(negedge clk);
            case (an)
                4'b0111: g[0] = seg;
                4'b1011: g[1] = seg;
                4'b1101: g[2] = seg;
                4'b1110: g[3] = seg;
                default: ;
            endcase
        end
    endtask

    localparam logic [6:0] L_C = 7'h46, L_h = 7'h0B, L_A = 7'h08, L_S = 7'h12, L_n = 7'h2B,
                           L_t = 7'h07, L_H = 7'h09, L_L = 7'h47, L__ = 7'h7F;

    task automatic check_word(input string name, input logic [6:0] e0, e1, e2, e3);
        logic [6:0] g [4];
        glyphs(g);
        check($sformatf("T7 display reads %s (%h %h %h %h)", name, g[0], g[1], g[2], g[3]),
              g[0] === e0 && g[1] === e1 && g[2] === e2 && g[3] === e3);
    endtask

    initial begin
        logic [7:0] q [$];

        // T1 chaser
        repeat (10) @(negedge clk);
        samples(32, q);
        begin
            int bad = 0, p = -1, dir = 1;
            for (int i = 0; i < q.size(); i++) begin
                automatic int k = -1;         // reset each sample (Questa: no implicit static in a loop)
                for (int b = 0; b < 8; b++) if (q[i] === 8'(1 << b)) k = b;
                if (k < 0) bad++;
                else if (p >= 0) begin
                    int e;
                    if (dir == 1) begin if (p == 7) begin e = 6; dir = -1; end else e = p + 1; end
                    else          begin if (p == 0) begin e = 1; dir = 1;  end else e = p - 1; end
                    if (k != e) bad++;
                end
                p = k;
            end
            check($sformatf("T1 ChAS one LED sweeping 0..7..0 (%0d bad of %0d steps)", bad, q.size()), bad == 0);
        end
        check_word("ChAS", L_C, L_h, L_A, L_S);

        // T2 counter
        press();
        samples(20, q);
        begin
            int bad = 0;
            for (int i = 1; i < q.size(); i++) if (q[i] !== 8'(q[i-1] + 1)) bad++;
            check($sformatf("T2 Cnt counts up once per step (%0d bad)", bad), bad == 0);
        end
        check_word("Cnt", L_C, L_n, L_t, L__);

        // T3 switches
        press();
        begin
            int bad = 0;
            for (int v = 0; v < 8; v++) begin
                sw = 8'hA5 ^ 8'(1 << v);
                repeat (2) @(negedge clk);
                if (led !== 8'h00 && led === sw) bad++;      // not yet: two synchroniser clocks + register
                repeat (2) @(negedge clk);
                if (led !== sw) bad++;
            end
            check($sformatf("T3 HAnd LED k follows SWk after the synchroniser (%0d bad)", bad), bad == 0);
        end
        check_word("HAnd", L_H, L_A, L_n, 7'h21);

        // T4 all on, then wrap
        press();
        samples(4, q);
        check($sformatf("T4 ALL every LED lit (%h)", q[$]), q[0] === 8'hFF && q[$] === 8'hFF);
        check_word("ALL", L_A, L_L, L_L, L__);
        press();
        samples(16, q);
        begin int bad = 0; foreach (q[i]) if ($countones(q[i]) != 1) bad++;
              check("T4 a fourth press wraps back to ChAS", bad == 0); end

        // T5 bounce: 3 ms of chatter, then held
        for (int i = 0; i < 150; i++) begin
            btn0 = ~btn0;
            repeat (1000) @(negedge clk);
        end
        btn0 = 1; repeat (3 * DTICK) @(negedge clk);
        for (int i = 0; i < 150; i++) begin
            btn0 = ~btn0;
            repeat (1000) @(negedge clk);
        end
        btn0 = 0; repeat (3 * DTICK) @(negedge clk);
        samples(8, q);
        begin int bad = 0; for (int i = 1; i < q.size(); i++) if (q[i] !== 8'(q[i-1] + 1)) bad++;
              check("T5 a bouncing press advances exactly one mode (ChAS -> Cnt)", bad == 0); end

        check($sformatf("T6 board LEDs equal the module LEDs, both polarities (%0d clocks bad)", mirror_bad), mirror_bad == 0);

        $display("led8_demo_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[led8_demo_tb] SIMULATION PASS");
        else begin
            $display("[led8_demo_tb] SIMULATION FAIL");
            $fatal(1, "led8_demo_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : led8_demo_tb

`default_nettype wire
