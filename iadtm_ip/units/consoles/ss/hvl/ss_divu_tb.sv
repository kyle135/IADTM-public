//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_divu_tb.sv
//  Module:      ss_divu_tb
//  Description:
//      hit_sh2_divu alone (Saturn Gate 13): results and clocks, against a division in 128
//      bits. Divisors and quotients lie around 0, 2^31 and 2^32 in most cases, so that
//      both signs' overflow limits are met from either side. Each division's clocks are those
//      for which an access waits: 39 (HM 10.3), 6 when it overflows. A read right after a write waits 1. i_ce comes irregularly.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_divu_tb;
    localparam int N = 200_000;
    logic clk = 0, ce = 1, rst_n = 0, req = 0, we = 0;
    logic [8:0]  adr = 9'h100;
    logic [31:0] wdat = 0, rdat;
    wire         ready, irq;
    wire  [6:0]  vec;
    int          errors = 0, checks = 0, ovfs = 0, limits = 0;
    always #5 clk = ~clk;
    always @(negedge clk) ce = $urandom_range(3) != 0;

    hit_sh2_divu dut (.i_clk(clk), .i_ce(ce), .i_rst_n(rst_n), .i_pb_req(req), .i_pb_adr(adr),
        .i_pb_we(we), .i_pb_be(4'hF), .i_pb_wdat(wdat), .o_pb_rdat(rdat), .o_pb_ready(ready),
        .o_req(irq), .o_vec(vec));

    // One access, right after the last one; waited: the enabled clocks for which ready was low
    task automatic access(input logic [4:0] a, input logic w, input logic [31:0] d,
                          output logic [31:0] q, output int waited);
        logic done;
        req = 1; adr = {4'b1000, a}; we = w; wdat = d; waited = 0; done = 0;
        while (!done) begin
            @(negedge clk); #1;
            done = ready && ce; q = rdat;
            if (ce && !ready) waited++;
            @(posedge clk);
        end
        #1 req = 0; we = 0;
    endtask

    function automatic void check(input string what, input logic [63:0] got, want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 20) $display("[FAIL] %s: %h, due %h", what, got, want);
        end
    endfunction

    function automatic logic [31:0] pick();
        unique case ($urandom_range(5))
            0: pick = $urandom;
            1: pick = $urandom_range(4);
            2: pick = -$urandom_range(4);
            3: pick = 32'h8000_0000 + $urandom_range(4) - 2;
            4: pick = $urandom >> $urandom_range(31);
            5: pick = -($urandom >> $urandom_range(31));
        endcase
    endfunction

    initial begin
        logic signed [127:0] n, d, q, r;
        logic [31:0] dv, hi, lo, x, qq;
        logic signed [63:0] n64;
        logic ie, over;
        int   w, kind;
        repeat (3) @(posedge clk);
        #1 rst_n = 1;
        for (int k = 0; k < N; k++) begin
            dv = pick(); ie = $urandom_range(1);
            d  = 128'(signed'(dv)); kind = $urandom_range(3);
            if (kind == 0) n64 = {pick(), pick()};
            else begin                                   // a quotient near a limit
                q = kind == 1 ? 128'sh7FFF_FFFF : kind == 2 ? -128'sh8000_0000 : 128'sh1_0000_0000;
                n64 = 64'((q + $urandom_range(3) - 1) * d + (d < 0 ? -d : d) * ($urandom_range(2) - 1)
                        + $urandom_range(2) - 1);
            end
            if ($urandom_range(3) == 0) n64 = 64'(signed'(n64[31:0]));
            n = 128'(n64);
            over = d == 0;
            if (!over) begin
                q = n / d; r = n % d;
                over = q > 128'sh7FFF_FFFF || q < -128'sh8000_0000;
                if (q == 128'sh7FFF_FFFF || q == 128'sh8000_0000 || q == -128'sh8000_0000
                    || q == -128'sh8000_0001) limits++;
            end
            ovfs += int'(over);
            access(5'h00, 1, dv, x, w);
            access(5'h08, 1, {30'h0, ie, 1'b0}, x, w);
            check("no wait for a write after a write", 64'(w), 0);
            if (k % 4 == 0) begin
                access(5'h00, 0, 0, x, w);
                check("a read right after a write", {32'(w), x}, {32'd1, dv});
                access(5'h08, 0, 0, x, w);
                check("the next read", 64'(w), 0);
            end
            if (n64 == 64'(signed'(n64[31:0])) && $urandom_range(1)) access(5'h04, 1, n64[31:0], x, w);
            else begin
                access(5'h10, 1, n64[63:32], x, w);
                access(5'h14, 1, n64[31:0], x, w);
            end
            access(5'h10, 0, 0, hi, w);
            check($sformatf("clocks of %h / %h", n64, dv), 64'(w), over ? 64'd6 : 64'd39);
            access(5'h14, 0, 0, lo, w);
            check("no wait after the end", 64'(w), 0);
            access(5'h08, 0, 0, x, w);
            check("DVCR", 64'(x), {62'h0, ie, over});
            check("the interrupt", 64'(irq), 64'(ie && over));
            if (!over) begin qq = q[31:0]; check($sformatf("%h / %h", n64, dv), {hi, lo}, {r[31:0], qq}); end
            else begin
                qq = ie ? n64[31:0] : (n64[63] ^ dv[31]) ? 32'h8000_0000 : 32'h7FFF_FFFF;
                check($sformatf("overflow %h / %h", n64, dv), {hi, lo}, {n64[63:32], qq});
            end
        end
        if (ovfs < N / 10 || limits < N / 20) check("enough cases at the limits", 64'(limits), 64'(N / 20));
        $display("%s: ss_divu_tb, %0d checks, %0d failed (%0d overflows, %0d quotients at a limit)",
                 errors == 0 ? "PASS" : "FAIL", checks, errors, ovfs, limits);
        if (errors != 0) $fatal(1);
        $finish;
    end
endmodule
`default_nettype wire
