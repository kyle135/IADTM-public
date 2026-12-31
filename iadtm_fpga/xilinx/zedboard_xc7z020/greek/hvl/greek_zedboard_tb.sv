//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_zedboard_tb.sv
//  Module:      greek_zedboard_tb
//  Description:
//      The board's top for two pictures: the VGA pins against the console's own output (greek_tb
//      checks that), a line's length at the pins, colour on them, and the LEDs. Then SW5: every second
//      line at 120/256; SW6: a press of BTND makes it 3 dB less loud; and what the buttons are on the pad.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module greek_zedboard_tb;
    logic       clk = 1'b0, btn = 1'b0;
    wire  [7:0] led;
    wire  [3:0] r, g, b;
    wire        hs, vs;
    int         checks, failed, clocks, lit, falls, lines;
    logic       hs_q = 1'b1, vs_q = 1'b1;
    logic [13:0] want, want_q;
    bit          dark, odd, de_q, vs_w = 1'b1;                  // As zedboard_scanlines should be: its own copy
    int          darkened;
    function automatic logic [3:0] dim(input logic [7:0] c); int v; v = int'(c) * 120 / 256; return 4'(v >> 4); endfunction
    always #5 clk = !clk;
    greek_zedboard_top u_dut ( .i_clk_100 ( clk ), .i_btn_c ( btn ), .i_btn ( push ), .i_sw ( sw ),
                               .io_usb1_dp ( u1p ), .io_usb1_dn ( u1n ), .io_usb2_dp ( u2p ), .io_usb2_dn ( u2n ), .o_led ( led ), .o_vga_r ( r ),
                               .o_vga_g ( g ), .o_vga_b ( b ), .o_vga_hs ( hs ), .o_vga_vs ( vs ),
                               .o_ac_mclk ( mclk ), .o_ac_bclk ( ), .o_ac_lrclk ( lrclk ), .o_ac_sdata ( ), .o_ac_adr0 ( ),
                               .o_ac_adr1 ( ), .io_ac_scl ( scl ), .io_ac_sda ( sda ));
    wire        mclk, lrclk, scl, sda;
    wire        u1p, u1n, u2p, u2n;             // Nothing plugged in
    pulldown (u1p); pulldown (u1n); pulldown (u2p); pulldown (u2n);
    logic [3:0] push = 4'd0;
    logic [7:5] sw = 3'd0;
    pullup (scl);
    pullup (sda);
    int         frames, now, frame_at, mclks, mclk_at;
    logic       lr_q = 1'b0, m_q = 1'b0;
    always @(posedge clk) begin                 // The codec's clocks: a frame is one of Greek's pairs of samples
        now++;
        if (lrclk && !lr_q) begin if (frames > 1) check(now - frame_at == 2048, "clocks of a sound frame"); frame_at = now; frames++; end
        if (mclk && !m_q) begin if (mclks > 1) check(now - mclk_at == 4, "the codec's clock"); mclk_at = now; mclks++; end
        lr_q <= lrclk; m_q <= mclk;
    end
    function automatic void check(input bit ok, input string what);
        checks++;
        if (!ok) begin failed++; if (failed < 20) $display("[FAIL] %s at %0t", what, $time); end
    endfunction
    always @(posedge clk) if (u_dut.w_rst_n) begin
        want   <= {u_dut.w_hs_n, u_dut.w_vs_n, u_dut.w_rgb[23:20], u_dut.w_rgb[15:12], u_dut.w_rgb[7:4]};
        if (dark && odd) begin
            want[11:0] <= {dim(u_dut.w_rgb[23:16]), dim(u_dut.w_rgb[15:8]), dim(u_dut.w_rgb[7:0])};
            if (|u_dut.w_rgb) darkened++;
        end
        want_q <= want;
        if (vs_w && !u_dut.w_vs_n) begin odd = 1'b0; dark = sw[5]; end
        else if (de_q && !u_dut.w_de) odd = !odd;
        vs_w = u_dut.w_vs_n; de_q = u_dut.w_de;
        if (clocks > 3) check({hs, vs, r, g, b} === want_q, "VGA pins");
        clocks++; lines++;
        if (|{r, g, b}) lit++;
        if (hs_q && !hs) begin if (clocks > 5000) check(lines == 3200, "clocks a line"); lines = 0; end
        if (vs_q && !vs) falls++;
        hs_q <= hs; vs_q <= vs;
    end
    initial begin
        wait (falls == 3);
        check((led & 8'b1100_1111) === 8'b1000_1000, "LEDs");    // No codec here, so LD4 and LD5 say what they like
        check(frames > 1000, "sound frames");
        check(lit > 2 * 4 * 640 * 470, "a picture on the pins");
        check(darkened == 0, "no dark lines before SW5");
        // The buttons on the pad; nothing is plugged in, so it is all the board's
        for (int i = 0; i < 4; i++) begin
            push = 4'(1 << i); repeat (10) @(posedge clk);
            check(u_dut.r_pads === (32'h8000 | (i == 0 ? 32'h8 : i == 1 ? 32'h4 : i == 2 ? 32'h2 : 32'h1)), "a button on the pad");
        end
        push = 4'd0; sw[7] = 1'b1; repeat (10) @(posedge clk);
        check(u_dut.r_pads === 32'h8800, "SW7 is Start");
        sw = 3'b001;                                                // SW5
        push = 4'b1100; repeat (10) @(posedge clk);
        check(u_dut.r_pads === 32'h8000, "with SW5 up BTNU and BTND aren't the pad's");
        push = 4'd0;
        wait (falls >= 5);
        check(darkened > 4 * 600 * 230, "dark lines");
        check(led === 8'h0F, "level 8 on the LEDs");
        force u_dut.r_left = 16'sd16000; force u_dut.r_right = -16'sd16000;
        sw = 3'b010; repeat (100) @(posedge clk);                   // SW6
        check(led === 8'hFF && u_dut.w_loud_l === 16'sd15999 && u_dut.w_loud_r === -16'sd16000, "full volume to begin with");
        push = 4'b0100; repeat (3_400_000) @(posedge clk);          // Two samples of the button
        push = 4'd0; repeat (100) @(posedge clk);
        check(led === 8'h7F && u_dut.w_loud_l === 16'sd11326 && u_dut.w_loud_r === -16'sd11327, "3 dB less");
        wait (falls >= 8);
        sw = 3'b000; repeat (100) @(posedge clk);
        check((led & 8'b1100_1111) === 8'b1000_1000 || (led & 8'b1100_1111) === 8'b1000_1001, "the lights are back");
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end
    initial begin #200ms; $display("SIMULATION FAIL: the pictures stopped"); $finish; end
endmodule : greek_zedboard_tb
