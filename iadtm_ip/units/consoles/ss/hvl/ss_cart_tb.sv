//---------------------------------------------------------------------------------------
//  Copyright (c) 2027 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_cart_tb.sv
//  Module:      ss_cart_tb
//  Description:
//      ss_cart with a memory that answers after 1-6 clocks (doc/SS_GATE12.md), for each of the
//      three slots (none, 8 Mbit, 32 Mbit) and 30,000 random cycles each:
//        cart_bus    reads and writes of every size near the RAM's, the ID's and the start-up
//                    address, and anywhere in CS0, CS1 and the dummy space, against a model that
//                    decodes whole addresses; one ready for each request
//        cart_mem    a memory cycle only for the cartridge's RAM, and only while it is open
//        cart_reset  the RAM is closed after a reset
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none
module ss_cart_tb;
    `include "ss_defs.svh"
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = !clk;
    logic [1:0]  kind = '0;
    logic        req = 1'b0, we = 1'b0, ready, m_req, m_we, m_ready = 1'b0;
    logic [4:0]  rgn = '0, m_rgn;
    logic [24:0] ofs = '0;
    logic [3:0]  be = '0, m_be;
    logic [31:0] wdat = '0, rdat, m_wdat, m_rdat = '0;
    logic [19:0] m_ofs;
    ss_cart dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_kind(kind), .i_req(req), .i_rgn(rgn), .i_ofs(ofs), .i_we(we),
        .i_be(be), .i_wdat(wdat), .o_ready(ready), .o_rdat(rdat), .o_m_req(m_req), .o_m_rgn(m_rgn),
        .o_m_ofs(m_ofs), .o_m_we(m_we), .o_m_be(m_be), .o_m_wdat(m_wdat), .i_m_ready(m_ready), .i_m_rdat(m_rdat));

    int errors = 0, checks = 0;
    task automatic check(input string n, input logic [31:0] got, input logic [31:0] want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 20) $display("FAIL %s: cartridge %0d, region %0d offset %h: got %h, want %h at %0t", n, kind, rgn, ofs, got, want, $time);
        end
    endtask

    // The memory: 4 MB of longwords, by region and offset
    logic [31:0] mem [1 << 20];
    int          n_mem = 0;
    initial forever begin
        @(posedge clk);
        m_ready <= 1'b0;
        if (m_req && !m_ready) begin
            automatic logic [19:0] a = {2'(m_rgn - SS_RGN_CART), m_ofs[19:2]};
            repeat ($urandom_range(0, 5)) @(posedge clk);
            check("cart_mem (region)", 32'(m_rgn inside {[SS_RGN_CART:SS_RGN_CART + 5'd3]}), 1);
            n_mem++;
            for (int b = 0; b < 4; b++) if (m_we && m_be[b]) mem[a][8 * b +: 8] <= m_wdat[8 * b +: 8];
            m_rdat  <= mem[a];
            m_ready <= 1'b1;
            @(posedge clk);
            m_ready <= 1'b0;
        end
    end

    int readies = 0, n_req = 0;
    always @(posedge clk) if (ready) readies++;

    // The model, on the Saturn's addresses (cache-through, without H'2000_0000)
    logic [7:0] ram [int];
    bit         open = 0;
    function automatic bit in_ram(input logic [26:0] a);
        if (kind == 2'd1) return (a >= 27'h240_0000 && a <= 27'h247_FFFF) || (a >= 27'h260_0000 && a <= 27'h267_FFFF);
        return kind == 2'd2 && a >= 27'h240_0000 && a <= 27'h27F_FFFF;
    endfunction
    task automatic cycle(input logic [26:0] a, input logic w, input logic [3:0] e, input logic [31:0] d);
        automatic int was_mem;
        automatic logic [31:0] q, want = '1;
        automatic bit hit = in_ram(a) && open;
        was_mem = n_mem; n_req++;
        req <= 1'b1; we <= w; be <= e; wdat <= d;
        if (a < 27'h400_0000)      begin rgn <= SS_RGN_CS0;   ofs <= 25'(a - 27'h200_0000); end
        else if (a < 27'h500_0000) begin rgn <= SS_RGN_CS1;   ofs <= 25'(a - 27'h400_0000); end
        else                       begin rgn <= SS_RGN_DUMMY; ofs <= 25'(a - 27'h500_0000); end
        do @(posedge clk); while (!ready);
        q = rdat;
        if ($urandom_range(0, 1) == 1) begin   // else the next request comes on the next clock
            req <= 1'b0;
            repeat ($urandom_range(1, 3)) @(posedge clk);
            check("cart_bus (readies)", 32'(readies), 32'(n_req));
        end
        check("cart_mem", 32'(n_mem - was_mem), 32'(hit));
        if (!w) begin
            for (int b = 0; b < 4; b++) begin
                automatic int at = int'(a) + 3 - b;
                if (hit) want[8 * b +: 8] = ram.exists(at) ? ram[at] : 8'h00;
            end
            if (a == 27'h4FF_FFFC && kind != 2'd0) want[7:0] = kind == 2'd1 ? 8'h5A : 8'h5C;
            check("cart_bus", q, want);
        end else if (hit) begin
            for (int b = 0; b < 4; b++) if (e[b]) ram[int'(a) + 3 - b] = d[8 * b +: 8];
        end else if (a == 27'h57E_FFFC && e[1:0] == 2'b11 && kind != 2'd0) open = d[15:0] == 16'd1;
    endtask

    localparam logic [26:0] NEAR [15] = '{27'h47F_FFE0, 27'h4BF_FFE0, 27'h53E_FFE0, 27'h240_0000, 27'h247_FFE0, 27'h248_0000, 27'h250_0000, 27'h260_0000,
        27'h267_FFE0, 27'h268_0000, 27'h27F_FFE0, 27'h280_0000, 27'h23F_FFE0, 27'h4FF_FFE0, 27'h57E_FFE0};
    initial begin
        for (int k = 0; k < 3; k++) begin
            kind = 2'(k); rst_n = 1'b0; open = 0; ram.delete();
            for (int i = 0; i < 1 << 20; i++) mem[i] = '0;
            repeat (4) @(posedge clk);
            rst_n <= 1'b1;
            for (int n = 0; n < 30000; n++) begin
                automatic logic [26:0] a;
                automatic logic [31:0] d = $urandom;
                automatic logic        w = $urandom_range(0, 1) == 1;
                automatic logic [3:0]  e = 4'($urandom_range(1, 15));
                case ($urandom_range(0, 9))
                    0:       a = 27'h200_0000 + 27'($urandom_range(0, 32'h37F_FFFF));      // anywhere
                    1:       begin a = 27'h57E_FFFC; w = 1'b1; e = 4'b0011; d = $urandom_range(0, 9) == 0 ? d : 32'd1; end
                    2:       begin a = 27'h57E_FFFC; w = $urandom_range(0, 3) == 0; d = 32'd1; end
                    default: a = NEAR[$urandom_range(0, 14)] + 27'($urandom_range(0, 31));
                endcase
                cycle({a[26:2], 2'b00}, w, e, d);
                if (n == 20000) begin           // the console's reset
                    cycle(27'h57E_FFFC, 1'b1, 4'b0011, 32'd1);
                    cycle(27'h240_0000, 1'b1, 4'b1111, 32'h0BAD_CAFE);
                    rst_n <= 1'b0; open = 0;
                    repeat (4) @(posedge clk);
                    rst_n <= 1'b1;
                    cycle(27'h240_0000, 1'b0, 4'b1111, '0);
                    cycle(27'h57E_FFFC, 1'b1, 4'b0011, 32'd1);
                    cycle(27'h240_0000, 1'b0, 4'b1111, '0);
                end
            end
        end
        $display("ss_cart_tb: %0d checks, %0d failures", checks, errors);
        if (errors != 0) $fatal(1, "ss_cart_tb: FAIL");
        $display("ss_cart_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
