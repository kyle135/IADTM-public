//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        dvi_serializer_v5_tb.sv
// Module:      dvi_serializer_v5_tb
// Description: VER-016: checks dvi_serializer's VIRTEX5 path (Virtex-5 OSERDES
//              MASTER/SLAVE, 10:1 DDR) against the GENERIC path, bit for bit.
//              Run by `make virtex5_check` in Questa, twice:
//                - RTL: dvi_serializer_v5_top over Xilinx's UNISIM OSERDES model;
//                - GATE (+define+GATE): netgen's post-PAR SIMPRIM netlist of the
//                  same top for xc5vlx50t-1-ff1136, with its SDF timing.
//              A GENERIC dvi_serializer (RTL) runs beside it on the same clocks and
//              words. Each output's bits are recovered from the times of its
//              transitions (one bit is half a clk_5x period), so a fixed pad or
//              route delay does not matter; a pulse of nonzero width shorter than
//              half a bit is counted as a glitch (GENERIC's clock-level output mux
//              flips for zero time at each clk_5x rising edge, which adds no bit). Each recovered stream must contain the sent
//              words, tmds_word[0] first, at exactly one bit offset; that offset
//              is printed as each path's latency.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module dvi_serializer_v5_tb;

    localparam real T5    = 8.0;        // clk_5x period (125 MHz)
    localparam real TBIT  = T5 / 2.0;   // one serial bit (DDR)
    localparam int  NWORD = 400;        // words sent
    localparam int  SKIP  = 8;          // words before the check window (reset, latency)
    localparam int  NBITS = 10 * NWORD;

    reg        clk_5x    = 1'b0;
    reg        clk_pixel = 1'b0;
    reg        rst_n     = 1'b0;
    reg  [9:0] tmds_word = 10'd0;

    // Both clocks start together, so clk_pixel's rising edges sit on clk_5x's, as
    // two outputs of one PLL would.
    always #(T5 / 2.0)       clk_5x    = ~clk_5x;
    always #(T5 * 5.0 / 2.0) clk_pixel = ~clk_pixel;

    wire w_v5, w_gen, w_gen_n;

    dvi_serializer_v5_top u_v5 (
        .clk_pixel  ( clk_pixel ),
        .clk_5x     ( clk_5x    ),
        .rst_n      ( rst_n     ),
        .tmds_word  ( tmds_word ),
        .serial_out ( w_v5      )
    );

    dvi_serializer #( .TECHNOLOGY ( "GENERIC" ) ) u_gen (
        .clk_pixel    ( clk_pixel ),
        .clk_5x       ( clk_5x    ),
        .rst_n        ( rst_n     ),
        .tmds_word    ( tmds_word ),
        .serial_out   ( w_gen     ),
        .serial_out_n ( w_gen_n   )
    );

    //-----------------------------------------------------------------------------------
    // Words: fixed patterns first (all zeros, all ones, alternating, walking one and
    // walking zero), then random words.
    //-----------------------------------------------------------------------------------
    reg [9:0] sent [0:NWORD-1];
    bit       sent_bits [0:NBITS-1];

    initial begin
        static int seed = 32'h0E1D_0016;
        static int n    = 0;
        sent[n++] = 10'h000; sent[n++] = 10'h3FF; sent[n++] = 10'h155; sent[n++] = 10'h2AA;
        for (int b = 0; b < 10; b++) sent[n++] = 10'(1 << b);
        for (int b = 0; b < 10; b++) sent[n++] = ~10'(1 << b);
        while (n < NWORD) sent[n++] = 10'($random(seed));
        for (int w = 0; w < NWORD; w++)
            for (int b = 0; b < 10; b++) sent_bits[10*w + b] = sent[w][b];
    end

    //-----------------------------------------------------------------------------------
    // Bit recovery from transition times. Recording starts at `rec_on`; each run of a
    // level lasting n bit times adds n bits of that level.
    //-----------------------------------------------------------------------------------
    bit  rec_on = 1'b0;
    bit  q_v5 [$], q_gen [$];
    int  glitch_v5 = 0, glitch_gen = 0;

    task automatic recover(ref bit q [$], input bit level, input realtime dt, ref int glitches);
        int n = int'(dt / TBIT); // rounds to the nearest bit count
        if (dt > 0.0 && dt < TBIT / 2.0) glitches++; // dt == 0: a delta-cycle flip, no width
        for (int i = 0; i < n; i++) q.push_back(level);
    endtask

    realtime t_v5, t_gen;
    bit      lv_v5, lv_gen;

    always @(w_v5) if (rec_on) begin
        recover(q_v5, lv_v5, $realtime - t_v5, glitch_v5);
        t_v5 = $realtime; lv_v5 = w_v5;
    end
    always @(w_gen) if (rec_on) begin
        recover(q_gen, lv_gen, $realtime - t_gen, glitch_gen);
        t_gen = $realtime; lv_gen = w_gen;
    end

    // The offset in q at which sent_bits[10*SKIP ...] appears; -1 if nowhere, -2 if
    // at more than one offset.
    function automatic int find_offset(ref bit q [$]);
        int found = -1;
        int len   = 10 * (NWORD - 2 * SKIP);
        for (int o = 0; o + len <= q.size(); o++) begin
            bit ok = 1'b1;
            for (int i = 0; i < len && ok; i++)
                if (q[o + i] !== sent_bits[10*SKIP + i]) ok = 1'b0;
            if (ok) found = (found == -1) ? o : -2;
        end
        return found;
    endfunction

    //-----------------------------------------------------------------------------------
    // Stimulus: a new word at each falling edge of clk_pixel, half a period before the
    // rising edge that takes it (OSERDES's CLKDIV, GENERIC's phase-4 reload never on
    // that edge).
    //-----------------------------------------------------------------------------------
    initial begin
        static int errors = 0;
        int off_v5, off_gen;
`ifdef GATE
        $display("[dvi_serializer_v5_tb] GATE: post-PAR SIMPRIM netlist with SDF");
`else
        $display("[dvi_serializer_v5_tb] RTL: UNISIM OSERDES model");
`endif
        // glbl's GSR is high for the first 100 ns.
        repeat (20) @(posedge clk_pixel);
        @(negedge clk_pixel) rst_n = 1'b1;
        repeat (4) @(posedge clk_pixel);
        @(negedge clk_pixel);
        t_v5 = $realtime; lv_v5 = w_v5; t_gen = $realtime; lv_gen = w_gen; rec_on = 1'b1;
        for (int w = 0; w < NWORD; w++) begin
            tmds_word = sent[w];
            @(negedge clk_pixel);
        end
        tmds_word = 10'h0F0; // a level change after the last word ends its last run
        repeat (6) @(negedge clk_pixel);
        rec_on = 1'b0;

        off_v5  = find_offset(q_v5);
        off_gen = find_offset(q_gen);
        $display("[dvi_serializer_v5_tb] VIRTEX5: %0d bits recovered, offset %0d, %0d glitches",
                 q_v5.size(), off_v5, glitch_v5);
        $display("[dvi_serializer_v5_tb] GENERIC: %0d bits recovered, offset %0d, %0d glitches",
                 q_gen.size(), off_gen, glitch_gen);
        if (off_v5 < 0)  begin errors++; $display("MISMATCH: VIRTEX5 stream does not hold the sent words (%0d)", off_v5); end
        if (off_gen < 0) begin errors++; $display("MISMATCH: GENERIC stream does not hold the sent words (%0d)", off_gen); end
        if (glitch_v5 != 0 || glitch_gen != 0) errors++;
        if (errors == 0)
            $display("[dvi_serializer_v5_tb] SIMULATION PASS - %0d words bit-exact on both paths, VIRTEX5 %0d bits later than GENERIC",
                     NWORD - 2 * SKIP, off_v5 - off_gen);
        else
            $display("[dvi_serializer_v5_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

endmodule : dvi_serializer_v5_tb
