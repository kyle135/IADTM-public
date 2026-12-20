//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_draw.sv
//  Module:      ss_vdp1_draw
//  Description:
//      VDP1's drawing commands (Saturn Gate 6 step 3, doc/SS_GATE6.md; VDP1 manual 1.2, 7.4-7.6).
//
//        polygon (4)    lines from edge A-D to edge B-C, n + 1 of them with n the longer edge,
//                       both edges stepped evenly (as ss_vdp1_line steps its axes), each line with
//                       the dots that close holes
//        polyline (5)   the lines A-B, B-C, C-D, D-A
//        line (6)       the line A-B
//
//      Every corner has the local coordinates added. One colour, CMDCOLR; sprites (0, 1, 2) draw
//      nothing until step 4, and colour calculation and MSB on do nothing until step 5.
//
//      i_go with the table, held until o_done (one clock), when the last dot has been handed to
//      the memory port. i_abort: drop the rest, o_done within 2 clocks.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_draw
(   input  wire                 i_clk,          // Fabric clock
    input  wire                 i_rst_n,        // Active-low synchronous reset
    input  wire                 i_go,           // Draw i_table, until o_done
    input  wire                 i_abort,
    output logic                o_done,
    input  wire  [255:0]        i_table,        // The command table, its first word on top
    input  wire                 i_buf,          // Framebuffer
    input  wire  [2:0]          i_tvm,          // TVMR's TVM
    input  wire                 i_die,          // FBCR's DIE, DIL, of this frame
    input  wire                 i_dil,
    input  wire  [9:0]          i_sys_x,        // System clipping
    input  wire  [8:0]          i_sys_y,
    input  wire  [9:0]          i_usr_x1,       // User clipping
    input  wire  [8:0]          i_usr_y1,
    input  wire  [9:0]          i_usr_x3,
    input  wire  [8:0]          i_usr_y3,
    input  wire  [10:0]         i_loc_x,        // Local coordinates, signed
    input  wire  [10:0]         i_loc_y,
    // Memory port client (ss_vdp1_mem)
    output logic                o_req,
    output logic [19:3]         o_adr,
    output logic [63:0]         o_wdat,
    output logic [7:0]          o_wstrb,
    input  wire                 i_gnt
);
    // the table: words 0 CTRL, 2 PMOD, 3 COLR, 6-13 XA YA XB YB XC YC XD YD
    wire  [3:0]  w_comm = i_table[243:240];
    wire  [15:0] w_pmod = i_table[223:208];
    wire  [15:0] w_colr = i_table[207:192];
    wire         w_quad = (w_comm == 4'd4);
    wire         w_poly = (w_comm == 4'd5);
    wire         w_mine = w_quad || w_poly || w_comm == 4'd6;

    typedef enum logic [2:0] { S_IDLE, S_CORNER, S_EDGE, S_ERR, S_LINE, S_NEXT, S_FLUSH, S_DONE } state_t;
    state_t             r_st;
    logic [1:0]         r_k;                    // corner, edge axis or side
    logic signed [11:0] r_vx [4], r_vy [4];     // A, B, C, D

    // corner k, on the screen
    wire [31:0] w_cor = i_table[(3 - 32'(r_k)) * 32 + 32 +: 32];
    wire signed [11:0] w_vx = $signed({w_cor[26], w_cor[26:16]}) + $signed({i_loc_x[10], i_loc_x});
    wire signed [11:0] w_vy = $signed({w_cor[10], w_cor[10:0]}) + $signed({i_loc_y[10], i_loc_y});

    // The edges A-D (axes 0 x, 1 y) and B-C (2 x, 3 y), from where r_pos starts
    logic signed [11:0] r_pos [4];
    logic [3:0]         r_neg;
    logic [11:0]        r_d [4];
    logic [12:0]        r_e [4];
    logic [11:0]        r_n, r_left;

    logic signed [11:0] w_from, w_to;
    always_comb begin
        unique case (r_k)
            2'd0:    begin w_from = r_vx[0]; w_to = r_vx[3]; end
            2'd1:    begin w_from = r_vy[0]; w_to = r_vy[3]; end
            2'd2:    begin w_from = r_vx[1]; w_to = r_vx[2]; end
            default: begin w_from = r_vy[1]; w_to = r_vy[2]; end
        endcase
    end
    wire signed [12:0] w_dd = {w_to[11], w_to} - {w_from[11], w_from};
    wire [11:0]        w_da = w_dd[12] ? 12'(-w_dd) : w_dd[11:0];

    wire [1:0] w_k1 = r_k + 2'd1;
    logic w_lbusy, w_dv, w_dr, w_empty;
    logic signed [11:0] w_dx, w_dy;
    wire  w_lstart = (r_st == S_LINE) && !w_lbusy;

    ss_vdp1_line u_line
    (   .i_clk   ( i_clk       ),
        .i_rst_n ( i_rst_n     ),
        .i_start ( w_lstart    ),
        .i_abort ( i_abort     ),
        .i_fill  ( w_quad      ),
        .i_pclp  ( w_pmod[11]  ),
        .i_px    ( w_quad ? r_pos[0] : r_vx[r_k]  ),
        .i_py    ( w_quad ? r_pos[1] : r_vy[r_k]  ),
        .i_qx    ( w_quad ? r_pos[2] : r_vx[w_k1] ),
        .i_qy    ( w_quad ? r_pos[3] : r_vy[w_k1] ),
        .i_sys_x ( i_sys_x     ),
        .i_sys_y ( i_sys_y     ),
        .o_busy  ( w_lbusy     ),
        .o_valid ( w_dv        ),
        .i_ready ( w_dr        ),
        .o_x     ( w_dx        ),
        .o_y     ( w_dy        ));

    ss_vdp1_plot u_plot
    (   .i_clk    ( i_clk    ),
        .i_rst_n  ( i_rst_n  ),
        .i_abort  ( i_abort  ),
        .i_flush  ( r_st == S_FLUSH && !w_lbusy ),
        .o_empty  ( w_empty  ),
        .i_buf    ( i_buf    ),
        .i_tvm    ( i_tvm    ),
        .i_die    ( i_die    ),
        .i_dil    ( i_dil    ),
        .i_clip   ( w_pmod[10] ),
        .i_cmod   ( w_pmod[9]  ),
        .i_mesh   ( w_pmod[8]  ),
        .i_sys_x  ( i_sys_x  ),
        .i_sys_y  ( i_sys_y  ),
        .i_usr_x1 ( i_usr_x1 ),
        .i_usr_y1 ( i_usr_y1 ),
        .i_usr_x3 ( i_usr_x3 ),
        .i_usr_y3 ( i_usr_y3 ),
        .i_valid  ( w_dv     ),
        .o_ready  ( w_dr     ),
        .i_x      ( w_dx     ),
        .i_y      ( w_dy     ),
        .i_color  ( w_colr   ),
        .o_req    ( o_req    ),
        .o_adr    ( o_adr    ),
        .o_wdat   ( o_wdat   ),
        .o_wstrb  ( o_wstrb  ),
        .i_gnt    ( i_gnt    ));

    assign o_done = (r_st == S_DONE);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_k <= '0; r_neg <= '0; r_n <= '0; r_left <= '0;
            for (int a = 0; a < 4; a++) begin
                r_vx[a] <= '0; r_vy[a] <= '0; r_pos[a] <= '0; r_d[a] <= '0; r_e[a] <= '0;
            end
        end else begin
            unique case (r_st)
                S_IDLE: begin
                    r_k <= 2'd0;
                    r_n <= '0;
                    if (i_go) r_st <= w_mine ? S_CORNER : S_DONE;
                end
                S_CORNER: begin
                    r_vx[r_k] <= w_vx;
                    r_vy[r_k] <= w_vy;
                    r_k       <= w_k1;
                    r_left    <= w_poly ? 12'd3 : 12'd0;        // lines after the first
                    if (r_k == 2'd3) r_st <= w_quad ? S_EDGE : S_LINE;
                end
                S_EDGE: begin
                    r_pos[r_k] <= w_from;
                    r_neg[r_k] <= w_dd[12];
                    r_d[r_k]   <= w_da;
                    if (w_da > r_n) r_n <= w_da;
                    r_k <= w_k1;
                    if (r_k == 2'd3) r_st <= S_ERR;
                end
                S_ERR: begin
                    for (int a = 0; a < 4; a++) r_e[a] <= {1'b0, r_n} - 13'd1;
                    r_left <= r_n;
                    r_st   <= S_LINE;
                end
                S_LINE: if (!w_lbusy) r_st <= (r_left == 12'd0) ? S_FLUSH : S_NEXT;
                S_NEXT: begin                                   // the next line's ends
                    for (int a = 0; a < 4; a++) begin
                        logic [13:0] v;
                        v = {1'b0, r_e[a]} + {1'b0, r_d[a], 1'b0};
                        if (v >= {1'b0, r_n, 1'b0}) begin
                            v = v - {1'b0, r_n, 1'b0};
                            if (w_quad) r_pos[a] <= r_neg[a] ? r_pos[a] - 12'sd1 : r_pos[a] + 12'sd1;
                        end
                        r_e[a] <= 13'(v);
                    end
                    r_k    <= w_k1;
                    r_left <= r_left - 12'd1;
                    r_st   <= S_LINE;
                end
                S_FLUSH: if (!w_lbusy && w_empty) r_st <= S_DONE;
                default: r_st <= S_IDLE;
            endcase
            if (i_abort && r_st != S_IDLE) r_st <= (r_st == S_DONE) ? S_IDLE : S_DONE;
        end
    end

    wire unused = &{1'b0, i_table[255:244], i_table[239:224], i_table[191:160], i_table[31:0],
                    w_pmod[15:12], w_pmod[7:0], w_cor[31:27], w_cor[15:11]};
endmodule
`default_nettype wire
