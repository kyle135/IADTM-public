//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        seg7_top_tb.sv
// Module:      seg7_top_tb
// Description: Smoke bench for the Basys 2 seg7 target (seg7_top with seven_segment),
//              built with CLK_HZ = 100,000 and STEP_HZ = 10 so the counter steps every
//              10,000 clocks and each digit is lit for 125 clocks.
//               S1 power-on reset, then the display reads {count, SW} as four hex digits,
//                  digit 3 leftmost, one digit lit at a time (anodes one-hot, active low);
//               S2 LD7..LD0 show SW after the two-flop synchroniser;
//               S3 the count steps once per STEP and shows on the two left digits;
//               S4 BTNk lights decimal point k; BTN3 also clears and holds the count.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module seg7_top_tb;
    localparam int STEP = 10_000;

    logic       clk = 0;
    logic [3:0] btn = 4'b0000;
    logic [7:0] sw  = 8'h5C;
    wire  [7:0] led;
    wire  [3:0] an;
    wire        ca, cb, cc, cd, ce, cf, cg, dpo;
    always #10 clk = ~clk;

    seg7_top #(.CLK_HZ(100_000), .STEP_HZ(10)) dut (
        .i_clk(clk), .btn(btn), .sw(sw), .led(led), .o_seg_an(an),
        .o_seg_ca(ca), .o_seg_cb(cb), .o_seg_cc(cc), .o_seg_cd(cd), .o_seg_ce(ce), .o_seg_cf(cf),
        .o_seg_cg(cg), .o_seg_dp(dpo));

    int errors = 0;
    task automatic check(input string name, input bit cond);
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    localparam logic [6:0] HEX [16] = '{7'h40, 7'h79, 7'h24, 7'h30, 7'h19, 7'h12, 7'h02, 7'h78,
                                        7'h00, 7'h10, 7'h08, 7'h03, 7'h46, 7'h21, 7'h06, 7'h0E};

    // Digits left to right (g[0] = digit 3), each {dp, g..a}; also checks one-hot anodes
    int an_bad = 0;
    task automatic digits(output logic [7:0] g [4]);
        repeat (4 * 125 + 4) begin
            @(negedge clk);
            case (an)
                4'b0111: g[0] = {dpo, cg, cf, ce, cd, cc, cb, ca};
                4'b1011: g[1] = {dpo, cg, cf, ce, cd, cc, cb, ca};
                4'b1101: g[2] = {dpo, cg, cf, ce, cd, cc, cb, ca};
                4'b1110: g[3] = {dpo, cg, cf, ce, cd, cc, cb, ca};
                default: an_bad++;
            endcase
        end
    endtask

    function automatic int value_of(input logic [7:0] g [4], output logic [3:0] dps);
        int v = 0;
        for (int k = 0; k < 4; k++) begin
            int n = -1;
            for (int h = 0; h < 16; h++) if (g[k][6:0] === HEX[h]) n = h;
            if (n < 0) return -1;
            v = (v << 4) | n;
            dps[3 - k] = !g[k][7];
        end
        return v;
    endfunction

    initial begin
        logic [7:0] g [4];
        logic [3:0] dps;
        int v0, v1;

        repeat (40) @(negedge clk);
        check($sformatf("S2 LEDs show SW (%h)", led), led === sw);
        // S1 align to the start of a count step, then read
        wait (dut.r_step == 26'd100);
        digits(g);
        v0 = value_of(g, dps);
        check($sformatf("S1 display reads {count, SW} with count 0 (%h)", v0), v0 == 32'h005C && dps === 4'b0000);

        // S3
        repeat (3 * STEP - (4 * 125 + 4)) @(negedge clk);   // same phase, three steps later
        digits(g);
        v1 = value_of(g, dps);
        check($sformatf("S3 count steps once per STEP (%h)", v1), v1 == 32'h035C);
        sw = 8'hE1;
        repeat (4) @(negedge clk);
        check($sformatf("S2 LEDs follow SW (%h)", led), led === 8'hE1);

        // S4 decimal points
        for (int k = 0; k < 3; k++) begin
            btn = 4'(1 << k);
            repeat (4) @(negedge clk);
            digits(g);
            void'(value_of(g, dps));
            check($sformatf("S4 BTN%0d lights decimal point %0d (%b)", k, k, dps), dps === 4'(1 << k));
        end
        btn = 4'b1000;
        repeat (3 * STEP) @(negedge clk);
        digits(g);
        v1 = value_of(g, dps);
        check($sformatf("S4 BTN3: dp 3 lit, count cleared and held (%h, %b)", v1, dps), v1 == 32'h00E1 && dps === 4'b1000);
        btn = 4'b0000;
        check($sformatf("S1 anodes always one-hot (%0d bad samples)", an_bad), an_bad == 0);

        if (errors == 0) $display("[seg7_top_tb] SIMULATION PASS");
        else begin
            $display("[seg7_top_tb] SIMULATION FAIL");
            $fatal(1, "seg7_top_tb: %0d checks failed", errors);
        end
        $finish;
    end
endmodule : seg7_top_tb

`default_nettype wire
