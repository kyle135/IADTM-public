//---------------------------------------------------------------------------------------
// File Name: ps1_mdec_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: ps1_mdec against sw/tools/ps1_mdec_ref.py (FEAT-085, step 2)
//      First directed checks of the status register: its reset value, the requests, the
//      parameter count of a decode of padding only (no output), and MDEC1's reset in the
//      middle of a command. Then the model's vectors: +IN=<mdec_in.hex> is written word by
//      word, each word at random through MDEC0 or the DMA0 port, with random pauses; the
//      output is taken at random through MDEC0 or the DMA1 port, with random pauses, and
//      must be +OUT=<mdec_out.hex> word for word, with nothing after it. The status
//      register is read at random along the way and checked against the FIFOs' ports.
//      +SEED=<n> seeds the randomness. +FAST drops the pauses and the status reads: data in
//      by DMA0 and out by DMA1 whenever they are ready, to measure the clocks a macroblock
//      takes.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps1_mdec_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic        sel = 1'b0, we = 1'b0, re = 1'b0;
    logic [ 2:2] adr = '0;
    logic [31:0] wdat = '0;
    wire  [31:0] rdat;
    wire         ack;
    logic        in_wr = 1'b0, out_rd = 1'b0;
    logic [31:0] in_wdat = '0;
    wire         in_dreq, in_wrdy, out_dreq, out_rrdy;
    wire  [31:0] out_rdat;

    always #5 clk = ~clk;

    ps1_mdec dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_adr ( adr ), .i_wdat ( wdat ), .i_byte_en ( 4'hF ), .i_we ( we ),
        .i_re ( re ), .o_rdat ( rdat ), .o_ack ( ack ),
        .o_in_dreq ( in_dreq ), .o_in_wrdy ( in_wrdy ), .i_in_wr ( in_wr ), .i_in_wdat ( in_wdat ),
        .o_out_dreq ( out_dreq ), .o_out_rrdy ( out_rrdy ), .i_out_rd ( out_rd ), .o_out_rdat ( out_rdat ));

    int errors = 0;
    task automatic fail(input string msg);
        if (errors < 10) $display("FAIL: %s", msg);
        errors++;
    endtask

    task automatic bus_write(input logic a, input logic [31:0] d);
        @(negedge clk); sel = 1; we = 1; adr = a; wdat = d;
        @(negedge clk); sel = 0; we = 0;
    endtask

    task automatic bus_read(input logic a, output logic [31:0] d);
        @(negedge clk); sel = 1; re = 1; adr = a;
        @(negedge clk); sel = 0; re = 0; d = rdat;
    endtask

    task automatic expect_status(input logic [31:0] want, input logic [31:0] mask, input string what);
        logic [31:0] st;
        bus_read(1, st);
        if ((st & mask) != (want & mask)) fail($sformatf("%s: status %h, expected %h (mask %h)", what, st, want, mask));
    endtask

    // The vectors
    logic [31:0] vin [$];
    logic [31:0] vout [$];
    task automatic load(input string path, ref logic [31:0] q [$]);
        int fd, n;
        logic [31:0] w;
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        while ($fscanf(fd, "%h", w) == 1) q.push_back(w);
        $fclose(fd);
    endtask

    int seed = 1;
    initial begin
        string in_path, out_path;
        logic [31:0] st, d;
        int ii, oi, idle, cycles, last_out;
        logic cpu_rd_pend;
        bit   fast;
        fast = $test$plusargs("FAST");
        if (!$value$plusargs("IN=%s", in_path) || !$value$plusargs("OUT=%s", out_path))
            $fatal(1, "+IN=<mdec_in.hex> +OUT=<mdec_out.hex> needed");
        void'($value$plusargs("SEED=%d", seed));
        void'($urandom(seed));
        load(in_path, vin);
        load(out_path, vout);

        repeat (4) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        // Directed checks
        expect_status(32'h8004_0000, 32'hFFFF_FFFF, "after reset");
        bus_write(1, 32'h6000_0000);
        expect_status(32'h9004_0000, 32'hFFFF_FFFF, "requests enabled, idle");
        bus_write(0, 32'h3000_0003);                       // decode, 24-bit, 3 words
        expect_status(32'h2000_0002, 32'h2000_FFFF, "decode owed 3 words");
        repeat (3) bus_write(0, 32'hFE00_FE00);
        repeat (20) @(negedge clk);
        expect_status(32'h8000_FFFF, 32'hE000_FFFF, "decode of padding done");
        if (out_rrdy) fail("a decode of padding gave output");
        bus_write(0, 32'h2000_0064);                       // decode, 4-bit, 100 words
        repeat (5) bus_write(0, 32'h0000_1234);
        bus_write(1, 32'h8000_0000);                       // reset in the middle
        expect_status(32'h8004_0000, 32'hFFFF_FFFF, "reset in the middle of a command");
        bus_write(1, 32'h6000_0000);

        // The vectors
        ii = 0; oi = 0; cycles = 0; last_out = 0; cpu_rd_pend = 0;
        while (oi < vout.size() || ii < vin.size()) begin
            @(negedge clk);
            cycles++;
            in_wr = 0; out_rd = 0; sel = 0; we = 0; re = 0;
            if (cpu_rd_pend) begin                         // the MDEC0 read of last clock
                cpu_rd_pend = 0;
                if (oi >= vout.size()) fail("output beyond the expected words");
                else if (rdat !== vout[oi])
                    fail($sformatf("word %0d (MDEC0): %h, expected %h", oi, rdat, vout[oi]));
                oi++;
                last_out = cycles;
                continue;
            end
            if (fast) begin
                if (ii < vin.size() && in_wrdy) begin in_wr = 1; in_wdat = vin[ii]; ii++; end
                if (out_rrdy) begin
                    out_rd = 1;
                    if (oi >= vout.size()) fail("output beyond the expected words");
                    else if (out_rdat !== vout[oi])
                        fail($sformatf("word %0d (DMA1): %h, expected %h", oi, out_rdat, vout[oi]));
                    oi++;
                    last_out = cycles;
                end
            end else
            case ($urandom_range(9))
                0, 1, 2, 3: if (ii < vin.size() && in_wrdy) begin    // DMA0
                    in_wr = 1; in_wdat = vin[ii]; ii++;
                end
                4: if (ii < vin.size() && in_wrdy) begin             // MDEC0 write
                    sel = 1; we = 1; adr = 0; wdat = vin[ii]; ii++;
                end
                5, 6, 7: if (out_rrdy) begin                         // DMA1
                    out_rd = 1;
                    if (oi >= vout.size()) fail("output beyond the expected words");
                    else if (out_rdat !== vout[oi])
                        fail($sformatf("word %0d (DMA1): %h, expected %h", oi, out_rdat, vout[oi]));
                    oi++;
                    last_out = cycles;
                end
                8: if (out_rrdy) begin                               // MDEC0 read
                    sel = 1; re = 1; adr = 0; cpu_rd_pend = 1;
                end
                default: begin                                       // status
                    logic empty_now, full_now;
                    empty_now = !out_rrdy; full_now = !in_wrdy;
                    sel = 1; re = 1; adr = 1;
                    @(negedge clk);
                    sel = 0; re = 0;
                    if (rdat[31] != empty_now || rdat[30] != full_now || rdat[18:16] > 3'd5)
                        fail($sformatf("status %h with output %s and input %s", rdat,
                                       empty_now ? "empty" : "not empty", full_now ? "full" : "not full"));
                end
            endcase
            if (cycles - last_out > 200000) begin
                fail($sformatf("no output for 200000 clocks at word %0d of %0d (input %0d of %0d)",
                               oi, vout.size(), ii, vin.size()));
                break;
            end
        end
        @(negedge clk);
        in_wr = 0; out_rd = 0; sel = 0; we = 0; re = 0;
        repeat (2000) @(negedge clk);
        if (out_rrdy) fail("output beyond the expected words");
        expect_status(32'h8000_FFFF, 32'hE000_FFFF, "idle at the end");

        if (errors != 0) $fatal(1, "FAIL: ps1_mdec_tb: %0d errors", errors);
        if (fast) $display("PASS: ps1_mdec_tb at full speed: %0d words in, %0d out, %0d clocks",
                           vin.size(), vout.size(), cycles);
        else      $display("PASS: ps1_mdec_tb seed %0d: %0d words in, %0d out, %0d clocks",
                           seed, vin.size(), vout.size(), cycles);
        $finish;
    end
endmodule : ps1_mdec_tb
`default_nettype wire
