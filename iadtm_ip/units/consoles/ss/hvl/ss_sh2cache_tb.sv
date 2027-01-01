//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_sh2cache_tb.sv
//  Module:      ss_sh2cache_tb
//  Description:
//      hit_sh2_cache's clocks (Saturn Gate 13); what it holds is cache.S's business (make
//      sh2_trace). Random reads, writes and purges of 32 lines that share 8 entries, one
//      right after another, on a bus that answers after 0-3 clocks, with i_ce irregular.
//      A model of the lines says what must hit or miss. A read that hits takes 1 clock (HM 8.4.1), a
//      purge 2 (HM 8.4.7) whether or not its line is there, and neither asks the bus; a
//      miss reads four longwords, the wanted one last; a write goes to the bus once.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_sh2cache_tb;
    localparam int N = 200_000;
    logic clk = 0, ce = 1, rst_n = 0, req = 0, we = 0, pb_req = 0;
    logic [31:0] adr = 0, wdat = 0, pb_wdat = 0;
    wire         ready, bus_req, bus_we, burst;
    wire  [31:0] rdat, bus_wdat;
    wire  [26:0] bus_adr;
    logic        bus_ready = 0;
    logic [31:0] mem [32][4];
    int          errors = 0, checks = 0, hits = 0, misses = 0, purges = 0, beats = 0;
    always #5 clk = ~clk;
    always @(negedge clk) begin ce = $urandom_range(3) != 0; bus_ready = bus_req && $urandom_range(3) == 0; end
    wire  [4:0]  bline = {bus_adr[11:10], bus_adr[6:4]};         // tag bits 11-10, entry bits 6-4

    hit_sh2_cache dut (.i_clk(clk), .i_ce(ce), .i_rst_n(rst_n), .i_req(req), .i_adr(adr), .i_we(we),
        .i_be(4'hF), .i_wdat(wdat), .i_ifetch(1'b0), .i_tas(1'b0), .i_ahead(1'b0), .o_ready(ready),
        .o_rdat(rdat), .o_ahead_hit(), .o_ahead_rdat(), .o_bus_req(bus_req), .o_bus_adr(bus_adr),
        .o_bus_we(bus_we), .o_bus_be(), .o_bus_wdat(bus_wdat), .o_bus_burst(burst), .o_bus_more(),
        .i_bus_ready(bus_ready), .i_bus_rdat(mem[bline][bus_adr[3:2]]), .i_pb_req(pb_req),
        .i_pb_adr(9'h090), .i_pb_we(pb_req), .i_pb_be(4'h2), .i_pb_wdat(pb_wdat), .o_pb_rdat());

    logic [26:0] last;
    always @(posedge clk) if (ce && bus_req && bus_ready) begin
        beats++; last = bus_adr;
        if (bus_we) mem[bline][bus_adr[3:2]] <= bus_wdat;
    end

    function automatic void check(input string what, input logic [31:0] got, want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 20) $display("[FAIL] %s: %h, due %h", what, got, want);
        end
    endfunction

    initial begin
        bit   held [32];
        logic done;
        logic [31:0] got;
        int   line, word, kind, clocks;
        foreach (mem[i, j]) mem[i][j] = $urandom;
        repeat (3) @(posedge clk);
        #1 rst_n = 1;
        pb_req = 1; pb_wdat = 32'h1100;                          // CP, CE
        do @(posedge clk); while (!ce);
        #1 pb_req = 0;
        for (int k = 0; k < N; k++) begin
            line = $urandom_range(31); word = $urandom_range(3); kind = $urandom_range(9);
            adr  = {20'h00030, line[4:3], 3'b0, line[2:0], word[1:0], 2'b00};
            we   = kind < 4; wdat = $urandom;
            // Entries 0-3 are never purged, so their four lines stay in the four ways. In the
            // others a fill may replace a line though the purged one's way is free.
            if (kind < 2) begin adr[6] = 1'b1; line[2] = 1'b1; adr[31:29] = 3'b010; end
            req = 1; clocks = 0; beats = 0; done = 0;
            while (!done) begin
                @(negedge clk); #1;
                done = ready && ce; got = rdat;
                clocks += int'(ce);
                @(posedge clk);
            end
            #1 req = 0;
            if (kind < 2) begin
                check("a purge's clocks", clocks, 2); check("a purge's bus cycles", beats, 0);
                held[line] = 0; purges++;
            end else if (kind < 4) check("a write's bus cycles", beats, 1);
            else begin
                check("read data", got, mem[line][word]);
                if (held[line] && (!line[2] || beats == 0)) begin check("a hit's clocks", clocks, 1); check("a hit's bus cycles", beats, 0); hits++; end
                else begin
                    check("a miss's bus cycles", beats, 4); check("the wanted longword last", 32'(last), adr);
                    misses++;
                end
                held[line] = 1;
            end
            if ($urandom_range(7) == 0) begin @(posedge clk); #1; end
        end
        if (hits < N / 10 || misses < N / 20) check("enough hits and misses", misses, N / 20);
        $display("%s: ss_sh2cache_tb, %0d checks, %0d failed (%0d hits, %0d misses, %0d purges)",
                 errors == 0 ? "PASS" : "FAIL", checks, errors, hits, misses, purges);
        if (errors != 0) $fatal(1);
        $finish;
    end
endmodule
`default_nettype wire
