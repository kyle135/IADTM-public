//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        dtx2_demo_tb.sv
// Module:      dtx2_demo_tb
// Description: Self-checking bench for dtx2_demo (Basys 2 + Sipeed PMOD_DTX2 two-digit
//              display) and for dtx2_mux (the multiplexer the ZedBoard designs share).
//              STEP_CLKS = 1,000,000 so the counter holds still for a whole display read.
//               T1 the module digits alternate every 100,000 clocks, blanked for the first
//                  500 after each switch; SEL is high for the left digit (SEL_LEFT = 1) and
//                  low for it in a second instance built with SEL_LEFT = 0;
//               T2 mode HE: the digits show SW as two hex digits; LEDs show SW;
//               T3 BTN0 -> dC: a decimal counter that steps once per STEP_CLKS and wraps 99 -> 00;
//               T4 SG: one segment lit, the same on both digits, walking A..G;
//               T5 AL: every segment lit; a further press wraps back to HE;
//               T6 BTN1 holds the left digit, BTN2 the right, unblanked;
//               T7 the board's 7-segment shows the mode tag then the two module digits;
//               T8 dtx2_mux (MUX_TICKS 1,000, BLANK_TICKS 20): same alternation, blanking
//                  and holds, and reset blanks it.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module dtx2_demo_tb;

    localparam int STEP = 1_000_000;
    localparam int DTICK = 500_000;

    logic       clk = 0;
    logic       btn0 = 0, btn1 = 0, btn2 = 0;
    logic [7:0] sw = 8'hA5;
    wire  [6:0] dt_seg, seg, dt_seg0, seg0;
    wire        dt_sel, dp, dt_sel0, dp0;
    wire  [7:0] led, led0;
    wire  [3:0] an, an0;

    always #10 clk = ~clk;

    dtx2_demo #(.STEP_CLKS(STEP)) dut (
        .mclk(clk), .btn0(btn0), .btn1(btn1), .btn2(btn2), .sw(sw), .dt_seg(dt_seg), .dt_sel(dt_sel),
        .led(led), .seg(seg), .dp(dp), .an(an));
    dtx2_demo #(.SEL_LEFT(1'b0), .STEP_CLKS(STEP)) dut0 (
        .mclk(clk), .btn0(btn0), .btn1(btn1), .btn2(btn2), .sw(sw), .dt_seg(dt_seg0), .dt_sel(dt_sel0),
        .led(led0), .seg(seg0), .dp(dp0), .an(an0));

    int errors = 0;
    int checks = 0;
    task automatic check(input string name, input bit cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    localparam logic [6:0] HEX [16] = '{7'h40, 7'h79, 7'h24, 7'h30, 7'h19, 7'h12, 7'h02, 7'h78,
                                        7'h00, 7'h10, 7'h08, 7'h03, 7'h46, 7'h21, 7'h06, 7'h0E};

    // SEL_LEFT = 0 instance: same segments, SEL inverted, on every clock
    int inv_bad = 0;
    always @(negedge clk) if (dt_seg0 !== dt_seg || dt_sel0 !== ~dt_sel) inv_bad++;

    // Module digits over one full multiplex cycle (2 x 100,000 clocks), plus timing
    int sel_run_bad = 0, blank_bad = 0;
    task automatic module_digits(output logic [6:0] l, output logic [6:0] r);
        int run = 0, blank = 0;
        bit started = 0, lead = 1;
        logic ps = dt_sel;
        l = 7'h7F; r = 7'h7F;
        repeat (420_000) begin
            @(negedge clk);
            if (dt_sel !== ps) begin
                if (started && run != 100_000) sel_run_bad++;
                if (started && blank != 500) blank_bad++;
                started = 1; run = 0; blank = 0; lead = 1; ps = dt_sel;
            end
            run++;
            if (lead && dt_seg === 7'h7F) blank++; else lead = 0;
            if (dt_seg !== 7'h7F) begin if (dt_sel) l = dt_seg; else r = dt_seg; end
        end
    endtask

    // Board 7-segment digits, left to right
    task automatic board_digits(output logic [6:0] g [4]);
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

    task automatic press();
        btn0 = 1; repeat (3 * DTICK) @(negedge clk);
        btn0 = 0; repeat (3 * DTICK) @(negedge clk);
    endtask

    task automatic check_mode(input string name, input logic [6:0] t0, t1, input logic [6:0] el, er);
        logic [6:0] l, r, g [4];
        module_digits(l, r);
        check($sformatf("%s module digits %h %h, expected %h %h", name, l, r, el, er), l === el && r === er);
        board_digits(g);
        check($sformatf("T7 %s board shows %h %h %h %h", name, g[0], g[1], g[2], g[3]),
              g[0] === t0 && g[1] === t1 && g[2] === el && g[3] === er);
    endtask

    // ------------------------------------------------------------------ dtx2_mux
    logic       m_rst = 1, m_hl = 0, m_hr = 0;
    logic [6:0] m_l = 7'h12, m_r = 7'h24;
    wire  [6:0] m_seg;
    wire        m_sel;
    dtx2_mux #(.MUX_TICKS(1000), .BLANK_TICKS(20)) mux (
        .i_clk(clk), .i_rst(m_rst), .i_glyph_l(m_l), .i_glyph_r(m_r), .i_hold_left(m_hl),
        .i_hold_right(m_hr), .o_seg(m_seg), .o_sel(m_sel));

    task automatic check_mux();
        int runs [$], blanks [$], run = 0, blank = 0, wrong = 0;
        logic ps;
        repeat (3) @(negedge clk);
        check("T8 dtx2_mux reset: blank, right digit selected", m_seg === 7'h7F && m_sel === 1'b0);
        m_rst = 0;
        @(negedge clk); ps = m_sel;
        repeat (6000) begin
            @(negedge clk);
            if (m_sel !== ps) begin runs.push_back(run); blanks.push_back(blank); run = 0; blank = 0; ps = m_sel; end
            run++;
            if (m_seg === 7'h7F) blank++;
            else if (m_seg !== (m_sel ? m_l : m_r)) wrong++;
        end
        begin
            int bad = 0;
            for (int i = 1; i < runs.size(); i++) if (runs[i] != 1000 || blanks[i] != 20) bad++;
            check($sformatf("T8 dtx2_mux 1000-clock digits, 20 blank each, right glyph (%0d bad runs of %0d, %0d wrong)",
                            bad, runs.size() - 1, wrong), bad == 0 && runs.size() >= 5 && wrong == 0);
        end
        m_hl = 1; repeat (3000) @(negedge clk);
        check("T8 dtx2_mux hold left", m_sel === 1'b1 && m_seg === m_l);
        begin int bad = 0; repeat (2000) begin @(negedge clk); if (m_sel !== 1'b1 || m_seg !== m_l) bad++; end
              check($sformatf("T8 dtx2_mux hold left stays unblanked (%0d)", bad), bad == 0); end
        m_hl = 0; m_hr = 1;
        begin int bad = 0; @(negedge clk); repeat (2000) begin @(negedge clk); if (m_sel !== 1'b0 || m_seg !== m_r) bad++; end
              check($sformatf("T8 dtx2_mux hold right (%0d)", bad), bad == 0); end
        m_hr = 0;
    endtask

    // ------------------------------------------------------------------ stimulus
    localparam logic [6:0] L_H = 7'h09, L_E = 7'h06, L_d = 7'h21, L_C = 7'h46,
                           L_S = 7'h12, L_G = 7'h42, L_A = 7'h08, L_L = 7'h47;

    initial begin
        logic [6:0] l, r;
        check_mux();

        // T1/T2
        repeat (10) @(negedge clk);
        check_mode("T2 HE", L_H, L_E, HEX[4'hA], HEX[5]);
        check($sformatf("T2 LEDs show SW (%h)", led), led === sw);
        sw = 8'h3C; repeat (4) @(negedge clk);
        check_mode("T2 HE after a switch change", L_H, L_E, HEX[3], HEX[4'hC]);

        // T3 counter
        press();
        begin
            int v0, v1;
            module_digits(l, r);
            v0 = -1; v1 = -1;
            for (int t = 0; t < 10; t++) for (int o = 0; o < 10; o++) if (l === HEX[t] && r === HEX[o]) v0 = 10 * t + o;
            repeat (STEP) @(negedge clk);
            module_digits(l, r);
            for (int t = 0; t < 10; t++) for (int o = 0; o < 10; o++) if (l === HEX[t] && r === HEX[o]) v1 = 10 * t + o;
            check($sformatf("T3 dC decimal counter steps once per STEP (%0d -> %0d)", v0, v1),
                  v0 >= 0 && v1 >= 0 && (v1 == v0 + 1 || v1 == v0 + 2 || (v0 >= 98 && v1 <= 1)));
            // force the wrap: set the counter to 99 and let it step
            dut.tens = 4'd9; dut.ones = 4'd9; dut0.tens = 4'd9; dut0.ones = 4'd9;
            dut.stick = 24'd0; dut0.stick = 24'd0;
            repeat (STEP + 10) @(negedge clk);
            module_digits(l, r);
            check($sformatf("T3 dC wraps 99 -> 00 (%h %h)", l, r), l === HEX[0] && r === HEX[0]);
            board_digits_tag: begin
                logic [6:0] g [4];
                board_digits(g);
                check("T7 dC tag", g[0] === L_d && g[1] === L_C);
            end
        end

        // T4 walking segment
        press();
        begin
            int seen [7] = '{0, 0, 0, 0, 0, 0, 0};
            int bad = 0;
            for (int k = 0; k < 8; k++) begin
                automatic logic [2:0] w = dut.walk;
                dut.stick = 24'd0; dut0.stick = 24'd0;     // hold this segment for the read
                module_digits(l, r);
                if (l !== ~(7'd1 << w) || r !== l) bad++;
                else seen[w]++;
                wait (dut.walk != w);
                repeat (4) @(negedge clk);
            end
            check($sformatf("T4 SG one segment lit on both digits (%0d bad)", bad), bad == 0);
            check($sformatf("T4 SG walks through all seven segments (%p)", seen), seen[0] > 0 && seen[1] > 0 && seen[2] > 0 && seen[3] > 0 && seen[4] > 0 && seen[5] > 0 && seen[6] > 0);
            begin
                logic [6:0] g [4];
                board_digits(g);
                check("T7 SG tag", g[0] === L_S && g[1] === L_G);
            end
        end

        // T5 all segments, then wrap
        press();
        check_mode("T5 AL", L_A, L_L, 7'h00, 7'h00);

        // T6 holds (in AL both glyphs are equal, so go back to HE with distinct digits)
        press();
        check_mode("T5 a fourth press wraps back to HE", L_H, L_E, HEX[3], HEX[4'hC]);
        btn1 = 1; repeat (4) @(negedge clk);
        begin int bad = 0; repeat (250_000) begin @(negedge clk); if (dt_sel !== 1'b1 || dt_seg !== HEX[3]) bad++; end
              check($sformatf("T6 BTN1 holds the left digit, unblanked (%0d)", bad), bad == 0); end
        btn1 = 0; btn2 = 1; repeat (4) @(negedge clk);
        begin int bad = 0; repeat (250_000) begin @(negedge clk); if (dt_sel !== 1'b0 || dt_seg !== HEX[4'hC]) bad++; end
              check($sformatf("T6 BTN2 holds the right digit, unblanked (%0d)", bad), bad == 0); end
        btn2 = 0; repeat (4) @(negedge clk);

        // T1 timing over all the reads above, and the SEL_LEFT = 0 build
        check($sformatf("T1 digits alternate every 100,000 clocks (%0d bad)", sel_run_bad), sel_run_bad == 0);
        check($sformatf("T1 500 blank clocks after each switch (%0d bad)", blank_bad), blank_bad == 0);
        check($sformatf("T1 SEL_LEFT = 0 build: same segments, SEL inverted (%0d clocks)", inv_bad), inv_bad == 0);

        $display("dtx2_demo_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[dtx2_demo_tb] SIMULATION PASS");
        else begin
            $display("[dtx2_demo_tb] SIMULATION FAIL");
            $fatal(1, "dtx2_demo_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : dtx2_demo_tb

`default_nettype wire
