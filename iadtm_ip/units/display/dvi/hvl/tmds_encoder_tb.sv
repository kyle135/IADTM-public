//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        tmds_encoder_tb.sv
// Module:      tmds_encoder_tb
// Description: Direct (non-UVM) self-checking testbench for tmds_encoder.
//              Not a full UVM environment - see the unit README for why a
//              lighter-weight testbench was used here.
//
//              Checks:
//                1) Encode/decode roundtrip over 20,000 pseudo-random 8-bit
//                   data-period symbols, using an independent reference
//                   decoder (the mathematical inverse of the encoder's
//                   data-period path) built into this testbench.
//                2) The running-disparity accumulator actually varies
//                   (catches a "DC-balance logic is dead" class of bug -
//                   this exact bug was hit and fixed once already while
//                   developing this testbench, from a reset-sequencing race
//                   in an earlier draft, not the DUT) and stays within the
//                   DVI 1.0 theoretical bound of +/-8 for an 8-bit channel.
//                3) The four fixed control-period tokens (DE=0) are emitted
//                   exactly as specified for all four {c1,c0} combinations.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module tmds_encoder_tb;

    reg        clk = 1'b0;
    reg        rst_n;
    reg  [7:0] data = 8'h00;
    reg        c0 = 1'b0, c1 = 1'b0, de = 1'b1;
    wire [9:0] tmds;

    always #5 clk = ~clk;

    tmds_encoder u_dut (
        .clk   ( clk   ),
        .rst_n ( rst_n ),
        .data  ( data  ),
        .c0    ( c0    ),
        .c1    ( c1    ),
        .de    ( de    ),
        .tmds  ( tmds  )
    );

    //-----------------------------------------------------------------------------------
    // Reference decoder: inverse of the DUT's data-period encode path.
    // Testbench-only - not part of the design.
    //-----------------------------------------------------------------------------------
    function automatic [7:0] tmds_decode_data;
        input [9:0] q;
        reg   [7:0] data_pre;
        reg   [8:0] qm;
        reg   [7:0] d;
        integer     i;
        begin
            data_pre = q[9] ? ~q[7:0] : q[7:0];
            qm = {q[8], data_pre};
            d[0] = qm[0];
            for (i = 1; i < 8; i = i + 1)
                d[i] = qm[i] ^ qm[i-1] ^ ~qm[8];
            tmds_decode_data = d;
        end
    endfunction

    integer errors           = 0;
    integer trials           = 0;
    integer max_abs_cnt_seen = 0;
    reg [7:0] expected_data;
    reg [7:0] decoded;
    integer   seed = 32'hC0FFEE;

    initial begin
        // Note the #1 before the first blocking assignment to rst_n: without
        // it, rst_n's declaration-time value (0) never produces a real
        // negedge transition for the DUT's async-reset sensitivity to catch
        // in the same delta cycle - a real bug hit while developing this
        // testbench (the DUT was fine; the testbench silently never reset).
        #1 rst_n = 1'b0;
        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;

        for (trials = 0; trials < 20000; trials = trials + 1) begin
            data          = $random(seed);
            expected_data = data;
            @(posedge clk);
            #1;
            decoded = tmds_decode_data(tmds);
            if (decoded !== expected_data) begin
                errors = errors + 1;
                if (errors < 10)
                    $display("MISMATCH: expected %02h got %02h (tmds=%03h) at trial %0d",
                              expected_data, decoded, tmds, trials);
            end
            if (u_dut.r_cnt >  max_abs_cnt_seen) max_abs_cnt_seen = u_dut.r_cnt;
            if (-u_dut.r_cnt > max_abs_cnt_seen) max_abs_cnt_seen = -u_dut.r_cnt;
        end
        $display("[tmds_encoder_tb] roundtrip trials=%0d errors=%0d", trials, errors);
        $display("[tmds_encoder_tb] max |running disparity| observed = %0d", max_abs_cnt_seen);
        if (max_abs_cnt_seen == 0) begin
            errors = errors + 1;
            $display("[tmds_encoder_tb] SUSPICIOUS: disparity never moved - DC-balance logic likely dead");
        end
        if (max_abs_cnt_seen > 8) begin
            errors = errors + 1;
            $display("[tmds_encoder_tb] DISPARITY BOUND VIOLATION (expected <= 8)");
        end

        de = 1'b0;
        c1 = 1'b0; c0 = 1'b0; @(posedge clk); #1;
        if (tmds !== 10'b1101010100) begin errors = errors + 1; $display("CTRL00 MISMATCH: %03h", tmds); end
        c1 = 1'b0; c0 = 1'b1; @(posedge clk); #1;
        if (tmds !== 10'b0010101011) begin errors = errors + 1; $display("CTRL01 MISMATCH: %03h", tmds); end
        c1 = 1'b1; c0 = 1'b0; @(posedge clk); #1;
        if (tmds !== 10'b0101010100) begin errors = errors + 1; $display("CTRL10 MISMATCH: %03h", tmds); end
        c1 = 1'b1; c0 = 1'b1; @(posedge clk); #1;
        if (tmds !== 10'b1010101011) begin errors = errors + 1; $display("CTRL11 MISMATCH: %03h", tmds); end

        if (errors == 0)
            $display("[tmds_encoder_tb] SIMULATION PASS");
        else
            $display("[tmds_encoder_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

endmodule : tmds_encoder_tb
