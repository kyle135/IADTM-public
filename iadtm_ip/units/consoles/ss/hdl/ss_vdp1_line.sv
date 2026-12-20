//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_line.sv
//  Module:      ss_vdp1_line
//  Description:
//      VDP1's line stepper (Saturn Gate 6 step 3, doc/SS_GATE6.md): the dots from P to Q in
//      drawing order, at most one a clock.
//
//      With n the longer of the two distances, dot i is i/n of the way on each axis, to the
//      nearest dot, ties towards P. Each axis keeps an error that starts at n - 1, gains twice
//      its distance a dot, and moves the axis when it reaches 2n. i_fill puts a dot before each
//      diagonal step, closing its hole (VDP1 manual figure 1.6): at (x', y) if x and y move
//      the same way, at (x, y') if not. Polygons and sprites have it, lines do not (figure 6.9).
//
//      Pre-clipping (figure 6.6): with i_pclp = 0 a horizontal or vertical line that starts
//      outside the system clipping area and ends in it is drawn from Q (o_turned), which shows once its dots differ.
//
//      Dots that cannot be seen are not all sent: a line wholly on one side of the system
//      clipping area has none, and a line ends once it has left the area for good.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_line
(   input  wire                 i_clk,          // Fabric clock
    input  wire                 i_rst_n,        // Active-low synchronous reset
    input  wire                 i_start,        // Draw P to Q (one clock, while !o_busy)
    input  wire                 i_abort,        // Stop
    input  wire                 i_fill,         // With the dots that close holes
    input  wire                 i_pclp,         // CMDPMOD's Pclp: 1 no pre-clipping
    input  wire  signed [12:0]  i_px,
    input  wire  signed [12:0]  i_py,
    input  wire  signed [12:0]  i_qx,
    input  wire  signed [12:0]  i_qy,
    input  wire  [9:0]          i_sys_x,        // System clipping
    input  wire  [8:0]          i_sys_y,
    output logic                o_busy,
    // The line is known (one clock, before its first dot): what is needed to pick its colours
    output logic                o_known,
    output logic [11:0]         o_len,          // dots i = 0 to o_len
    output logic                o_turned,       // drawn from Q
    // Dots
    output logic                o_valid,
    input  wire                 i_ready,
    output logic                o_first,        // dot 0
    output logic                o_new,          // the first dot with this i (a filler has the
                                                // i of the dot after it)
    output logic signed [12:0]  o_x,
    output logic signed [12:0]  o_y
);
    typedef enum logic [2:0] { S_IDLE, S_TURN, S_DIST, S_LONG, S_DOT, S_FILL } state_t;
    state_t             r_st;
    logic               r_fill, r_pclp, r_turned, r_first, r_new;
    logic signed [12:0] r_x, r_y, r_qx, r_qy;
    logic               r_nx, r_ny;             // the axis goes down
    logic [11:0]        r_dx, r_dy;             // distances
    logic [11:0]        r_n, r_left;
    logic [12:0]        r_ex, r_ey;             // errors, under 2n

    wire signed [12:0] w_sx = $signed({3'b000, i_sys_x});
    wire signed [12:0] w_sy = $signed({4'b0000, i_sys_y});
    wire w_pl = r_x[12],  w_pr = r_x > w_sx,  w_pt = r_y[12],  w_pb = r_y > w_sy;
    wire w_ql = r_qx[12], w_qr = r_qx > w_sx, w_qt = r_qy[12], w_qb = r_qy > w_sy;
    wire w_turn = !r_pclp && (r_x == r_qx || r_y == r_qy) &&
                  (w_pl || w_pr || w_pt || w_pb) && !(w_ql || w_qr || w_qt || w_qb);
    wire w_none = (w_pl && w_ql) || (w_pr && w_qr) || (w_pt && w_qt) || (w_pb && w_qb);

    wire signed [13:0] w_ddx = {r_qx[12], r_qx} - {r_x[12], r_x};
    wire signed [13:0] w_ddy = {r_qy[12], r_qy} - {r_y[12], r_y};
    wire [11:0] w_long = (r_dx > r_dy) ? r_dx : r_dy;

    // the next dot
    wire [13:0] w_2n  = {1'b0, r_n, 1'b0};
    wire [13:0] w_ax  = {1'b0, r_ex} + {1'b0, r_dx, 1'b0};
    wire [13:0] w_ay  = {1'b0, r_ey} + {1'b0, r_dy, 1'b0};
    wire        w_mx  = (w_ax >= w_2n);
    wire        w_my  = (w_ay >= w_2n);
    wire signed [12:0] w_xn = r_nx ? r_x - 13'sd1 : r_x + 13'sd1;
    wire signed [12:0] w_yn = r_ny ? r_y - 13'sd1 : r_y + 13'sd1;

    // gone for good
    wire w_gone = (w_pl && (r_nx || r_dx == '0)) || (w_pr && (!r_nx || r_dx == '0)) ||
                  (w_pt && (r_ny || r_dy == '0)) || (w_pb && (!r_ny || r_dy == '0));

    assign o_known  = (r_st == S_LONG) && !i_abort;
    assign o_len    = w_long;
    assign o_turned = r_turned;
    assign o_first  = r_first;
    assign o_new    = r_new || r_st == S_FILL;
    assign o_busy  = (r_st != S_IDLE);
    assign o_valid = (r_st == S_DOT) || (r_st == S_FILL);
    assign o_x     = (r_st == S_FILL && r_nx == r_ny) ? w_xn : r_x;
    assign o_y     = (r_st == S_FILL && r_nx != r_ny) ? w_yn : r_y;

    wire w_diag = r_fill && w_mx && w_my;
    wire w_last = (r_left == 12'd0) || w_gone;
    wire w_step = i_ready && ((r_st == S_DOT && !w_last && !w_diag) || r_st == S_FILL);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_fill <= 1'b0; r_pclp <= 1'b0;
            r_turned <= 1'b0; r_first <= 1'b0; r_new <= 1'b0;
            r_x <= '0; r_y <= '0; r_qx <= '0; r_qy <= '0; r_nx <= 1'b0; r_ny <= 1'b0;
            r_dx <= '0; r_dy <= '0; r_n <= '0; r_left <= '0; r_ex <= '0; r_ey <= '0;
        end else begin
            unique case (r_st)
                S_IDLE: if (i_start) begin
                    r_x <= i_px; r_y <= i_py; r_qx <= i_qx; r_qy <= i_qy;
                    r_fill <= i_fill; r_pclp <= i_pclp;
                    r_st <= S_TURN;
                end
                S_TURN: begin
                    if (w_turn) begin
                        r_x <= r_qx; r_y <= r_qy; r_qx <= r_x; r_qy <= r_y;
                    end
                    r_turned <= w_turn;
                    r_st <= w_none ? S_IDLE : S_DIST;
                end
                S_DIST: begin
                    r_nx <= w_ddx[13];
                    r_ny <= w_ddy[13];
                    r_dx <= w_ddx[13] ? 12'(-w_ddx) : w_ddx[11:0];
                    r_dy <= w_ddy[13] ? 12'(-w_ddy) : w_ddy[11:0];
                    r_st <= S_LONG;
                end
                S_LONG: begin
                    r_n    <= w_long;
                    r_left <= w_long;
                    r_ex   <= {1'b0, w_long} - 13'd1;
                    r_ey   <= {1'b0, w_long} - 13'd1;
                    r_first <= 1'b1;
                    r_new  <= 1'b1;
                    r_st   <= S_DOT;
                end
                S_DOT: if (i_ready) begin
                    if (w_last)      r_st <= S_IDLE;
                    else if (w_diag) begin
                        r_st    <= S_FILL;
                        r_first <= 1'b0;
                    end
                end
                S_FILL: if (i_ready) r_st <= S_DOT;
                default: r_st <= S_IDLE;
            endcase
            if (w_step) begin
                r_first <= 1'b0;
                r_new   <= (r_st == S_DOT);
                if (w_mx) r_x <= w_xn;
                if (w_my) r_y <= w_yn;
                r_ex   <= 13'(w_mx ? w_ax - w_2n : w_ax);
                r_ey   <= 13'(w_my ? w_ay - w_2n : w_ay);
                r_left <= r_left - 12'd1;
            end
            if (i_abort) r_st <= S_IDLE;
        end
    end
endmodule
`default_nettype wire
