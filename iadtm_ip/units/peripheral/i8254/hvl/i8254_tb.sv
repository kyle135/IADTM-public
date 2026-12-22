//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        i8254_tb.sv
//  Module:      i8254_tb
//  Description:
//      Self-checking bench for i8254. Expected waveforms are written out from the 8254
//      datasheet, one character per CLK: all six modes, gates, retriggers, new counts
//      while running, BCD, byte access, the count latch and read-back. The last test is
//      the SGI 4D/70's chain: counter 2 clocks counters 0 and 1.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module i8254_tb;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        wr = 1'b0, rd = 1'b0;
    logic [1:0]  adr = '0;
    logic [7:0]  wdat = '0;
    wire  [7:0]  rdat;
    logic        tick_en = 1'b0;               // Manual CLK for all three counters
    logic        chain   = 1'b0;               // The 4D/70's wiring
    logic [2:0]  gate = 3'b111;
    wire  [2:0]  out;
    logic        out2_d = 1'b1;
    wire  [2:0]  clk_en;
    int          pass_count = 0, fail_count = 0;

    always #5 clk = ~clk;
    always_ff @(posedge clk) out2_d <= out[2];
    assign clk_en = chain ? {1'b1, {2{out2_d && !out[2]}}} : {3{tick_en}};

    i8254 dut (.i_clk(clk), .i_rst_n(rst_n), .i_wr(wr), .i_rd(rd), .i_adr(adr),
               .i_wdat(wdat), .o_rdat(rdat), .i_clk_en(clk_en), .i_gate(gate), .o_out(out));

    task automatic check(input string name, input int got, input int want);
        if (got === want) pass_count++;
        else begin
            fail_count++;
            $display("[i8254_tb] MISMATCH %s: got %0h, want %0h", name, got, want);
        end
    endtask

    task automatic write(input logic [1:0] a, input logic [7:0] d);
        @(negedge clk); wr = 1'b1; adr = a; wdat = d;
        @(negedge clk); wr = 1'b0;
    endtask

    task automatic read(input logic [1:0] a, output logic [7:0] d);
        @(negedge clk); rd = 1'b1; adr = a;
        #1 d = rdat;
        @(negedge clk); rd = 1'b0;
    endtask

    task automatic read16(input logic [1:0] a, output logic [15:0] d);
        read(a, d[7:0]);
        read(a, d[15:8]);
    endtask

    task automatic tick(input int n = 1);
        repeat (n) begin
            @(negedge clk); tick_en = 1'b1;
            @(negedge clk); tick_en = 1'b0;
            @(negedge clk);
        end
    endtask

    // Compare OUT after each CLK with a string of H and L.
    task automatic wave(input string name, input int c, input string want);
        string got = "";
        for (int i = 0; i < want.len(); i++) begin
            tick();
            got = {got, out[c] ? "H" : "L"};
        end
        if (got == want) pass_count++;
        else begin
            fail_count++;
            $display("[i8254_tb] MISMATCH %s: got %s, want %s", name, got, want);
        end
    endtask

    logic [7:0]  b;
    logic [15:0] w;
    int          t0_edges, t1_edges, t2_edges, first0, last0, first1, last1;

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // Mode 0: OUT rises N + 1 CLKs after the write.
        write(3, 8'h10); check("mode 0 OUT after control", out[0], 0);
        write(0, 8'd4);
        wave("mode 0, N=4", 0, "LLLLHHH");
        write(0, 8'd2); check("mode 0 rewrite takes OUT low", out[0], 0);
        wave("mode 0 rewrite, N=2", 0, "LLHH");
        write(0, 8'd3); tick(2); gate[0] = 1'b0;
        wave("mode 0 gate low holds", 0, "LLLL");
        gate[0] = 1'b1;
        wave("mode 0 gate high goes on", 0, "LHH");

        // Mode 0 with two bytes: the first byte stops the count.
        write(3, 8'h30); write(0, 8'h03); write(0, 8'h00); tick(2);
        write(0, 8'h02); tick(5); check("mode 0 first byte stops", out[0], 0);
        write(0, 8'h00); wave("mode 0 second byte starts", 0, "LLH");

        // Mode 1: one-shot on the gate, retriggerable.
        gate[1] = 1'b0;
        write(3, 8'h52); check("mode 1 OUT after control", out[1], 1);
        write(1, 8'd3);
        wave("mode 1 waits for the gate", 1, "HHH");
        gate[1] = 1'b1; wave("mode 1, N=3", 1, "LLLHH");
        gate[1] = 1'b0; tick(); gate[1] = 1'b1; tick(2);
        gate[1] = 1'b0; tick(0); @(negedge clk); gate[1] = 1'b1;
        wave("mode 1 retrigger", 1, "LLLHH");
        gate[1] = 1'b0; tick(); gate[1] = 1'b1; tick();
        write(1, 8'd2);
        wave("mode 1 new count waits", 1, "LLHH");
        gate[1] = 1'b0; tick(); gate[1] = 1'b1;
        wave("mode 1 new count used", 1, "LLHH");

        // Mode 2: low for one CLK in N.
        write(3, 8'h94); write(2, 8'd4);
        check("mode 2 OUT after control", out[2], 1);
        wave("mode 2, N=4", 2, "HHHLHHHLHHHL");
        write(2, 8'd3);
        wave("mode 2 new count at the reload", 2, "HHLHHL");
        tick(); gate[2] = 1'b0;
        wave("mode 2 gate low", 2, "HHH");
        gate[2] = 1'b1;
        wave("mode 2 gate restarts", 2, "HHLHHL");
        gate[2] = 1'b0; #1 check("mode 2 gate forces OUT high", out[2], 1);
        gate[2] = 1'b1; #1;
        write(3, 8'h9C); write(2, 8'd3);        // M2 is a don't-care
        wave("mode 6 is mode 2", 2, "HHLHHL");

        // Mode 3: square wave, one CLK longer high for odd counts.
        write(3, 8'h16); write(0, 8'd4);
        wave("mode 3, N=4", 0, "HHLLHHLLHH");
        write(3, 8'h16); write(0, 8'd5);
        wave("mode 3, N=5", 0, "HHHLLHHHLLHHH");
        tick(); gate[0] = 1'b0; #1 check("mode 3 gate forces OUT high", out[0], 1);
        wave("mode 3 gate low", 0, "HH");
        gate[0] = 1'b1; wave("mode 3 gate restarts", 0, "HHHLL");
        write(3, 8'h16); write(0, 8'd6); tick(3);
        write(0, 8'd4);
        wave("mode 3 new count at the half", 0, "LLHHLL");

        // Mode 4: software strobe. Mode 5: hardware strobe.
        write(3, 8'h18); write(0, 8'd3);
        wave("mode 4, N=3", 0, "HHHLHHHH");
        write(0, 8'd2); wave("mode 4 again", 0, "HHLHH");
        gate[1] = 1'b0;
        write(3, 8'h5A); write(1, 8'd3); wave("mode 5 waits", 1, "HHHHH");
        gate[1] = 1'b1; wave("mode 5, N=3", 1, "HHHLHH");
        gate[1] = 1'b0; tick(); gate[1] = 1'b1; tick(2);
        gate[1] = 1'b0; @(negedge clk); gate[1] = 1'b1;
        wave("mode 5 retrigger", 1, "HHHLH");

        // Access: high byte only, count latch, a second latch ignored.
        write(3, 8'h20); write(0, 8'h02); tick();
        read(0, b); check("high byte only", b, 8'h02);
        write(3, 8'h34); write(0, 8'h34); write(0, 8'h12); tick(5);
        write(3, 8'h00); tick(3); write(3, 8'h00); tick(3);
        read16(0, w); check("count latched, once", w, 16'h1230);
        read16(0, w); check("count unlatched", w, 16'h122A);
        write(3, 8'h34); write(0, 8'h00); write(0, 8'h00); tick(2);
        read16(0, w); check("count 0 is 65536", w, 16'hFFFF);

        // BCD borrows across digits.
        write(3, 8'h31); write(0, 8'h00); write(0, 8'h10); tick(2);
        read16(0, w); check("BCD 1000 - 1", w, 16'h0999);
        tick(10); read16(0, w); check("BCD 999 - 10", w, 16'h0989);
        write(3, 8'h31); write(0, 8'h00); write(0, 8'h00); tick(2);
        read16(0, w); check("BCD 0 - 1", w, 16'h9999);

        // Read-back: status first, then the count; the null count flag.
        write(3, 8'hB4); write(2, 8'h0A); write(2, 8'h00);
        write(3, 8'hE8); read(2, b); check("status before the load", b, 8'hF4);
        tick(3); write(3, 8'hC8); tick(2);
        read(2, b);   check("status, latched with the count", b, 8'hB4);
        read16(2, w); check("count, latched with the status", w, 16'h0008);
        write(3, 8'hDE); read16(0, w); read16(1, w); read16(2, w);
        check("read-back latches the count alone", w, 16'h0006);
        read(3, b); check("control register reads 0", b, 8'h00);

        // The 4D/70's setup: 3.6864 MHz / 0x400 = 3600 Hz, then /0x3C and /0x24.
        write(3, 8'hB4); write(2, 8'h00); write(2, 8'h04);
        write(3, 8'h34); write(0, 8'h3C); write(0, 8'h00);
        write(3, 8'h74); write(1, 8'h24); write(1, 8'h00);
        chain = 1'b1;
        begin
            automatic logic [2:0] was = out;
            t0_edges = 0; t1_edges = 0; t2_edges = 0;
            for (int i = 0; i < 1024 * 60 * 4; i++) begin
                @(negedge clk);
                if (out[2] && !was[2]) t2_edges++;
                if (out[0] && !was[0]) begin
                    if (t0_edges == 0) first0 = i;
                    t0_edges++; last0 = i;
                end
                if (out[1] && !was[1]) begin
                    if (t1_edges == 0) first1 = i;
                    t1_edges++; last1 = i;
                end
                was = out;
            end
        end
        check("chain: counter 2 pulses", t2_edges, 239);
        check("chain: counter 0 period", (last0 - first0) / (t0_edges - 1), 61440);
        check("chain: counter 1 period", (last1 - first1) / (t1_edges - 1), 36864);

        $display("[i8254_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count == 0) $display("[i8254_tb] SIMULATION PASS");
        else                 $fatal(1, "[i8254_tb] SIMULATION FAIL");
        $finish;
    end

endmodule : i8254_tb
`default_nettype wire
