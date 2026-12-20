//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_ramp.sv
//  Module:      ss_vdp1_ramp
//  Description:
//      A Gouraud colour (three 5-bit parts, RGB 5:5:5) stepped evenly from A to B in N steps
//      (Saturn Gate 6 step 5, doc/SS_GATE6.md; VDP1 manual 5.3, 6.3), for an edge or a line.
//
//        step i   each part a + (2 |b - a| i + N - 1) / 2N towards b, ties towards a (VERIFY B)
//
//      Kept as a whole part and a remainder that gain the same amount each step, so only
//      |b - a| / N needs a division, once: 5 clocks, the three parts together.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_ramp
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Take A, B and N
    input  wire  [14:0]   i_a,
    input  wire  [14:0]   i_b,
    input  wire  [11:0]   i_n,
    output logic          o_busy,
    input  wire           i_first,              // To step 0 (while !o_busy)
    input  wire           i_next,               // To the next step
    output logic [14:0]   o_v
);
    logic        r_run;
    logic [2:0]  r_cnt;
    logic [11:0] r_n;
    logic [2:0]  r_neg;
    logic [2:0][4:0]  r_d;                      // |b - a| going out, the quotient coming in
    logic [2:0][12:0] r_r;                      // remainder, under N
    logic [2:0][4:0]  r_a, r_v;
    logic [2:0][12:0] r_e;

    assign o_busy = r_run;
    assign o_v    = {r_v[2], r_v[1], r_v[0]};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_run <= 1'b0; r_cnt <= '0; r_n <= '0; r_neg <= '0;
            r_d <= '0; r_r <= '0; r_a <= '0; r_v <= '0; r_e <= '0;
        end else begin
            if (i_start) begin
                r_run <= 1'b1;
                r_cnt <= 3'd4;
                r_n   <= i_n;
                for (int c = 0; c < 3; c++) begin
                    logic [4:0] a, b;
                    a = i_a[5*c +: 5];
                    b = i_b[5*c +: 5];
                    r_a[c]   <= a;
                    r_neg[c] <= (b < a);
                    r_d[c]   <= (b < a) ? a - b : b - a;
                    r_r[c]   <= '0;
                end
            end else if (r_run) begin
                for (int c = 0; c < 3; c++) begin
                    logic [12:0] t;
                    t = {r_r[c][11:0], r_d[c][4]};
                    if (t >= {1'b0, r_n}) begin
                        r_r[c] <= t - {1'b0, r_n};
                        r_d[c] <= {r_d[c][3:0], 1'b1};
                    end else begin
                        r_r[c] <= t;
                        r_d[c] <= {r_d[c][3:0], 1'b0};
                    end
                end
                r_cnt <= r_cnt - 3'd1;
                if (r_cnt == 3'd0) r_run <= 1'b0;
            end
            for (int c = 0; c < 3; c++) begin
                logic [13:0] s;
                logic        over;
                s    = {1'b0, r_e[c]} + {r_r[c], 1'b0};
                over = (s >= {1'b0, r_n, 1'b0});
                if (i_first) begin
                    r_v[c] <= r_a[c];
                    r_e[c] <= {1'b0, r_n} - 13'd1;
                end else if (i_next) begin
                    r_v[c] <= r_neg[c] ? r_v[c] - r_d[c] - {4'd0, over}
                                       : r_v[c] + r_d[c] + {4'd0, over};
                    r_e[c] <= 13'(over ? s - {1'b0, r_n, 1'b0} : s);
                end
            end
        end
    end
endmodule
`default_nettype wire
