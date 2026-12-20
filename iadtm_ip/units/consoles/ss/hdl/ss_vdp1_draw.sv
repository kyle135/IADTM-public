//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_draw.sv
//  Module:      ss_vdp1_draw
//  Description:
//      VDP1's drawing commands (Saturn Gate 6 steps 3 and 4, doc/SS_GATE6.md; VDP1 manual 1.2,
//      6.1, 7.4-7.9).
//
//        normal (0)     the character pattern as it is, A its upper left corner
//        scaled (1)     between the corners A and C, or with a zoom point at A and B the size
//        distorted (2)  between any four corners
//        polygon (4)    lines from edge A-D to edge B-C, n + 1 of them with n the longer edge,
//                       both edges stepped evenly (as ss_vdp1_line steps its axes), each line with
//                       the dots that close holes
//        polyline (5)   the lines A-B, B-C, C-D, D-A
//        line (6)       the line A-B
//
//      Sprites are drawn as polygons are, each line from one row of the pattern
//      (ss_vdp1_tex). Every corner has the local coordinates added.
//
//      With Gouraud shading (colour calculation 4 to 7) the four shades are read from the
//      table at CMDGRDA first; a quad steps them down its edges A-D and B-C as it steps the
//      corners (ss_vdp1_ramp), and a polyline's or line's ends take those of their corners.
//      ss_vdp1_tex steps them along each line, and ss_vdp1_plot does the colour calculation.
//
//      i_go with the table, held until o_done (one clock), when the last dot has been handed to
//      the memory port. i_abort: drop the rest; o_done once no read is on its way.
//  Date:        2026-12-20 (step 5: Gouraud shading)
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
    input  wire                 i_eos,          // and EOS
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
    output logic                o_we,
    output logic [19:3]         o_adr,
    output logic [3:0]          o_len,
    output logic [63:0]         o_wdat,
    output logic [7:0]          o_wstrb,
    input  wire                 i_gnt,
    input  wire                 i_rvalid,
    input  wire                 i_rlast,
    input  wire  [63:0]         i_rdat
);
    // the table: words 0 CTRL, 2 PMOD, 3 COLR, 4 SRCA, 5 SIZE, 6-13 XA YA XB YB XC YC XD YD
    wire  [15:0] w_ctrl = i_table[255:240];
    wire  [3:0]  w_comm = w_ctrl[3:0];
    wire  [15:0] w_pmod = i_table[223:208];
    wire  [15:0] w_colr = i_table[207:192];
    wire  [15:0] w_srca = i_table[191:176];
    wire  [15:0] w_size = i_table[175:160];
    wire         w_tex  = (w_comm <= 4'd2);
    wire         w_box  = (w_comm <= 4'd1);     // two corners give four
    wire         w_quad = (w_comm == 4'd4) || w_tex;
    wire         w_nil  = w_tex && (w_size[13:8] == '0 || w_size[7:0] == '0);
    wire         w_poly = (w_comm == 4'd5);
    wire         w_mine = (w_quad || w_poly || w_comm == 4'd6) && !w_nil;
    wire         w_gour = w_pmod[2];            // colour calculation 4 to 7
    wire  [15:0] w_grda = i_table[31:16];

    typedef enum logic [3:0] { S_IDLE, S_GRAD, S_GRADW, S_CORNER, S_BOX, S_EDGE, S_ERR, S_LINE,
                               S_NEXT, S_FLUSH, S_STOP, S_DONE } state_t;
    state_t             r_st;
    logic [1:0]         r_k;                    // corner, edge axis or side
    logic signed [12:0] r_vx [4], r_vy [4];     // A, B, C, D
    logic [14:0]        r_g [4];                // their shades

    // corner k, on the screen
    wire [31:0] w_cor = i_table[(3 - 32'(r_k)) * 32 + 32 +: 32];
    wire signed [12:0] w_vx = $signed({{2{w_cor[26]}}, w_cor[26:16]}) + $signed({{2{i_loc_x[10]}}, i_loc_x});
    wire signed [12:0] w_vy = $signed({{2{w_cor[10]}}, w_cor[10:0]}) + $signed({{2{i_loc_y[10]}}, i_loc_y});

    // The box of a normal or scaled sprite: r_k[0] = 0 its A, 1 its C. A zoom point says
    // for each axis where the size lies: from the point on, about it, or up to it.
    wire [10:0] w_xb = i_table[(3 - 1) * 32 + 32 + 16 +: 11];           // the size, unmoved
    wire [10:0] w_yb = i_table[(3 - 1) * 32 + 32 +: 11];
    function automatic logic signed [12:0] f_side(input logic hi, input logic [1:0] zp,
                                                  input logic [10:0] size);
        logic signed [12:0] z;
        z = $signed({{2{size[10]}}, size});
        unique case (zp)
            2'd2:    f_side = hi ? (z + 13'sd1) >>> 1 : -(z >>> 1);
            2'd3:    f_side = hi ? 13'sd0 : -z;
            default: f_side = hi ? z : 13'sd0;
        endcase
    endfunction
    logic signed [12:0] w_bx, w_by;
    always_comb begin
        if (w_comm == 4'd0) begin
            w_bx = r_vx[0] + (r_k[0] ? $signed({4'd0, w_size[13:8], 3'b000}) - 13'sd1 : 13'sd0);
            w_by = r_vy[0] + (r_k[0] ? $signed({5'd0, w_size[7:0]}) - 13'sd1 : 13'sd0);
        end else if (w_ctrl[11:8] == 4'd0) begin
            w_bx = r_k[0] ? r_vx[2] : r_vx[0];
            w_by = r_k[0] ? r_vy[2] : r_vy[0];
        end else begin
            w_bx = r_vx[0] + f_side(r_k[0], w_ctrl[9:8], w_xb);
            w_by = r_vy[0] + f_side(r_k[0], w_ctrl[11:10], w_yb);
        end
    end
    logic signed [12:0] r_bx, r_by;             // A of the box, until C is known

    // The edges A-D (axes 0 x, 1 y) and B-C (2 x, 3 y), from where r_pos starts
    logic signed [12:0] r_pos [4];
    logic [3:0]         r_neg;
    logic [11:0]        r_d [4];
    logic [12:0]        r_e [4];
    logic [11:0]        r_n, r_left;

    logic signed [12:0] w_from, w_to;
    always_comb begin
        unique case (r_k)
            2'd0:    begin w_from = r_vx[0]; w_to = r_vx[3]; end
            2'd1:    begin w_from = r_vy[0]; w_to = r_vy[3]; end
            2'd2:    begin w_from = r_vx[1]; w_to = r_vx[2]; end
            default: begin w_from = r_vy[1]; w_to = r_vy[2]; end
        endcase
    end
    wire signed [13:0] w_dd = {w_to[12], w_to} - {w_from[12], w_from};
    wire [11:0]        w_da = w_dd[13] ? 12'(-w_dd) : w_dd[11:0];

    wire [1:0] w_k1 = r_k + 2'd1;
    logic w_lbusy, w_dv, w_dr, w_dfirst, w_dnew, w_empty, w_known, w_turned;
    logic [11:0] w_llen;
    logic w_cv, w_cr, w_ckeep, w_tbusy, w_vbusy;
    logic signed [12:0] w_cx, w_cy;
    logic [15:0] w_color;
    logic w_dot_req, w_dot_we, w_tex_req, w_trbusy, w_prd;
    logic [14:0] w_shade;
    logic [19:3] w_dot_adr, w_tex_adr;
    logic [3:0] w_tex_len;
    logic signed [12:0] w_dx, w_dy;
    logic w_ebusy0, w_ebusy1;
    logic [14:0] w_gad, w_gbc;
    wire  w_lstart = (r_st == S_LINE) && !w_lbusy && !w_vbusy && !w_ebusy0 && !w_ebusy1;

    // The shades down the edges A-D and B-C
    ss_vdp1_ramp u_gad
    (   .i_clk   ( i_clk   ),
        .i_rst_n ( i_rst_n ),
        .i_start ( r_st == S_ERR ),
        .i_a     ( r_g[0]  ),
        .i_b     ( r_g[3]  ),
        .i_n     ( r_n     ),
        .o_busy  ( w_ebusy0 ),
        .i_first ( r_first && w_lstart ),
        .i_next  ( r_st == S_NEXT && !w_lbusy ),
        .o_v     ( w_gad   ));
    ss_vdp1_ramp u_gbc
    (   .i_clk   ( i_clk   ),
        .i_rst_n ( i_rst_n ),
        .i_start ( r_st == S_ERR ),
        .i_a     ( r_g[1]  ),
        .i_b     ( r_g[2]  ),
        .i_n     ( r_n     ),
        .o_busy  ( w_ebusy1 ),
        .i_first ( r_first && w_lstart ),
        .i_next  ( r_st == S_NEXT && !w_lbusy ),
        .o_v     ( w_gbc   ));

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
        .o_known ( w_known     ),
        .o_len   ( w_llen      ),
        .o_turned( w_turned    ),
        .o_valid ( w_dv        ),
        .i_ready ( w_dr        ),
        .o_first ( w_dfirst    ),
        .o_new   ( w_dnew      ),
        .o_x     ( w_dx        ),
        .o_y     ( w_dy        ));

    // The pattern's row of each line
    logic [8:0] w_vdot;
    ss_vdp1_pick u_rows
    (   .i_clk   ( i_clk   ),
        .i_rst_n ( i_rst_n ),
        .i_start ( r_st == S_ERR && w_tex ),
        .i_w     ( {1'b0, w_size[7:0]} ),
        .i_last  ( r_n     ),
        .i_back  ( 1'b0    ),
        .o_busy  ( w_vbusy ),
        .i_first ( r_first && w_lstart ),
        .i_next  ( r_st == S_NEXT && !w_lbusy ),
        .o_dot   ( w_vdot  ));
    logic r_first;                              // the first line is to come
    wire [7:0] w_row = w_ctrl[5] ? w_size[7:0] - 8'd1 - w_vdot[7:0] : w_vdot[7:0];

    ss_vdp1_tex u_tex
    (   .i_clk    ( i_clk    ),
        .i_rst_n  ( i_rst_n  ),
        .i_abort  ( i_abort  ),
        .o_busy   ( w_tbusy  ),
        .i_cmd    ( r_st == S_CORNER && r_k == 2'd0 ),
        .i_tex    ( w_tex    ),
        .i_pmod   ( w_pmod   ),
        .i_colr   ( w_colr   ),
        .i_srca   ( w_srca   ),
        .i_wide   ( w_size[13:8] ),
        .i_hflip  ( w_ctrl[4] ),
        .i_eos    ( i_eos    ),
        .i_known  ( w_known  ),
        .i_row    ( w_row    ),
        .i_len    ( w_llen   ),
        .i_back   ( w_turned ),
        .i_gour   ( w_gour   ),
        .i_ga     ( w_quad ? w_gad : r_g[r_k] ),
        .i_gb     ( w_quad ? w_gbc : r_g[w_k1] ),
        .i_valid  ( w_dv     ),
        .o_ready  ( w_dr     ),
        .i_first  ( w_dfirst ),
        .i_new    ( w_dnew   ),
        .i_x      ( w_dx     ),
        .i_y      ( w_dy     ),
        .o_valid  ( w_cv     ),
        .i_ready  ( w_cr     ),
        .o_x      ( w_cx     ),
        .o_y      ( w_cy     ),
        .o_keep   ( w_ckeep  ),
        .o_color  ( w_color  ),
        .o_shade  ( w_shade  ),
        .o_req    ( w_tex_req ),
        .o_adr    ( w_tex_adr ),
        .o_len    ( w_tex_len ),
        .o_rbusy  ( w_trbusy ),
        .i_gnt    ( i_gnt && !w_dot_req && !w_prd ),
        .i_rvalid ( i_rvalid && !w_prd && r_st != S_GRADW ),
        .i_rlast  ( i_rlast  ),
        .i_rdat   ( i_rdat   ));

    wire  w_grad_req = (r_st == S_GRAD);
    assign o_req = w_dot_req || (w_tex_req && !w_prd) || w_grad_req;
    assign o_we  = w_dot_req && w_dot_we;
    assign o_adr = w_dot_req ? w_dot_adr : w_grad_req ? {1'b0, w_grda} : w_tex_adr;
    assign o_len = (w_dot_req || w_grad_req) ? 4'd0 : w_tex_len;

    ss_vdp1_plot u_plot
    (   .i_clk    ( i_clk    ),
        .i_rst_n  ( i_rst_n  ),
        .i_abort  ( i_abort  ),
        .i_flush  ( r_st == S_FLUSH && !w_lbusy && !w_tbusy ),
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
        .i_valid  ( w_cv     ),
        .o_ready  ( w_cr     ),
        .i_x      ( w_cx     ),
        .i_y      ( w_cy     ),
        .i_keep   ( w_ckeep  ),
        .i_color  ( w_color  ),
        .i_shade  ( w_shade  ),
        .i_calc   ( w_pmod[2:0] ),
        .i_mon    ( w_pmod[15] ),
        .i_rhold  ( w_trbusy ),
        .o_rbusy  ( w_prd    ),
        .o_req    ( w_dot_req ),
        .o_we     ( w_dot_we ),
        .o_adr    ( w_dot_adr ),
        .o_wdat   ( o_wdat   ),
        .o_wstrb  ( o_wstrb  ),
        .i_gnt    ( i_gnt    ),
        .i_rvalid ( i_rvalid ),
        .i_rdat   ( i_rdat   ));

    assign o_done = (r_st == S_DONE);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_k <= '0; r_neg <= '0; r_n <= '0; r_left <= '0;
            r_first <= 1'b0; r_bx <= '0; r_by <= '0;
            for (int a = 0; a < 4; a++) begin
                r_g[a] <= '0;
                r_vx[a] <= '0; r_vy[a] <= '0; r_pos[a] <= '0; r_d[a] <= '0; r_e[a] <= '0;
            end
        end else begin
            unique case (r_st)
                S_IDLE: begin
                    r_k <= 2'd0;
                    r_n <= '0;
                    if (i_go) r_st <= !w_mine ? S_DONE : w_gour ? S_GRAD : S_CORNER;
                end
                S_GRAD:  if (i_gnt) r_st <= S_GRADW;        // the four shades, one beat
                S_GRADW: if (i_rvalid) begin
                    for (int a = 0; a < 4; a++) r_g[a] <= i_rdat[62 - 16 * a -: 15];
                    r_st <= S_CORNER;
                end
                S_CORNER: begin
                    r_vx[r_k] <= w_vx;
                    r_vy[r_k] <= w_vy;
                    r_k       <= w_k1;
                    r_left    <= w_poly ? 12'd3 : 12'd0;        // lines after the first
                    if (r_k == 2'd3) r_st <= w_box ? S_BOX : w_quad ? S_EDGE : S_LINE;
                end
                S_BOX: begin
                    r_bx <= w_bx;
                    r_by <= w_by;
                    r_k  <= r_k[0] ? 2'd0 : 2'd1;
                    if (r_k[0]) begin
                        r_vx[0] <= r_bx; r_vy[0] <= r_by;
                        r_vx[1] <= w_bx; r_vy[1] <= r_by;
                        r_vx[2] <= w_bx; r_vy[2] <= w_by;
                        r_vx[3] <= r_bx; r_vy[3] <= w_by;
                        r_st    <= S_EDGE;
                    end
                end
                S_EDGE: begin
                    r_pos[r_k] <= w_from;
                    r_neg[r_k] <= w_dd[13];
                    r_d[r_k]   <= w_da;
                    if (w_da > r_n) r_n <= w_da;
                    r_k <= w_k1;
                    if (r_k == 2'd3) r_st <= S_ERR;
                end
                S_ERR: begin
                    for (int a = 0; a < 4; a++) r_e[a] <= {1'b0, r_n} - 13'd1;
                    r_left <= r_n;
                    r_first <= 1'b1;
                    r_st   <= S_LINE;
                end
                S_LINE: if (w_lstart) begin
                    r_first <= 1'b0;
                    r_st <= (r_left == 12'd0) ? S_FLUSH : S_NEXT;
                end
                S_NEXT: if (!w_lbusy) begin     // the next line's ends and row, the last being done
                    for (int a = 0; a < 4; a++) begin
                        logic [13:0] v;
                        v = {1'b0, r_e[a]} + {1'b0, r_d[a], 1'b0};
                        if (v >= {1'b0, r_n, 1'b0}) begin
                            v = v - {1'b0, r_n, 1'b0};
                            if (w_quad) r_pos[a] <= r_neg[a] ? r_pos[a] - 13'sd1 : r_pos[a] + 13'sd1;
                        end
                        r_e[a] <= 13'(v);
                    end
                    r_k    <= w_k1;
                    r_left <= r_left - 12'd1;
                    r_st   <= S_LINE;
                end
                S_FLUSH: if (!w_lbusy && !w_tbusy && w_empty) r_st <= S_DONE;
                S_STOP:  if (!w_tbusy && w_empty) r_st <= S_DONE;
                default: r_st <= S_IDLE;
            endcase
            if (i_abort && r_st != S_IDLE && r_st != S_GRAD && r_st != S_GRADW && r_st != S_STOP &&
                r_st != S_DONE) r_st <= S_STOP;
        end
    end

    wire unused = &{1'b0, i_table[239:224], i_table[15:0], w_ctrl[15:12], w_ctrl[7:6], w_size[15:14], w_vdot[8], w_cor[31:27], w_cor[15:11]};
endmodule
`default_nettype wire
