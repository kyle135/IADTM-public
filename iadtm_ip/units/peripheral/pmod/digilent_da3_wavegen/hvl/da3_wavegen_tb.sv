//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        da3_wavegen_tb.sv
// Module:      da3_wavegen_tb
// Description: Self-checking bench for da3_wavegen (VER-042). A PmodDA3 (AD5541A) model
//              shifts DIN in on each SCLK rise while CS# is low and latches the 16-bit
//              word when CS# rises (LDAC# is tied low). Checks:
//                T1 SPI framing: exactly 16 SCLK rises per CS# frame, SCLK low while CS#
//                   is high, LDAC# low, one frame every 200 clocks (250 kS/s at 50 MHz);
//                T2 BTN2 sends full scale ($FFFF), BTN1 mid scale ($8000);
//                T3 sawtooth (SW[7:6] = 10): each word is the last plus SW[5:0] * 2048 /
//                   65536, give or take one, wrapping at 65536;
//                T4 triangle (01): words rise then fall, the step size matching T3;
//                T5 square (11): only $0000 and $FFFF are sent, and both appear;
//                T6 sine (00): words cover nearly the full range and both halves;
//                T7 the LEDs show the switches.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module da3_wavegen_tb;

    logic       clk = 1'b0;
    logic [7:0] sw = 8'h00;
    logic       btn1 = 1'b0, btn2 = 1'b0;
    wire        cs_n, din, ldac_n, sclk, dp;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire  [3:0] an;

    int errors = 0;
    int checks = 0;

    always #10 clk = ~clk;

    da3_wavegen dut (.mclk(clk), .sw(sw), .btn1(btn1), .btn2(btn2), .da_cs_n(cs_n), .da_din(din),
                     .da_ldac_n(ldac_n), .da_sclk(sclk), .led(led), .seg(seg), .dp(dp), .an(an));

    // DAC model
    logic [15:0] shreg;
    int          nbits;
    int          frame_bad = 0;
    longint      t_frame [$];
    logic [15:0] words [$];
    // A frame is CS# falling to CS# rising. in_frame keeps the X-to-1 change of CS#'s
    // initial value at time 0, a posedge in Questa, from counting as an empty frame.
    bit          in_frame = 1'b0;
    always @(posedge sclk) if (!cs_n) begin shreg = {shreg[14:0], din}; nbits++; end
    always @(negedge cs_n) begin nbits = 0; in_frame = 1'b1; t_frame.push_back($time); end
    always @(posedge cs_n) if (in_frame) begin
        in_frame = 1'b0;
        if (nbits != 16) frame_bad++;
        words.push_back(shreg);
    end
    always @(posedge clk) if (cs_n && sclk) frame_bad++;

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    // Collect n words after flushing the pipeline (two frames).
    task automatic collect(input int n, output logic [15:0] w [$]);
        repeat (2) @(posedge cs_n);
        words.delete();
        repeat (n) @(posedge cs_n);
        #1 w = words;
    endtask

    function automatic int wrap_diff(input logic [15:0] a, input logic [15:0] b);  // b - a mod 2^16
        return int'(16'(b - a));
    endfunction

    logic [15:0] w [$];
    initial begin
        repeat (10) @(negedge clk);

        // T1 framing and rate
        collect(20, w);
        check($sformatf("T1 16 SCLK rises per frame, SCLK idle low (%0d bad)", frame_bad), frame_bad == 0);
        check("T1 LDAC# tied low", ldac_n === 1'b0);
        check($sformatf("T1 frame period 200 clocks (%0d ns)", t_frame[$] - t_frame[$-1]),
              t_frame[$] - t_frame[$-1] == 200 * 20);

        // T2 buttons
        btn2 = 1'b1; collect(4, w);
        check($sformatf("T2 BTN2 sends $FFFF (%h)", w[$]), w[$] === 16'hFFFF);
        btn2 = 1'b0; btn1 = 1'b1; collect(4, w);
        check($sformatf("T2 BTN1 sends $8000 (%h)", w[$]), w[$] === 16'h8000);
        btn1 = 1'b0;

        // T3 sawtooth, SW[5:0] = 40: step 40 * 2048 / 65536 = 1.25
        sw = 8'b10_101000; collect(200, w);
        begin
            int bad = 0;
            for (int i = 1; i < w.size(); i++) begin
                automatic int d = wrap_diff(w[i-1], w[i]);
                if (d != 1 && d != 2) bad++;
            end
            check($sformatf("T3 sawtooth steps of 1.25 (%0d bad of %0d)", bad, w.size() - 1), bad == 0);
        end
        check("T7 LEDs show the switches", led === sw);

        // Faster sawtooth to see the wrap: SW[5:0] = 63, step 1.97; 33,300 frames per period.
        sw = 8'b10_111111; collect(300, w);
        begin
            int bad = 0;
            for (int i = 1; i < w.size(); i++) begin
                automatic int d = wrap_diff(w[i-1], w[i]);
                if (d != 1 && d != 2) bad++;
            end
            check($sformatf("T3 sawtooth steps of 1.97 (%0d bad)", bad), bad == 0);
        end

        // T4 triangle, SW[5:0] = 63: |step| 3.9
        sw = 8'b01_111111; collect(400, w);
        begin
            int bad = 0, full_steps = 0;
            for (int i = 1; i < w.size(); i++) begin
                automatic int d = int'(w[i]) - int'(w[i-1]);
                if (d > 4 || d < -4) bad++;                      // no jumps
                if (d == 3 || d == 4 || d == -3 || d == -4) full_steps++;
            end
            check($sformatf("T4 triangle steps of 3.9 (%0d jumps, %0d of %0d full steps)", bad, full_steps, w.size() - 1),
                  bad == 0 && full_steps >= (w.size() - 1) * 9 / 10);
        end

        // T5 square
        sw = 8'b11_111111;
        begin
            bit lo = 0, hi = 0; int bad = 0;
            collect(40000, w);
            foreach (w[i]) begin
                if (w[i] === 16'h0000) lo = 1; else if (w[i] === 16'hFFFF) hi = 1; else bad++;
            end
            check($sformatf("T5 square sends only $0000/$FFFF (%0d others)", bad), bad == 0);
            check("T5 square sends both levels", lo && hi);
        end

        // T6 sine
        sw = 8'b00_111111;
        begin
            logic [15:0] mn = 16'hFFFF, mx = 16'h0000;
            collect(40000, w);
            foreach (w[i]) begin if (w[i] < mn) mn = w[i]; if (w[i] > mx) mx = w[i]; end
            check($sformatf("T6 sine spans the range (%h..%h)", mn, mx), mn < 16'h0400 && mx > 16'hFC00);
        end

        $display("da3_wavegen_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[da3_wavegen_tb] SIMULATION PASS");
        else begin
            $display("[da3_wavegen_tb] SIMULATION FAIL");
            $fatal(1, "da3_wavegen_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : da3_wavegen_tb
`default_nettype wire
