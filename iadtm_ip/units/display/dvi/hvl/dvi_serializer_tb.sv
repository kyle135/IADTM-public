//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        dvi_serializer_tb.sv
// Module:      dvi_serializer_tb
// Description: Direct (non-UVM) self-checking testbench for the GENERIC
//              variant of dvi_serializer. Feeds 50 pseudo-random 10-bit
//              words and captures exactly 10 bit-slots per word (5 clk_5x
//              periods x 2 bits, DDR), checking the captured serial stream
//              is bit-exact and in the documented order (tmds_word[0] first).
//
//              Only the GENERIC path is checked here - the VIRTEX5/OSERDES2
//              path cannot be functionally simulated without Xilinx's
//              SIMPRIM gate-level models, which this testbench does not
//              pull in; it has only been checked for structural
//              synthesizability against the real primitive (see the unit
//              README).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module dvi_serializer_tb;

    reg        clk_pixel = 1'b0;
    reg        clk_5x    = 1'b0;
    reg        rst_n;
    reg  [9:0] tmds_word;
    wire       serial_out, serial_out_n;

    always #25 clk_pixel = ~clk_pixel; // reference only - not timing-critical here
    always #5  clk_5x    = ~clk_5x;    // 2 serial bits per clk_5x period (DDR)

    dvi_serializer #( .TECHNOLOGY ( "GENERIC" ) ) u_dut (
        .clk_pixel  ( clk_pixel  ),
        .clk_5x     ( clk_5x     ),
        .rst_n      ( rst_n      ),
        .tmds_word  ( tmds_word  ),
        .serial_out   ( serial_out   ),
        .serial_out_n ( serial_out_n )
    );

    reg [9:0] captured;
    integer   i, errors, word_trial;
    integer   seed = 32'hFACEFEED;

    initial begin
        errors    = 0;
        #1 rst_n  = 1'b0;
        tmds_word = 10'b0000000000;
        repeat (6) @(posedge clk_5x);
        #1 rst_n  = 1'b1;

        for (word_trial = 0; word_trial < 50; word_trial = word_trial + 1) begin
            tmds_word = $random(seed) & 10'h3FF;
            // Synchronize to a phase boundary so each word's 10 bits are
            // captured from a single, unambiguous reload.
            wait (u_dut.GEN_GENERIC.r_phase == 3'd4);
            @(posedge clk_5x); // this edge reloads r_hold <= tmds_word
            for (i = 0; i < 10; i = i + 1) begin
                if (i[0] == 1'b0) begin
                    @(posedge clk_5x); #1; captured[i] = serial_out;
                end
                else begin
                    @(negedge clk_5x); #1; captured[i] = serial_out;
                end
            end
            if (captured !== tmds_word) begin
                errors = errors + 1;
                $display("MISMATCH trial=%0d sent=%03h captured=%03h", word_trial, tmds_word, captured);
            end
        end

        if (errors == 0)
            $display("[dvi_serializer_tb] SIMULATION PASS - %0d words verified bit-exact", word_trial);
        else
            $display("[dvi_serializer_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

endmodule : dvi_serializer_tb
