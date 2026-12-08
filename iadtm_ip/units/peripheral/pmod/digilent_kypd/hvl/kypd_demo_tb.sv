//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        kypd_demo_tb.sv
// Module:      kypd_demo_tb
// Description: Self-checking bench for kypd_demo (VER-042) with COL_CLKS = 4. A PmodKYPD
//              model drives each row low while its column is pulled low (the scanner's
//              column register, as Verilator does not resolve the Z of the undriven
//              columns) and one of that row's keys is held; rows are pulled up otherwise. Checks:
//                T1 each of the 16 keys, pressed and released on its own, is typed with
//                   its printed label (1 2 3 A / 4 5 6 B / 7 8 9 C / 0 F E D): LED[3:0]
//                   shows it, LED[7] (any key) is high only while it is held, and the
//                   entry register shifts it in;
//                T2 the 7-segment shows the last four keys, rightmost newest, with the
//                   decimal point lit only while a key is held;
//                T3 two keys held at once light LED[6] (multi) and type nothing;
//                T4 a press shorter than the debounce (five equal scans) types nothing;
//                T5 BTN0 clears the entry (the display shows dashes);
//                T6 holding a key types it once, not repeatedly.
//              The kypd_zedboard wrapper is elaborated too (COL_CLKS 50,000).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module kypd_demo_tb;

    localparam int COL_CLKS = 4;
    localparam int SCAN = 4 * COL_CLKS;          // clocks per full scan

    logic       clk = 1'b0;
    logic       btn0 = 1'b0;
    wire  [3:0] kp_col;
    wire  [3:0] kp_row;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire        dp;
    wire  [3:0] an;
    logic [15:0] held = '0;                      // held[4*row + col]

    int errors = 0;
    int checks = 0;

    always #10 clk = ~clk;                       // 50 MHz

    kypd_demo #(.COL_CLKS(COL_CLKS)) dut (
        .mclk(clk), .btn0(btn0), .kp_col(kp_col), .kp_row(kp_row),
        .led(led), .seg(seg), .dp(dp), .an(an));

    // ZedBoard wrapper: elaborated, inputs idle.
    wire [7:0] z_led; wire [3:0] z_col;
    kypd_zedboard u_zed (.i_clk_100(clk), .i_btn_c(1'b0), .o_led(z_led), .o_kp_col(z_col), .i_kp_row(4'hF));

    // Keypad model.
    for (genvar r = 0; r < 4; r++) begin : g_row
        logic low;
        always_comb begin
            low = 1'b0;
            for (int c = 0; c < 4; c++) if (held[4*r + c] && dut.col == 2'(c)) low = 1'b1;  // column c driven low
        end
        assign kp_row[r] = low ? 1'b0 : 1'b1;   // pulled up
    end

    localparam logic [3:0] LABEL [16] = '{4'h1, 4'h2, 4'h3, 4'hA, 4'h4, 4'h5, 4'h6, 4'hB,
                                          4'h7, 4'h8, 4'h9, 4'hC, 4'h0, 4'hF, 4'hE, 4'hD};

    // Active-low {g,f,e,d,c,b,a} for 0..F, and the dash.
    function automatic logic [6:0] seg_of(input logic [3:0] n);
        logic [6:0] on;
        case (n)
            4'h0: on = 7'h3F; 4'h1: on = 7'h06; 4'h2: on = 7'h5B; 4'h3: on = 7'h4F;
            4'h4: on = 7'h66; 4'h5: on = 7'h6D; 4'h6: on = 7'h7D; 4'h7: on = 7'h07;
            4'h8: on = 7'h7F; 4'h9: on = 7'h6F; 4'hA: on = 7'h77; 4'hB: on = 7'h7C;
            4'hC: on = 7'h39; 4'hD: on = 7'h5E; 4'hE: on = 7'h79; default: on = 7'h71;
        endcase
        return ~on;
    endfunction
    localparam logic [6:0] DASH = 7'h3F;         // only g lit

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s (led=%b)", name, led); end
    endtask

    task automatic press(input int k, input int scans);
        held[k] = 1'b1;
        repeat (scans * SCAN) @(negedge clk);
    endtask
    task automatic release_all(input int scans);
        held = '0;
        repeat (scans * SCAN) @(negedge clk);
    endtask

    // Wait for digit d (0 = rightmost) to be selected, then return its segments and DP.
    task automatic digit_seg(input int d, output logic [6:0] s, output logic p);
        @(negedge clk);
        while (an !== ~(4'b0001 << d)) @(negedge clk);
        repeat (2) @(negedge clk);
        s = seg; p = dp;
    endtask

    logic [15:0] typed;
    logic [6:0]  s;
    logic        p;
    initial begin
        repeat (4 * SCAN) @(negedge clk);

        // T1 every key on its own
        typed = '0;
        for (int k = 0; k < 16; k++) begin
            press(k, 8);
            check($sformatf("T1 key %0d: LED[7] while held", k), led[7] === 1'b1 && led[6] === 1'b0);
            release_all(8);
            typed = {typed[11:0], LABEL[k]};
            check($sformatf("T1 key %0d typed as %h (LED %h)", k, LABEL[k], led[3:0]), led[3:0] === LABEL[k]);
            check($sformatf("T1 key %0d: LED[7] low after release", k), led[7] === 1'b0);
            check($sformatf("T1 key %0d: entry %h", k, dut.entry), dut.entry === typed);
        end

        // T2 display shows the last four typed keys (1 F E D -> 0 F E D last four: C?).
        for (int d = 0; d < 4; d++) begin
            digit_seg(d, s, p);
            check($sformatf("T2 digit %0d shows %h", d, typed[4*d +: 4]), s === seg_of(typed[4*d +: 4]));
            check($sformatf("T2 digit %0d DP off with no key", d), p === 1'b1);
        end
        held[5] = 1'b1; repeat (8 * SCAN) @(negedge clk);
        digit_seg(0, s, p);
        check("T2 DP lit on digit 0 while a key is held", p === 1'b0);
        release_all(8);
        typed = {typed[11:0], LABEL[5]};

        // T3 two keys at once
        held[0] = 1'b1; held[10] = 1'b1;
        repeat (8 * SCAN) @(negedge clk);
        check("T3 two keys: LED[6] multi", led[6] === 1'b1 && led[7] === 1'b1);
        release_all(8);
        check("T3 two keys type nothing", dut.entry === typed);

        // T4 a press shorter than the debounce
        press(3, 2);
        release_all(8);
        check("T4 short press types nothing", dut.entry === typed);

        // T6 holding a key types it once
        press(9, 40);
        release_all(8);
        typed = {typed[11:0], LABEL[9]};
        check("T6 a held key types once", dut.entry === typed);

        // T5 clear
        btn0 = 1'b1; repeat (4) @(negedge clk); btn0 = 1'b0;
        repeat (4) @(negedge clk);
        check("T5 BTN0 clears the entry", dut.entry === 16'h0 && dut.nd === 3'd0);
        for (int d = 0; d < 4; d++) begin
            digit_seg(d, s, p);
            check($sformatf("T5 digit %0d shows a dash", d), s === DASH);
        end
        press(12, 8); release_all(8);
        digit_seg(0, s, p);
        check("T5 typing after a clear shows the key on the right", s === seg_of(4'h0));
        digit_seg(1, s, p);
        check("T5 the other digits stay dashes", s === DASH);

        $display("kypd_demo_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[kypd_demo_tb] SIMULATION PASS");
        else begin
            $display("[kypd_demo_tb] SIMULATION FAIL");
            $fatal(1, "kypd_demo_tb: %0d checks failed", errors);
        end
        $finish;
    end

    initial begin #200ms; $fatal(1, "kypd_demo_tb: timeout"); end

endmodule : kypd_demo_tb
`default_nettype wire
