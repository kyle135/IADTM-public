//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_backup_tb.sv
//  Module:      ss_backup_tb
//  Description:
//      ss_backup against a model of 32 KB on the odd addresses (doc/SS_GATE9.md):
//        bk_bus     random reads and writes of every size on the C-bus, H'FF at the even
//                   addresses, one ready for each request
//        bk_board   the board's port sees the console's bytes in the file's order, and the
//                   console what the board wrote, while both are busy
//        bk_dirty   set by each write to an odd address only, kept over a clean in the same
//                   clock and over the console's reset
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none
module ss_backup_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = !clk;
    logic        req = 1'b0, we = 1'b0, ready, b_we = 1'b0, dirty, clean = 1'b0;
    logic [15:2] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;
    logic [13:0] b_adr = '0;
    logic [15:0] b_wdat = '0, b_rdat;
    ss_backup dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_ofs(ofs), .i_we(we), .i_be(be),
        .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat), .i_b_adr(b_adr), .i_b_we(b_we),
        .i_b_wdat(b_wdat), .o_b_rdat(b_rdat), .o_dirty(dirty), .i_clean(clean));

    logic [7:0] file [32768];                   // the saved file's bytes
    int errors = 0, checks = 0;
    task automatic check(input string n, input logic [31:0] got, input logic [31:0] want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 20) $display("FAIL %s: got %h, want %h at %0t", n, got, want, $time);
        end
    endtask

    int readies = 0;
    always @(posedge clk) if (ready) readies++;
    task automatic bus(input logic w, input logic [13:0] a, input logic [3:0] e, input logic [31:0] d,
                       output logic [31:0] q);
        automatic int was;
        @(posedge clk);
        was = readies;
        req <= 1'b1; we <= w; ofs <= a; be <= e; wdat <= d;
        do @(posedge clk); while (!ready);
        q = rdat;
        req <= 1'b0;
        if ($urandom_range(0, 1) == 1) @(posedge clk);
        @(posedge clk);
        check("bk_bus (readies)", 32'(readies - was), 32'd1);
    endtask
    task automatic board(input logic w, input logic [13:0] a, input logic [15:0] d, output logic [15:0] q);
        @(posedge clk); b_we <= w; b_adr <= a; b_wdat <= d;
        @(posedge clk); b_we <= 1'b0;
        @(posedge clk); q = b_rdat;
    endtask

    logic [31:0] q;
    logic [15:0] h;
    initial begin
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        for (int w = 0; w < 16384; w++) begin   // the card's file
            {file[2 * w], file[2 * w + 1]} = 16'($urandom);
            board(1'b1, 14'(w), {file[2 * w], file[2 * w + 1]}, h);
        end
        check("bk_dirty (the board's writes)", 32'(dirty), 0);
        for (int n = 0; n < 20000; n++) begin
            automatic logic [13:0] a = (n % 4 == 0) ? 14'($urandom_range(0, 15)) : 14'($urandom);
            automatic logic [3:0]  e = 4'($urandom_range(1, 15));
            automatic logic [31:0] d = $urandom;
            automatic logic        w = $urandom_range(0, 1) == 1;
            automatic logic        was = dirty;
            bus(w, a, e, d, q);
            if (w) begin
                if (e[2]) file[2 * a]     = d[23:16];
                if (e[0]) file[2 * a + 1] = d[7:0];
                check("bk_dirty", 32'(dirty), 32'(was || e[2] || e[0]));
            end else check("bk_bus", q, {8'hFF, file[2 * a], 8'hFF, file[2 * a + 1]});
            if (n % 7 == 0) begin @(posedge clk); clean <= 1'b1; @(posedge clk); clean <= 1'b0; @(posedge clk); check("bk_dirty (clean)", 32'(dirty), 0); end
            if (n % 3 == 0) begin
                a = 14'($urandom);
                board(1'b0, a, '0, h);
                check("bk_board", 32'(h), {16'd0, file[2 * a], file[2 * a + 1]});
            end
        end
        // both ports at once, on different words
        fork
            for (int n = 0; n < 3000; n++) begin
                automatic logic [13:0] a = 14'($urandom_range(0, 8191));
                automatic logic [31:0] d = $urandom;
                bus(1'b1, a, 4'b0101, d, q);
                {file[2 * a], file[2 * a + 1]} = {d[23:16], d[7:0]};
            end
            for (int n = 0; n < 3000; n++) begin
                automatic logic [13:0] a = 14'($urandom_range(8192, 16383));
                automatic logic [15:0] d = 16'($urandom);
                automatic logic [15:0] g;
                board(1'b1, a, d, g);
                {file[2 * a], file[2 * a + 1]} = d;
            end
        join
        for (int w = 0; w < 16384; w++) begin
            board(1'b0, 14'(w), '0, h);
            check("bk_board (all)", 32'(h), {16'd0, file[2 * w], file[2 * w + 1]});
        end
        // a clean in the clock of a write, and the reset
        @(posedge clk); clean <= 1'b1; @(posedge clk); clean <= 1'b0; @(posedge clk);
        @(posedge clk); req <= 1'b1; we <= 1'b1; ofs <= '0; be <= 4'b0001; wdat <= 32'h5A; clean <= 1'b1;
        @(posedge clk); clean <= 1'b0;
        do @(posedge clk); while (!ready);
        req <= 1'b0; we <= 1'b0;
        file[1] = 8'h5A;
        @(posedge clk);
        check("bk_dirty (with a clean)", 32'(dirty), 1);
        rst_n <= 1'b0; repeat (4) @(posedge clk); rst_n <= 1'b1; @(posedge clk);
        check("bk_dirty (after a reset)", 32'(dirty), 1);
        bus(1'b0, '0, 4'b1111, '0, q);
        check("bk_bus (after a reset)", q, {8'hFF, file[0], 8'hFF, 8'h5A});
        $display("ss_backup_tb: %0d checks, %0d failures", checks, errors);
        if (errors != 0) $fatal(1, "ss_backup_tb: FAIL");
        $display("ss_backup_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
