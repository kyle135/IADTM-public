//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        da4_wavegen_tb.sv
// Module:      da4_wavegen_tb
// Description: Self-checking bench for da4_wavegen (VER-042). A PmodDA4 (AD5628) model
//              takes DIN on each SCLK fall while SYNC# is low and decodes each 32-bit word
//              when SYNC# rises: command [27:24], address [23:20], data [19:8]. Checks:
//                T1 nothing is sent for the first 10 ms (500,000 clocks), then the init
//                   words in order: reset ($07000000), internal reference on
//                   ($08000001), clear code 0 ($05000000);
//                T2 every frame has 32 SCLK falls and SCLK idles low;
//                T3 after init, write-and-update words (command 3) to channels A..H in
//                   turn, one every 160 clocks;
//                T4 staircase (SW[7:6] = 10): channel k holds (k + 1) x 0.25 V, codes
//                   410, 819, 1229, 1638, 2048, 2458, 2867, 3277;
//                T5 DC (11): every channel is SW[5:0] x 64;
//                T6 BTN2 sends $FFF and BTN1 $800 on every channel;
//                T7 shapes (01): channel A sine-like, B triangle, C sawtooth, D square, and
//                   E..H the same shapes inverted (E = $FFF - A at the same phase);
//                T8 BTN0 re-runs the three init words, then channel writes resume.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module da4_wavegen_tb;

    logic       clk = 1'b0;
    logic [7:0] sw = 8'b10_000000;
    logic       btn0 = 0, btn1 = 0, btn2 = 0;
    wire        sync_n, din, sclk, dp;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire  [3:0] an;

    int errors = 0;
    int checks = 0;

    always #10 clk = ~clk;

    da4_wavegen dut (.mclk(clk), .sw(sw), .btn0(btn0), .btn1(btn1), .btn2(btn2),
                     .da_sync_n(sync_n), .da_din(din), .da_sclk(sclk),
                     .led(led), .seg(seg), .dp(dp), .an(an));

    // AD5628 model
    logic [31:0] shreg;
    int          nbits, frame_bad = 0;
    logic [31:0] words [$];
    longint      t_word [$];
    // A frame is SYNC# falling to SYNC# rising. in_frame keeps the X-to-1 change of
    // SYNC#'s initial value at time 0, a posedge in Questa, from being taken as a word.
    bit          in_frame = 1'b0;
    always @(negedge sclk) if (!sync_n) begin shreg = {shreg[30:0], din}; nbits++; end
    always @(negedge sync_n) begin nbits = 0; in_frame = 1'b1; end
    always @(posedge sync_n) if (in_frame) begin
        in_frame = 1'b0;
        if (nbits != 32) frame_bad++;
        words.push_back(shreg); t_word.push_back($time);
    end
    always @(posedge clk) if (sync_n && sclk) frame_bad++;

    task automatic check(input string name, input logic cond);
        checks++;
        if (!cond) begin errors++; $display("[FAIL] %s", name); end
    endtask

    function automatic logic [3:0]  cmd_of (input logic [31:0] w); return w[27:24]; endfunction
    function automatic logic [3:0]  addr_of(input logic [31:0] w); return w[23:20]; endfunction
    function automatic logic [11:0] data_of(input logic [31:0] w); return w[19:8];  endfunction

    // Wait for the next full A..H round after a change, return the 8 channel codes.
    task automatic round(output logic [11:0] code [8]);
        int got;
        repeat (16) @(posedge sync_n);          // flush (two rounds)
        #1;
        while (!(cmd_of(words[$]) == 4'h3 && addr_of(words[$]) == 4'h7)) begin @(posedge sync_n); #1; end
        got = 0;
        while (got < 8) begin
            @(posedge sync_n); #1;
            if (cmd_of(words[$]) == 4'h3) begin code[3'(addr_of(words[$]))] = data_of(words[$]); got++; end
        end
    endtask

    logic [11:0] code [8];
    initial begin
        // T1 startup silence and init words
        repeat (499_000) @(negedge clk);
        check("T1 nothing sent in the first 10 ms", words.size() == 0);
        wait (words.size() >= 4);
        check($sformatf("T1 reset word ($%h)", words[0]),     words[0] === 32'h0700_0000);
        check($sformatf("T1 reference word ($%h)", words[1]), words[1] === 32'h0800_0001);
        check($sformatf("T1 clear-code word ($%h)", words[2]), words[2] === 32'h0500_0000);
        check($sformatf("T3 first channel word: command 3 channel A ($%h)", words[3]),
              cmd_of(words[3]) == 4'h3 && addr_of(words[3]) == 4'h0);

        // T3 channel order and spacing
        wait (words.size() >= 3 + 24);
        begin
            int bad = 0;
            for (int i = 3; i < 3 + 24; i++) begin
                if (cmd_of(words[i]) != 4'h3 || addr_of(words[i]) != 4'((i - 3) % 8)) bad++;
                if (t_word[i] - t_word[i-1] != 160 * 20) bad++;
                if (words[i][31:28] != 4'h0 || words[i][7:0] != 8'h00) bad++;
            end
            check($sformatf("T3 channels A..H in turn, 160 clocks apart (%0d bad)", bad), bad == 0);
        end

        // T4 staircase
        round(code);
        begin
            logic [11:0] stair [8] = '{12'd410, 12'd819, 12'd1229, 12'd1638, 12'd2048, 12'd2458, 12'd2867, 12'd3277};
            int bad = 0;
            for (int k = 0; k < 8; k++) if (code[k] !== stair[k]) begin bad++; $display("  ch %0d %0d exp %0d", k, code[k], stair[k]); end
            check($sformatf("T4 staircase codes (%0d wrong)", bad), bad == 0);
        end
        check("LEDs show the switches", led === sw);

        // T5 DC
        sw = 8'b11_101101; round(code);
        begin int bad = 0; for (int k = 0; k < 8; k++) if (code[k] !== 12'(6'b101101 * 64)) bad++;
              check($sformatf("T5 DC level SW[5:0] x 64 on all channels (%0d wrong)", bad), bad == 0); end

        // T6 buttons
        btn2 = 1; round(code);
        begin int bad = 0; for (int k = 0; k < 8; k++) if (code[k] !== 12'hFFF) bad++;
              check("T6 BTN2 full scale on all channels", bad == 0); end
        btn2 = 0; btn1 = 1; round(code);
        begin int bad = 0; for (int k = 0; k < 8; k++) if (code[k] !== 12'h800) bad++;
              check("T6 BTN1 mid scale on all channels", bad == 0); end
        btn1 = 0;

        // T7 shapes, fast: SW[5:0] = 63
        sw = 8'b01_111111;
        begin
            int bad_inv = 0, bad_sq = 0, rounds = 0;
            logic [11:0] last_c; int saw_up = 0, saw_steps = 0;
            for (int r = 0; r < 200; r++) begin
                round(code);
                rounds++;
                // E..H are A..D inverted at the same phase
                for (int k = 0; k < 4; k++) if (code[k+4] !== ~code[k]) bad_inv++;
                if (code[3] !== 12'h000 && code[3] !== 12'hFFF) bad_sq++;
                if (r > 0) begin saw_steps++; if (code[2] > last_c || last_c - code[2] > 12'd3000) saw_up++; end
                last_c = code[2];
            end
            check($sformatf("T7 channels E..H are A..D inverted (%0d bad)", bad_inv), bad_inv == 0);
            check($sformatf("T7 channel D is a square ($000/$FFF, %0d bad)", bad_sq), bad_sq == 0);
            check($sformatf("T7 channel C is a rising sawtooth (%0d of %0d steps up)", saw_up, saw_steps), saw_up == saw_steps);
        end

        // T8 re-init
        sw = 8'b10_000000;
        begin
            int n0;
            @(negedge clk); btn0 = 1; repeat (4) @(negedge clk); btn0 = 0;
            n0 = words.size();
            wait (words.size() >= n0 + 8);
            begin
                int k = n0;
                while (k < words.size() && words[k] !== 32'h0700_0000) k++;
                check("T8 BTN0: reset word sent again", k < words.size());
                check("T8 BTN0: reference word follows", k + 1 < words.size() && words[k+1] === 32'h0800_0001);
                check("T8 BTN0: clear-code word follows", k + 2 < words.size() && words[k+2] === 32'h0500_0000);
                check("T8 BTN0: channel writes resume", k + 3 < words.size() && cmd_of(words[k+3]) == 4'h3);
            end
        end

        check($sformatf("T2 32 SCLK falls per frame, SCLK idle low (%0d bad)", frame_bad), frame_bad == 0);

        $display("da4_wavegen_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("[da4_wavegen_tb] SIMULATION PASS");
        else begin
            $display("[da4_wavegen_tb] SIMULATION FAIL");
            $fatal(1, "da4_wavegen_tb: %0d checks failed", errors);
        end
        $finish;
    end

endmodule : da4_wavegen_tb
`default_nettype wire
