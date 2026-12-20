//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_pick.sv
//  Module:      ss_vdp1_pick
//  Description:
//      Which of W dots each of N drawn dots takes (Saturn Gate 6 step 4, doc/SS_GATE6.md; VDP1
//      manual figure 6.5), for the dots of a sprite's row and for its rows.
//
//        N <= W   dot i takes floor((2i + 1) W / 2N)
//        N >  W   dot i takes i (W - 1) / (N - 1), to the nearest, ties towards 0
//
//      Both are kept as a whole part and a remainder that gain the same amount each dot, so only
//      N <= W needs a division, W / N once, 9 clocks. i_back gives the same choice from the last
//      dot to the first: the rounding is then upwards, hence the other start.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_pick
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Take W, N and the direction
    input  wire  [8:0]    i_w,                  // W, at least 1
    input  wire  [11:0]   i_last,               // N - 1
    input  wire           i_back,               // From the last dot to the first
    output logic          o_busy,
    input  wire           i_first,              // To dot 0 (while !o_busy)
    input  wire           i_next,               // To the next dot
    output logic [8:0]    o_dot                 // Of 0 to W - 1
);
    logic        r_run, r_end;
    logic [3:0]  r_cnt;
    logic [8:0]  r_q;                           // W going out, the quotient coming in
    logic [8:0]  r_r;                           // remainder, under N
    logic [8:0]  r_n;                           // N where it divides
    logic        r_back;
    logic [8:0]  r_w;

    logic [8:0]  r_qs, r_u0, r_u, r_base;       // whole part: a dot's gain, start, now
    logic [12:0] r_rs, r_e0, r_e, r_mod;        // remainder, likewise; its limit

    wire  [9:0]  w_try  = {r_r, r_q[8]};
    wire         w_fits = (w_try >= {1'b0, r_n});
    wire  [12:0] w_rem0 = {4'd0, r_r} + (r_q[0] ? {4'd0, r_n} : 13'd0);
    wire  [12:0] w_2n   = {3'd0, r_n, 1'b0};

    wire  [13:0] w_sum  = {1'b0, r_e} + {1'b0, r_rs};
    wire         w_over = (w_sum >= {1'b0, r_mod});

    assign o_busy = r_run || r_end;
    assign o_dot  = r_back ? r_base - r_u : r_u;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_run <= 1'b0; r_end <= 1'b0; r_cnt <= '0; r_q <= '0; r_r <= '0; r_n <= '0;
            r_back <= 1'b0; r_w <= '0; r_qs <= '0; r_u0 <= '0; r_u <= '0; r_base <= '0;
            r_rs <= '0; r_e0 <= '0; r_e <= '0; r_mod <= '0;
        end else begin
            if (i_start) begin
                r_back <= i_back;
                r_w    <= i_w;
                r_q    <= i_w;
                r_r    <= '0;
                r_n    <= i_last[8:0] + 9'd1;
                r_cnt  <= 4'd8;
                r_end  <= 1'b0;
                r_run  <= (i_last < {3'd0, i_w});
                // N > W
                r_qs   <= '0;
                r_rs   <= {3'd0, i_w - 9'd1, 1'b0};
                r_mod  <= {i_last, 1'b0};
                r_u0   <= '0;
                r_e0   <= {1'b0, i_last} - {12'd0, !i_back};
                r_base <= i_w - 9'd1;
            end else if (r_run) begin
                r_r   <= w_fits ? 9'(w_try - {1'b0, r_n}) : w_try[8:0];
                r_q   <= {r_q[7:0], w_fits};
                r_cnt <= r_cnt - 4'd1;
                if (r_cnt == 4'd0) begin
                    r_run <= 1'b0;
                    r_end <= 1'b1;
                end
            end else if (r_end) begin
                r_end  <= 1'b0;
                r_qs   <= r_q;
                r_rs   <= {3'd0, r_r, 1'b0};
                r_mod  <= w_2n;
                r_base <= r_w;
                if (!r_back) begin
                    r_u0 <= {1'b0, r_q[8:1]};
                    r_e0 <= w_rem0;
                end else if (w_rem0 != '0) begin
                    r_u0 <= {1'b0, r_q[8:1]} + 9'd1;
                    r_e0 <= w_rem0 - 13'd1;
                end else begin
                    r_u0 <= {1'b0, r_q[8:1]};
                    r_e0 <= w_2n - 13'd1;
                end
            end
            if (i_first) begin
                r_u <= r_u0;
                r_e <= r_e0;
            end else if (i_next) begin
                r_u <= r_u + r_qs + {8'd0, w_over};
                r_e <= 13'(w_over ? w_sum - {1'b0, r_mod} : w_sum);
            end
        end
    end
endmodule
`default_nettype wire
