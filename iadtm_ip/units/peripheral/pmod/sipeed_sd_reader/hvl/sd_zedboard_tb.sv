//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sd_zedboard_tb.sv
// Module:      sd_zedboard_tb (with sd_zedboard_cfg_tb)
// Description: Self-checking bench for sd_zedboard (ZedBoard JC + an SD card Pmod; also built
//              by digilent_sd). JC lines are pulled up. HALF_TICKS = 4 and SETTLE_TICKS =
//              1,000 shorten the pin search; sd_reader inside keeps its own 250 kHz SPI.
//               Z1 card on CS = JC8, SCLK = JC3, MOSI = JC9, MISO = JC2 and JC10 held low:
//                  during the search LD7..LD0 show the excluded line ($80) and the display
//                  "--"; the search finds the card; BTNR shows "83" (CS, SCLK pins) and BTNL
//                  "92" (MOSI, MISO); BTNU reads block 0 through the found pins (LEDs $9E,
//                  commands 0 8 55 41 x3 58 17, no protocol errors); the display then shows
//                  the odd byte of the word SW picks, and BTND the even byte.
//               Z2 nothing connected: the search tries every mapping and shows "no"; BTNU
//                  starts a new search ("--").
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sd_zedboard_cfg_tb #(parameter string NAME = "Z", parameter bit CARD = 1)
                          (output logic done, output int fails);

    // Card wiring (JC line index 0..7 = JC1,2,3,4,7,8,9,10)
    localparam int L_CS = 5, L_SCLK = 2, L_MOSI = 6, L_MISO = 1, L_LOW = 7;

    logic       clk = 0;
    logic       btn_c = 0;
    logic [3:0] btn = 4'b0000;           // {U, D, L, R}
    logic [7:0] sw = 8'hFF;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire        sel;
    wire  [7:0] jc;

    always #5 clk = ~clk;                // 100 MHz

    sd_zedboard #(.HALF_TICKS(4), .SETTLE_TICKS(1000)) dut (
        .i_clk_100(clk), .i_btn_c(btn_c), .i_btn(btn), .i_sw(sw), .o_led(led),
        .o_dt_seg(seg), .o_dt_sel(sel), .io_jc(jc));

    // Line resolution done here rather than with pull-ups (Verilator does not resolve tri1
    // nets reliably): a line the DUT drives carries the DUT's value; otherwise the card's
    // MISO while its CS is low, 0 on the line held low, and 1 (the pull-up) elsewhere.
    // The model is always there for the hierarchy; with CARD = 0 nothing reaches the lines.
    wire card_miso;
    sd_card_model card (.cs(jc[L_CS]), .sclk(jc[L_SCLK]), .mosi(jc[L_MOSI]), .miso(card_miso));
    for (genvar k = 0; k < 8; k++) begin : g_line
        wire dut_drives = dut.r_drive && (dut.r_cs == 3'(k) || dut.r_sclk == 3'(k) || dut.r_mosi == 3'(k));
        wire rest = (CARD && k == L_MISO && !jc[L_CS]) ? card_miso : !(CARD && k == L_LOW);
        assign jc[k] = dut_drives ? 1'bz : rest;
    end

    task automatic check(input string what, input bit cond);
        if (!cond) begin fails++; $display("[FAIL] %s: %s", NAME, what); end
    endtask

    // The two digits, left then right (left lit when SEL is high)
    task automatic digits(output logic [6:0] l, output logic [6:0] r);
        l = 7'h7F; r = 7'h7F;
        repeat (500_000) begin
            @(negedge clk);
            if (seg !== 7'h7F) begin if (sel) l = seg; else r = seg; end
        end
    endtask

    localparam logic [6:0] HEX [16] = '{7'h40, 7'h79, 7'h24, 7'h30, 7'h19, 7'h12, 7'h02, 7'h78,
                                        7'h00, 7'h10, 7'h08, 7'h03, 7'h46, 7'h21, 7'h06, 7'h0E};
    localparam logic [6:0] DASH = 7'h3F;

    task automatic hold(input int b, input int clocks);
        btn[b] = 1'b1; repeat (clocks) @(negedge clk); btn[b] = 1'b0; repeat (1000) @(negedge clk);
    endtask

    initial begin
        logic [6:0] l, r;
        done = 0; fails = 0;
        card.quiet = 1;
        btn_c = 1; repeat (20) @(negedge clk); btn_c = 0;
        repeat (4000) @(negedge clk);
        check($sformatf("LEDs show the lines held low at rest (%h)", led), led === (CARD ? 8'h80 : 8'h00));
        digits(l, r);
        check($sformatf("display \"--\" while searching (%h %h)", l, r), l === DASH && r === DASH);

        if (CARD) begin
            fork
                wait (dut.r_use_reader === 1'b1);
                repeat (20_000_000) @(negedge clk);
            join_any
            disable fork;
            check("search finds the card", dut.r_use_reader === 1'b1);
            check($sformatf("found mapping CS/SCLK/MOSI/MISO = %0d/%0d/%0d/%0d", dut.r_cs, dut.r_sclk, dut.r_mosi, dut.r_miso),
                  dut.r_cs == 3'(L_CS) && dut.r_sclk == 3'(L_SCLK) && dut.r_mosi == 3'(L_MOSI) && dut.r_miso == 3'(L_MISO));
            // The search's CMD0s on wrong mappings feed the card junk; start its checks afresh.
            card.errors = 0;
            card.log_cmd.delete();
            card.acmd_seen = 0;
            card.app = 0;
            card.quiet = 0;
            repeat (10) @(negedge clk);
            check($sformatf("LEDs hand over to sd_reader (%h)", led), led === 8'h00);

            btn[0] = 1; digits(l, r); btn[0] = 0;
            check($sformatf("BTNR shows the CS and SCLK pins \"83\" (%h %h)", l, r), l === 7'h00 && r === 7'h30);
            btn[1] = 1; digits(l, r); btn[1] = 0;
            check($sformatf("BTNL shows the MOSI and MISO pins \"92\" (%h %h)", l, r), l === 7'h10 && r === 7'h24);

            hold(3, 2_300_000);              // BTNU: past sd_reader's 2^20-clock debounce at 50 MHz
            fork
                wait (led[7] || led[6]);
                repeat (10_000_000) @(negedge clk);
            join_any
            disable fork;
            repeat (10) @(negedge clk);
            check($sformatf("block 0 read through the found pins (LEDs %h)", led), led === 8'h9E);
            begin
                string s = "";
                foreach (card.log_cmd[i]) s = {s, (i == 0) ? "" : " ", $sformatf("%0d", card.log_cmd[i])};
                check($sformatf("command order \"%s\"", s), s == "0 8 55 41 55 41 55 41 58 17");
            end
            check($sformatf("card model saw %0d protocol errors", card.errors), card.errors == 0);

            sw = 8'hFF; repeat (600_000) @(negedge clk); digits(l, r);
            check($sformatf("SW=$FF shows byte 511 \"AA\" (%h %h)", l, r), l === HEX[4'hA] && r === HEX[4'hA]);
            btn[2] = 1; digits(l, r); btn[2] = 0;
            check($sformatf("BTND shows byte 510 \"55\" (%h %h)", l, r), l === HEX[5] && r === HEX[5]);
            sw = 8'h00; repeat (600_000) @(negedge clk); digits(l, r);
            check($sformatf("SW=0 shows byte 1 \"30\" (%h %h)", l, r), l === HEX[3] && r === HEX[0]);
            btn[2] = 1; digits(l, r); btn[2] = 0;
            check($sformatf("BTND shows byte 0 \"0b\" (%h %h)", l, r), l === HEX[0] && r === HEX[4'hB]);
        end else begin
            fork
                wait (dut.r_ps == 4'd7);
                repeat (40_000_000) @(negedge clk);
            join_any
            disable fork;
            check("search gives up after every mapping", dut.r_ps == 4'd7);
            digits(l, r);
            check($sformatf("display \"no\" (%h %h)", l, r), l === 7'h2B && r === 7'h23);
            hold(3, 100);
            repeat (100) @(negedge clk);
            digits(l, r);
            check($sformatf("BTNU starts a new search: \"--\" (%h %h)", l, r), l === DASH && r === DASH);
        end

        if (fails == 0) $display("[PASS] %s", NAME);
        done = 1;
    end
endmodule

module sd_zedboard_tb;
    logic [1:0] d;
    int f [2];
    sd_zedboard_cfg_tb #(.NAME("Z1 card found and read"), .CARD(1)) z1 (.done(d[0]), .fails(f[0]));
    sd_zedboard_cfg_tb #(.NAME("Z2 nothing connected"),   .CARD(0)) z2 (.done(d[1]), .fails(f[1]));
    initial begin
        wait (&d);
        if (f[0] + f[1] == 0) $display("[sd_zedboard_tb] SIMULATION PASS");
        else begin
            $display("[sd_zedboard_tb] SIMULATION FAIL");
            $fatal(1, "sd_zedboard_tb: %0d checks failed", f[0] + f[1]);
        end
        $finish;
    end
endmodule

`default_nettype wire
