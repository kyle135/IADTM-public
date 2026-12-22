//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vga_doubler_tb.sv
//  Module:      ss_vga_doubler_tb
//  Description:
//      ss_vga_doubler alone: VDP2's timing (made here, with ss_zed_core's clock enables)
//      in 320 x 224, 352 x 240, 352 x 224 and 320 x 240, every dot a different colour.
//      Checks: vga_sync   a horizontal sync every 1,820 clocks (2 either way), 218 wide;
//                         526 lines and one six-line vertical sync a frame
//              vga_dots   every line shown twice, each dot four clocks wide, in the
//                         middle of the 640 dots' time, sampled in the middle of the
//                         dot; black everywhere else
//              scanlines  zedboard_scanlines behind it (ALTERNATE) darkens one showing of
//                         every line and leaves the other alone: the second in one frame,
//                         the first in the next; both kinds of frame must be seen
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_vga_doubler_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // The dot clock as ss_zed_core makes it
    logic        m352 = 1'b0, m240 = 1'b0, ce_sys = 1'b0, ce_dot = 1'b0;
    logic [31:0] acc = '0;
    logic [1:0]  ph = '0;
    wire  [32:0] sum = {1'b0, acc} + 33'd2014666976;
    wire         go  = !ce_sys && (m352 || sum[32]);
    always @(posedge clk) begin
        acc <= sum[31:0]; ce_sys <= go; ce_dot <= go && ph == 2'd3;
        if (go) ph <= ph + 2'd1;
    end

    function automatic logic [11:0] color(input int f, input int l, input int d);
        color = 12'((f * 911 + l * 37 + d * 13 + (l ^ d) * 5) % 4095 + 1);      // never black
    endfunction

    int   dot = 0, line = 0, frame = 0;
    int   hact, vact, vsl;
    assign hact = m352 ? 352 : 320;
    assign vact = m240 ? 240 : 224;
    assign vsl  = m240 ? 245 : 237;
    logic pix_ce = 1'b0, hs = 1'b0, vs = 1'b0, de = 1'b0;
    logic [11:0] rgb = '0;
    always @(posedge clk) begin
        pix_ce <= ce_dot;
        if (ce_dot) begin
            de  <= dot < hact && line < vact;
            hs  <= dot >= hact + 24 && dot < hact + 56;
            vs  <= line >= vsl && line < vsl + 3;
            rgb <= (dot < hact && line < vact) ? color(frame, line, dot) : 12'd0;
            if (dot == (m352 ? 454 : 426)) begin
                dot <= 0;
                if (line == 262) begin line <= 0; frame <= frame + 1; end
                else line <= line + 1;
            end else dot <= dot + 1;
        end
    end

    logic [3:0] r, g, b;
    logic       vhs, vvs;
    ss_vga_doubler dut (.i_clk(clk), .i_rst_n(rst_n), .i_pix_ce(pix_ce), .i_rgb(rgb),
        .i_hs(hs), .i_vs(vs), .i_de(de), .o_r(r), .o_g(g), .o_b(b), .o_hs(vhs), .o_vs(vvs));

    // SW6's scanlines behind it, as ss_zedboard_top has them, at their first level (8)
    logic [11:0] scan;
    zedboard_scanlines #(.CLK_HZ(57_232_704), .W(4), .USE_DE(1'b0), .HS_ODD(1'b1), .ALTERNATE(1'b1)) scanlines (
        .i_clk(clk), .i_mode(1'b1), .i_up(1'b0), .i_down(1'b0), .i_rgb({r, g, b}), .i_hsync(vhs),
        .i_vsync(vvs), .i_de(1'b0), .o_rgb(scan), .o_hsync(), .o_vsync(), .o_de(), .o_level(), .o_bar());
    function automatic logic [11:0] darker(input logic [11:0] q);
        darker = {4'(int'(q[11:8]) * 120 / 256), 4'(int'(q[7:4]) * 120 / 256), 4'(int'(q[3:0]) * 120 / 256)};
    endfunction

    int errors = 0;
    task automatic fail(input string what, input int got, input int want);
        errors++;
        if (errors < 20) $display("FAIL %s: %0d, want %0d (frame %0d line %0d, VGA clock %0d)",
                                  what, got, want, frame, line, c);
    endtask

    // The VGA line: c counts from the sync's fall; src is the console's line it shows
    int   n_dark [2] = '{0, 0};                // Samples checked in frames of each kind
    int   c = 0, low = 0, src = -1, twice = 0, lines = 0, vlow = 0, n_dots = 0, n_lines = 0;
    logic hq = 1'b1, vq = 1'b1, on = 1'b0;
    always @(posedge clk) begin
        hq <= vhs; vq <= vvs;
        c  <= c + 1;
        if (hq && !vhs) begin
            c <= 1;
            if (on && (c < 1818 || c > 1822)) fail("vga_sync: clocks in a line", c, 1820);
            lines <= lines + 1; n_lines++;
            if (!vvs) vlow <= vlow + 1;
            // a new pair starts in the console's horizontal blank, after line `line`;
            // the second showing starts inside its next line
            if (dot > hact) begin
                if (on && twice != 2) fail("vga_dots: times a line is shown", twice, 2);
                src <= line; twice <= 1;
            end else twice <= twice + 1;
        end
        if (!vhs) low <= low + 1;
        if (!hq && vhs) begin
            if (on && low != 218) fail("vga_sync: sync width", low, 218);
            low <= 0;
        end
        if (vq && !vvs) begin
            if (on && lines != 526) fail("vga_sync: lines in a frame", lines, 526);
            if (on && vlow != 6) fail("vga_sync: lines of vertical sync", vlow, 6);
            lines <= 0; vlow <= 0;
        end
        if (on) begin
            automatic int first = 327 + 728 - 2 * hact;
            automatic int k = c - first;
            if (src < vact && k >= 0 && k < 4 * hact) begin
                if (k % 4 == 1 || k % 4 == 2) begin
                    n_dots++;
                    if ({r, g, b} != color(frame, src, k / 4))
                        fail("vga_dots: colour", int'({r, g, b}), int'(color(frame, src, k / 4)));
                    // The second showing is the dark one, the first in every other frame
                    if (k % 4 == 2) n_dark[scanlines.r_frame]++;
                    if (k % 4 == 2 && scan != (((twice == 2) ^ scanlines.r_frame) ? darker(color(frame, src, k / 4))
                                                          : color(frame, src, k / 4)))
                        fail("scanlines: colour", int'(scan), int'(color(frame, src, k / 4)));
                end
            end else if ({r, g, b} != 12'd0 && (k < -1 || k > 4 * hact))
                fail("vga_dots: not black outside the picture", int'({r, g, b}), 0);
        end
    end

    initial begin
        repeat (10) @(posedge clk);
        rst_n <= 1'b1;
        for (int m = 0; m < 4; m++) begin
            on = 1'b0;
            while (line != 255) @(posedge clk);
            m352 = (m == 1 || m == 2); m240 = (m == 1 || m == 3);
            while (line != 254) @(posedge clk);         // a frame to settle
            @(negedge vhs);
            repeat (100) @(posedge clk);
            on = 1'b1;
            repeat (2) begin
                while (line != 100) @(posedge clk);
                while (line != 254) @(posedge clk);
            end
        end
        $display("check vga_dots: %0d samples; vga_sync: %0d lines", n_dots, n_lines);
        $display("check scanlines: %0d samples with the second showing dark, %0d with the first", n_dark[0], n_dark[1]);
        if (n_dots == 0 || n_dark[0] == 0 || n_dark[1] == 0) errors++;
        if (errors != 0) $fatal(1, "ss_vga_doubler_tb: FAIL (%0d errors)", errors);
        $display("ss_vga_doubler_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
