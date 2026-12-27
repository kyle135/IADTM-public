//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_rot.sv
//  Module:      ss_vdp2_rot
//  Description:
//      VDP2's rotated planes RBG0 and RBG1 (Saturn Gate 8 steps 4 and 5, doc/SS_GATE8.md),
//      from chapter 6 of the VDP2 User's Manual (section numbers below). This module
//      prepares each line; the dots are ss_vdp2_rdot's, once for each plane.
//
//      BEFORE EACH LINE, from i_setup on, whether a rotated plane is shown or not:
//        the two parameter tables, A and B, are read (6.3), 48 longwords, in the clocks in
//        which nothing else reads VRAM (i_idle). Xst, Yst and KAst are taken on the first
//        line and where RPRCTL asks for it, which clears its bits (o_clr); on other lines
//        they step on by the line's own delta.
//        then one multiplier works out, for each table, what the dots need (6.1): Xsp and
//        Ysp, their steps dX and dY, and Xp and Yp: 32 products, 20 fraction bits.
//        then the coefficient of the line's first dot is read (6.4), which serves the
//        whole line when no VRAM bank is set for coefficients, and for B in mode 2.
//
//      THE DOTS start on i_start, some dots ahead of the picture, one a dot clock.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2_rot
    import ss_vdp2_pkg::*;
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_dot,             // Dot clock enable; 8 clocks or more apart
    input  wire  [127:0][31:0] i_reg,           // The register area, by longword
    input  wire           i_setup,              // With i_ce_dot: prepare line i_vnext
    input  wire  [7:0]    i_vnext,
    input  wire           i_double,             // Double density: a field has every other
    input  wire           i_even,               // line of the frame, the even field the second
    input  wire           i_start,              // With i_ce_dot: LEAD dots before the line
    output logic          o_clr,                // RPRCTL has been used
    output logic          o_spr_turn,           // One clock: parameter A for VDP1's rotated
    output logic [1:0][19:0] o_spr_beg,         // framebuffer (6.3): Xst and Yst, a sign and
    output logic [1:0][11:0] o_spr_stp,         // 10.9, and dX and dY, a sign and 2.9
    input  wire  plane_t  i_p0,                 // NBG0's settings, which are RBG1's too
    // The next dot to start, and whether it is in the parameter window (8.2)
    output logic [8:0]    o_pos,
    input  wire           i_swap,
    // VRAM: addresses go out by the caller's register; the data is here 3 clocks later
    input  wire           i_idle,               // No other address is chosen in this clock
    output logic [3:0]    o_adr_v,              // by bank
    output logic [3:0][14:0] o_adr,
    input  wire  [3:0][31:0] i_v_dat,
    // Colour RAM, for coefficients: the data is here 2 clocks after the address
    output logic          o_c_v,
    output logic [9:0]    o_c_adr,
    input  wire  [31:0]   i_c_dat,
    // The picture: the dots at place i_h of the line, a clock later: RBG0's and RBG1's
    input  wire  [2:0]    i_h,
    output logic [1:0]    o_ok,                 // Not transparent
    output dot_t [1:0]    o_dot,
    output logic          o_lc_v,               // The line colour's low bits come from a
    output logic [6:0]    o_lc                  // coefficient
);
    //-----------------------------------------------------------------------------------
    // The registers
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] r16(input logic [8:0] a);
        r16 = a[1] ? i_reg[a[8:2]][15:0] : i_reg[a[8:2]][31:16];
    endfunction
    wire [15:0] w_ramctl = r16(9'h00E);
    wire [15:0] w_bgon   = r16(9'h020);
    wire [15:0] w_mzctl  = r16(9'h022);
    wire [15:0] w_sfsel  = r16(9'h024);
    wire [15:0] w_sfcode = r16(9'h026);
    wire [15:0] w_chctlb = r16(9'h02A);
    wire [15:0] w_bmpnb  = r16(9'h02E);
    wire [15:0] w_ktctl  = r16(9'h0B4);
    wire [15:0] w_ktaof  = r16(9'h0B6);
    wire [15:0] w_rpmd   = r16(9'h0B0);
    wire [15:0] w_rprctl = r16(9'h0B2);
    wire [31:0] w_rpta   = i_reg[7'h2F];
    wire [15:0] w_craofb = r16(9'h0E6);
    wire [15:0] w_sfprmd = r16(9'h0EA);
    wire [15:0] w_ccctl  = r16(9'h0EC);
    wire [15:0] w_sfccmd = r16(9'h0EE);
    wire [15:0] w_prir   = r16(9'h0FC);

    wire        w_both = w_bgon[4] && w_bgon[5];        // RBG1 is shown (4.1)
    plane_t     w_p, w_p1;
    always_comb begin
        w_p         = '0;
        w_p.big     = w_chctlb[8];
        w_p.bitmap  = w_chctlb[9];
        w_p.bm_high = w_chctlb[10];
        w_p.colors  = w_chctlb[14:12];
        w_p.l2      = l2_of(w_chctlb[14:12]);
        w_p.opaque  = w_bgon[12];
        w_p.pnc     = r16(9'h038);
        w_p.bmpal   = w_bmpnb[2:0];
        w_p.bmcc    = w_bmpnb[4];
        w_p.bmpr    = w_bmpnb[5];
        w_p.craofs  = w_craofb[2:0];
        w_p.prio    = w_prir[2:0];
        w_p.prm     = w_sfprmd[9:8];
        w_p.ccm     = w_sfccmd[9:8];
        w_p.codes   = w_sfsel[4] ? w_sfcode[15:8] : w_sfcode[7:0];
        w_p.cc      = w_ccctl[4];
        w_p.mosaic  = w_mzctl[4];
        w_p1        = i_p0;
        w_p1.bitmap = 1'b0;                     // RBG1 has none
    end
    // Whether the dots of A and of B read a coefficient each (6.2-6.4)
    logic       w_k_bank;                       // a bank is RBG0's for coefficients
    always_comb begin
        w_k_bank = 1'b0;
        for (int b = 0; b < 4; b++)
            if (w_ramctl[2*(w_ramctl[8 + b/2] ? b : b/2*2) +: 2] == 2'd1 && !(w_both && b >= 2))
                w_k_bank = w_bgon[4];
    end
    wire [1:0]  w_by_dot = {w_rpmd[1:0] != 2'd2, 1'b1} & {2{w_ramctl[15] || w_k_bank}};

    //-----------------------------------------------------------------------------------
    // The parameter tables (6.3), by {B, longword}; Xst and Yst are kept apart
    //-----------------------------------------------------------------------------------
    logic [3:0]          w_d_v [2];             // the dots' own reads (below)
    logic [3:0][14:0]    w_d_adr [2];
    wire                 w_free = i_idle && (w_d_v[0] | w_d_v[1]) == '0;
    (* ram_style = "distributed" *) logic [31:0] r_tab [64];
    logic                r_rd_on;
    logic                r_rd_s;                // the read chosen now
    logic [4:0]          r_rd_w;
    logic [2:0]          r_t_v;                 // reads on their way
    logic [2:0][5:0]     r_t_i;
    logic [2:0][1:0]     r_t_b;
    logic [1:0][2:0]     r_take;                // [B][X, Y or KA]: from the table on this line
    logic signed [23:0]  r_st [2][2];           // [B][Y]: Xst, Yst for the line; 13.10
    logic [1:0][27:0]    r_ka;                  // [B]: KAst for the line; 18.10
    wire  [16:0]         w_t_adr = {w_rpta[17:7], 1'b0, w_rpta[5:1]} +
                                   {11'd0, r_rd_s, 5'd0} + 17'(r_rd_w);
    wire                 w_t_go  = r_rd_on && w_free;
    wire  [31:0]         w_t_dat = i_v_dat[r_t_b[2]];
    wire  [4:0]          w_t_w   = r_t_i[2][4:0];
    wire                 w_t_s   = r_t_i[2][5];
    // what a line adds to Xst, Yst and KAst: the delta, twice or not at all
    function automatic logic signed [27:0] steps(input logic signed [19:0] d, input logic take);
        steps = take ? ((i_double && i_even) ? 28'(d) : 28'sd0) : i_double ? 28'(d) <<< 1 : 28'(d);
    endfunction
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_rd_on <= 1'b0; r_t_v <= '0; o_clr <= 1'b0;
        end else begin
            o_clr <= i_ce_dot && i_setup;
            r_t_v <= {r_t_v[1:0], w_t_go};
            if (i_ce_dot && i_setup)
                r_rd_on <= 1'b1;
            else if (w_t_go && r_rd_s && r_rd_w == 5'd23)
                r_rd_on <= 1'b0;
        end
        if (i_ce_dot && i_setup) begin
            r_rd_s <= 1'b0;
            r_rd_w <= '0;
            for (int s = 0; s < 2; s++)
                r_take[s] <= w_rprctl[8*s +: 3] | {3{i_vnext == 8'd0}};
        end else if (w_t_go) begin
            r_rd_w <= (r_rd_w == 5'd23) ? 5'd0 : r_rd_w + 5'd1;
            if (r_rd_w == 5'd23) r_rd_s <= 1'b1;
        end
        r_t_i <= {r_t_i[1:0], {r_rd_s, r_rd_w}};
        r_t_b <= {r_t_b[1:0], w_t_adr[16:15]};
        if (r_t_v[2]) begin
            r_tab[r_t_i[2]] <= w_t_dat;
            for (int k = 0; k < 2; k++) begin
                if (w_t_w == 5'(k) && r_take[w_t_s][k])
                    r_st[w_t_s][k] <= 24'($signed(w_t_dat[28:6]));
                if (w_t_w == 5'(3 + k))
                    r_st[w_t_s][k] <= r_st[w_t_s][k] +
                                      24'(steps(20'($signed(w_t_dat[18:6])), r_take[w_t_s][k]));
            end
            if (!w_t_s && w_t_w inside {5'd5, 5'd6})
                o_spr_stp[w_t_w[1]] <= w_t_dat[18:7];
            if (w_t_w == 5'd21 && r_take[w_t_s][2])  r_ka[w_t_s] <= {2'd0, w_t_dat[31:6]};
            if (w_t_w == 5'd22)
                r_ka[w_t_s] <= r_ka[w_t_s] + steps($signed(w_t_dat[25:6]), r_take[w_t_s][2]);
        end
    end

    //-----------------------------------------------------------------------------------
    // VDP1's framebuffer needs A's first seven words only, long before the first dot
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) o_spr_turn <= i_rst_n && r_t_v[2] && r_t_i[2] == 6'd6;
    assign o_spr_beg = {r_st[0][1][20:1], r_st[0][0][20:1]};

    //-----------------------------------------------------------------------------------
    // What the dots of the line need (6.1): sums of a matrix element times a difference
    //   0-2, 3-5    Xsp, Ysp: A (Xst - Px) + B (Yst - Py) + C (Zst - Pz); D, E, F
    //   6-8, 9-11   Xp, Yp:   A (Px - Cx) + B (Py - Cy) + C (Pz - Cz) + Cx + Mx; ...
    //   12-13, 14-15  dX, dY: A DX + B DY; D DX + E DY
    // Clock 1 the table's words, 2 the difference, 3 the product, 4 the sum.
    //-----------------------------------------------------------------------------------
    logic                r_op_on;
    logic [4:0]          r_op;                  // {B, which product}
    wire  [3:0]          w_j = r_op[3:0];
    logic [1:0]          w_ax;                  // X, Y or Z
    logic                w_low;                 // the second row of the matrix
    logic [1:0]          w_kind;                // 0 screen - viewpoint, 1 - centre, 2 steps
    always_comb begin
        w_kind = (w_j < 4'd6) ? 2'd0 : (w_j < 4'd12) ? 2'd1 : 2'd2;
        case (w_kind)
            2'd0:    begin w_low = (w_j >= 4'd3); w_ax = 2'(w_j - (w_low ? 4'd3 : 4'd0)); end
            2'd1:    begin w_low = (w_j >= 4'd9); w_ax = 2'(w_j - (w_low ? 4'd9 : 4'd6)); end
            default: begin w_low = w_j[1];        w_ax = {1'b0, w_j[0]}; end
        endcase
    end

    wire [4:0]  w_i_m = 5'd7 + (w_low ? 5'd3 : 5'd0) + 5'(w_ax);    // A-F
    wire [4:0]  w_i_u = (w_kind == 2'd0) ? 5'd2 :                   // Zst
                        (w_kind == 2'd1) ? 5'd13 + 5'(w_ax[1]) : 5'd5 + 5'(w_ax[0]);
    wire [4:0]  w_i_v = ((w_kind == 2'd0) ? 5'd13 : 5'd15) + 5'(w_ax[1]);
    wire [31:0] w_t_m = r_tab[{r_op[4], w_i_m}];
    wire [31:0] w_t_u = r_tab[{r_op[4], w_i_u}];
    wire [31:0] w_t_v = r_tab[{r_op[4], w_i_v}];
    wire [31:0] w_t_t = r_tab[{r_op[4], 4'b1000, 1'b1} + 6'(w_low)];    // Mx, My: 17, 18
    function automatic logic signed [23:0] place(input logic [31:0] d, input logic low);
        place = {low ? d[13:0] : d[29:16], 10'd0};
    endfunction

    logic [2:0]          r_o_v;                 // products on their way
    logic [2:0][4:0]     r_o_i;
    logic signed [13:0]  r_o1_m, r_o2_m;
    logic signed [23:0]  r_o1_u, r_o1_v;
    logic signed [24:0]  r_o1_t, r_o2_t, r_o3_t, r_o2_d;
    logic signed [38:0]  r_o3_p;
    logic signed [41:0]  r_acc, w_acc;
    logic signed [1:0][1:0][41:0] r_beg, r_view;        // [B][Y]: Xsp and Xp
    logic signed [1:0][1:0][27:0] r_stp;                // dX
    wire  [3:0]          w_o_j = r_o_i[2][3:0];
    wire                 w_o_first = (w_o_j inside {4'd0, 4'd3, 4'd6, 4'd9, 4'd12, 4'd14});
    assign w_acc = (w_o_first ? 42'sd0 : r_acc) + 42'(r_o3_p) + (42'(r_o3_t) <<< 10);
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_op_on <= 1'b0; r_o_v <= '0;
        end else begin
            if (r_t_v[2] && r_t_i[2] == {1'b1, 5'd23}) r_op_on <= 1'b1;     // the last word
            else if (r_op == 5'd31)                    r_op_on <= 1'b0;
            r_o_v <= {r_o_v[1:0], r_op_on};
        end
        r_op  <= r_op_on ? r_op + 5'd1 : 5'd0;
        r_o_i <= {r_o_i[1:0], r_op};
        r_o1_m <= w_t_m[19:6];
        case (w_kind)
            2'd0:    r_o1_u <= w_ax[1] ? 24'($signed(w_t_u[28:6])) : r_st[r_op[4]][w_ax[0]];
            2'd1:    r_o1_u <= place(w_t_u, w_ax[0]);
            default: r_o1_u <= 24'($signed(w_t_u[18:6]));
        endcase
        r_o1_v <= (w_kind == 2'd2) ? 24'sd0 : place(w_t_v, w_ax[0]);
        // Cx + Mx with the product that has Cx, Cy + My with Cy's
        r_o1_t <= (w_kind == 2'd1 && w_ax == {1'b0, w_low})
                  ? 25'(place(w_t_v, w_ax[0])) + 25'($signed(w_t_t[29:6])) : 25'sd0;
        r_o2_m <= r_o1_m;
        r_o2_d <= 25'(r_o1_u) - 25'(r_o1_v);
        r_o2_t <= r_o1_t;
        r_o3_p <= r_o2_m * r_o2_d;
        r_o3_t <= r_o2_t;
        if (r_o_v[2]) begin
            r_acc <= w_acc;
            case (w_o_j)
                4'd2:    r_beg[r_o_i[2][4]][0]  <= w_acc;
                4'd5:    r_beg[r_o_i[2][4]][1]  <= w_acc;
                4'd8:    r_view[r_o_i[2][4]][0] <= w_acc;
                4'd11:   r_view[r_o_i[2][4]][1] <= w_acc;
                4'd13:   r_stp[r_o_i[2][4]][0]  <= w_acc[27:0];
                4'd15:   r_stp[r_o_i[2][4]][1]  <= w_acc[27:0];
                default: ;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // The coefficient of the line's first dot, A's then B's (6.4), after the products:
    // from any VRAM bank, or from colour RAM, which nothing else reads then
    //-----------------------------------------------------------------------------------
    logic                r_l_on, r_l_s;
    logic [2:0]          r_l_v;                 // reads on their way
    logic [2:0][4:0]     r_l_i;                 // {B, colour RAM, bank, lower half}
    logic [1:0][32:0]    r_line_c;
    wire                 w_l_short = w_ktctl[8*r_l_s + 1];
    wire  [2:0]          w_l_ofs   = w_ktaof[8*r_l_s +: 3];
    wire  [17:0]         w_l_ka    = r_ka[r_l_s][27:10];
    wire  [16:0]         w_l_adr   = w_l_short ? {w_l_ofs[1:0], 15'd0} + w_l_ka[17:1]
                                               : {w_l_ofs[0], 16'd0} + w_l_ka[16:0];
    wire                 w_l_cram  = w_ramctl[15];
    wire                 w_l_go    = r_l_on && w_free && !r_rd_on;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_l_on <= 1'b0; r_l_v <= '0;
        end else begin
            if (r_op_on && r_op == 5'd31) r_l_on <= 1'b1;
            else if (w_l_go && r_l_s)     r_l_on <= 1'b0;
            r_l_v <= {r_l_v[1:0], w_l_go};
        end
        r_l_s <= r_l_on && (r_l_s ^ w_l_go);
        r_l_i <= {r_l_i[1:0], {r_l_s, w_l_cram, w_l_adr[16:15], w_l_ka[0]}};
        if (r_l_v[1] && r_l_i[1][3])
            r_line_c[r_l_i[1][4]] <= {r_l_i[1][0], i_c_dat};
        if (r_l_v[2] && !r_l_i[2][3])
            r_line_c[r_l_i[2][4]] <= {r_l_i[2][0], i_v_dat[r_l_i[2][2:1]]};
    end

    //-----------------------------------------------------------------------------------
    // The dots
    //-----------------------------------------------------------------------------------
    logic                r_run, r_ce;
    wire                 w_kick = r_ce && r_run;
    wire                 w_load = i_ce_dot && i_start;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_run <= 1'b0; r_ce <= 1'b0;
        end else begin
            r_ce <= i_ce_dot;
            if (i_ce_dot && i_setup) r_run <= 1'b0;
            else if (w_load)         r_run <= w_bgon[4];
        end
        if (!r_run)      o_pos <= '0;
        else if (w_kick) o_pos <= o_pos + 9'd1;
    end

    logic [1:0][1:0][23:0] w_scale;             // [B][Y]: kx, ky
    logic [1:0][19:0]    w_dka;
    for (genvar s = 0; s < 2; s++) begin : g_scale
        wire [31:0] w_kx = r_tab[{1'(s), 5'd19}];
        wire [31:0] w_ky = r_tab[{1'(s), 5'd20}];
        wire [31:0] w_kd = r_tab[{1'(s), 5'd23}];
        assign w_scale[s] = {w_ky[23:0], w_kx[23:0]};
        assign w_dka[s]   = w_kd[25:6];
    end

    logic [1:0]          w_ok, w_c_v;
    dot_t                w_dot [2];
    logic [7:0]          w_lc [2];
    logic [9:0]          w_c_adr [2];
    for (genvar g = 0; g < 2; g++) begin : g_dots
        ss_vdp2_rdot #(.SECOND(g == 1)) u_dot
        (   .i_clk    ( i_clk    ),
            .i_rst_n  ( i_rst_n  ),
            .i_reg    ( i_reg    ),
            .i_p      ( (g == 1) ? w_p1 : w_p ),
            .i_both   ( w_both   ),
            .i_load   ( w_load   ),
            .i_kick   ( w_kick && (g == 0 || w_both) ),
            .i_swap   ( i_swap   ),
            .i_beg    ( r_beg    ),
            .i_stp    ( r_stp    ),
            .i_view   ( r_view   ),
            .i_k      ( w_scale  ),
            .i_ka     ( r_ka     ),
            .i_dka    ( w_dka    ),
            .i_by_dot ( w_by_dot ),
            .i_line_c ( r_line_c ),
            .o_adr_v  ( w_d_v[g] ),
            .o_adr    ( w_d_adr[g] ),
            .i_v_dat  ( i_v_dat  ),
            .o_c_v    ( w_c_v[g] ),
            .o_c_adr  ( w_c_adr[g] ),
            .i_c_dat  ( i_c_dat  ),
            .i_h      ( i_h      ),
            .o_ok     ( w_ok[g]  ),
            .o_dot    ( w_dot[g] ),
            .o_lc     ( w_lc[g]  ));
    end
    assign o_ok   = w_ok & {w_both && w_p1.colors <= 3'd4, w_bgon[4] && w_p.colors <= 3'd4};
    assign o_dot  = {w_dot[1], w_dot[0]};
    assign o_lc_v = w_lc[0][7] && w_bgon[4];
    assign o_lc   = w_lc[0][6:0];

    //-----------------------------------------------------------------------------------
    // The addresses for the caller's registers
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_adr_v = w_d_v[0] | w_d_v[1];
        for (int b = 0; b < 4; b++)
            o_adr[b] = w_d_v[1][b] ? w_d_adr[1][b] : w_d_adr[0][b];
        if (w_t_go) begin
            o_adr_v[w_t_adr[16:15]] = 1'b1;
            o_adr[w_t_adr[16:15]]   = w_t_adr[14:0];
        end
        if (w_l_go && !w_l_cram) begin
            o_adr_v[w_l_adr[16:15]] = 1'b1;
            o_adr[w_l_adr[16:15]]   = w_l_adr[14:0];
        end
        o_c_v   = w_c_v[0] || w_c_v[1] || (w_l_go && w_l_cram);
        o_c_adr = w_c_v[0] ? w_c_adr[0] : w_c_v[1] ? w_c_adr[1] :
                  {1'b1, w_l_short ? w_l_ka[9:1] : w_l_ka[8:0]};
    end

    wire unused = &{1'b0, i_reg, w_ramctl, w_bgon, w_mzctl, w_sfsel, w_sfcode, w_chctlb, w_bmpnb,
                    w_rpmd, w_rprctl, w_rpta, w_craofb, w_sfprmd, w_ccctl, w_sfccmd, w_prir,
                    w_ktctl, w_ktaof, w_t_m, w_t_u, w_t_v, w_t_t, w_lc[1]};
endmodule
`default_nettype wire
