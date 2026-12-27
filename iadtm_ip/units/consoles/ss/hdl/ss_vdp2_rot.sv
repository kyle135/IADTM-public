//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_rot.sv
//  Module:      ss_vdp2_rot
//  Description:
//      VDP2's rotated plane RBG0 (Saturn Gate 8 step 4, doc/SS_GATE8.md), from chapter 6 of
//      the VDP2 User's Manual (section numbers below).
//
//      BEFORE EACH LINE, from i_setup on, whether RBG0 is shown or not:
//        the two parameter tables, A and B, are read (6.3), 48 longwords, in the clocks in
//        which nothing else reads VRAM (i_idle). Xst and Yst are taken on the first line
//        and where RPRCTL asks for it, which clears its bits (o_clr); on other lines they
//        step on by the line's own delta.
//        then one multiplier works out, for each table, what the dots need (6.1): Xsp and
//        Ysp, their steps dX and dY, and Xp and Yp: 32 products, 20 fraction bits.
//
//      THE DOTS, one each dot clock, LEAD dots ahead of the picture; r_q[k] is the k-th
//      clock of a dot's way:
//        0-4     X = kx (Xsp + dX h) + Xp, Y alike, whole dots rounded down
//        5       the screen over process (4.7)
//        6, 9    the pattern name's address, its data
//        10, 13  the character's address, its data
//        14      the dot, into a ring of eight, where the picture finds it
//      Every dot reads its own pattern name and its own character data: each kind has a
//      VRAM bank to itself (6.2), so these never meet the other planes' reads. Data that is
//      not in a bank of its kind is not read, and the dot is transparent.
//
//      Not here yet: coefficient tables, rotation parameter modes 2 and 3, RBG1 (step 5).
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
    input  wire           i_start,              // With i_ce_dot: LEAD dots before the line
    output logic          o_clr,                // RPRCTL has been used
    // VRAM: an address goes out by the caller's register; its data is here 3 clocks later
    input  wire           i_idle,               // No other address is chosen in this clock
    output logic          o_adr_v,
    output logic [16:0]   o_adr,                // {bank, longword}
    input  wire  [3:0][31:0] i_v_dat,
    // The picture: the dot at place i_h of the line, a clock later
    input  wire  [2:0]    i_h,
    output logic          o_ok,                 // Not transparent
    output dot_t          o_dot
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
    wire [15:0] w_plsz   = r16(9'h03A);
    wire [15:0] w_mpofr  = r16(9'h03E);
    wire [15:0] w_rpmd   = r16(9'h0B0);
    wire [15:0] w_rprctl = r16(9'h0B2);
    wire [31:0] w_ovpn   = i_reg[7'h2E];
    wire [31:0] w_rpta   = i_reg[7'h2F];
    wire [15:0] w_craofb = r16(9'h0E6);
    wire [15:0] w_sfprmd = r16(9'h0EA);
    wire [15:0] w_ccctl  = r16(9'h0EC);
    wire [15:0] w_sfccmd = r16(9'h0EE);
    wire [15:0] w_prir   = r16(9'h0FC);

    wire        w_s = w_rpmd[0];                // the dots' parameters: A or B (6.3)
    plane_t     w_p;
    always_comb begin
        w_p         = '0;
        w_p.big     = w_chctlb[8];
        w_p.bitmap  = w_chctlb[9];
        w_p.bm_high = w_chctlb[10];
        w_p.colors  = w_chctlb[14:12];
        w_p.l2      = l2_of(w_chctlb[14:12]);
        w_p.opaque  = w_bgon[12];
        w_p.pages   = w_s ? w_plsz[13:12] : w_plsz[9:8];
        w_p.pnc     = r16(9'h038);
        w_p.ofs     = w_s ? w_mpofr[6:4] : w_mpofr[2:0];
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
    end
    wire [1:0]  w_over = w_s ? w_plsz[15:14] : w_plsz[11:10];       // screen over (4.7)

    function automatic logic [1:0] use_of(input logic [1:0] bank);  // a bank's use (6.2)
        logic [1:0] b;
        b      = {bank[1], bank[0] && w_ramctl[8 + bank[1]]};
        use_of = w_ramctl[{b, 1'b0} +: 2];
    endfunction

    //-----------------------------------------------------------------------------------
    // The parameter tables (6.3), by {B, longword}; Xst and Yst are kept apart
    //-----------------------------------------------------------------------------------
    logic [14:0]         r_q;                   // a dot's clocks (below)
    (* ram_style = "distributed" *) logic [31:0] r_tab [64];
    logic                r_rd_on;
    logic                r_rd_s;                // the read chosen now
    logic [4:0]          r_rd_w;
    logic [2:0]          r_t_v;                 // reads on their way
    logic [2:0][5:0]     r_t_i;
    logic [2:0][1:0]     r_t_b;
    logic [1:0][1:0]     r_take;                // [B][Y]: from the table on this line
    logic signed [23:0]  r_st [2][2];           // [B][Y]: Xst, Yst for the line; 13.10
    wire  [16:0]         w_t_adr = {w_rpta[17:7], 1'b0, w_rpta[5:1]} +
                                   {11'd0, r_rd_s, 5'd0} + 17'(r_rd_w);
    wire                 w_t_go  = r_rd_on && i_idle && !r_q[6] && !r_q[10];
    wire  [31:0]         w_t_dat = i_v_dat[r_t_b[2]];
    wire  [4:0]          w_t_w   = r_t_i[2][4:0];
    wire                 w_t_s   = r_t_i[2][5];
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
                r_take[s] <= w_rprctl[8*s +: 2] | {2{i_vnext == 8'd0}};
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
                if (w_t_w == 5'(3 + k) && !r_take[w_t_s][k])
                    r_st[w_t_s][k] <= r_st[w_t_s][k] + 24'($signed(w_t_dat[18:6]));
            end
        end
    end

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
    logic signed [41:0]  r_beg [2][2], r_view [2][2];   // [B][Y]: Xsp and Xp
    logic signed [27:0]  r_stp [2][2];                  // dX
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
    // The dots: where each is on the map
    //-----------------------------------------------------------------------------------
    logic                r_run, r_ce;
    logic [2:0]          r_h;                   // the dot's place in the ring
    logic signed [41:0]  r_at [2];              // Xsp + dX h, and Y's
    wire                 w_kick = r_ce && r_run;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_run <= 1'b0; r_ce <= 1'b0; r_q <= '0;
        end else begin
            r_ce <= i_ce_dot;
            r_q  <= {r_q[13:0], w_kick};
            if (i_ce_dot && i_setup)      r_run <= 1'b0;
            else if (i_ce_dot && i_start) r_run <= w_bgon[4] && (w_p.colors <= 3'd4);
        end
        if (i_ce_dot && i_start) begin
            r_h <= '1;
            for (int k = 0; k < 2; k++) r_at[k] <= r_beg[w_s][k];
        end
        if (w_kick)  r_h <= r_h + 3'd1;
        if (r_q[1])                             // both have been taken
            for (int k = 0; k < 2; k++) r_at[k] <= r_at[k] + 42'(r_stp[w_s][k]);
    end

    // k times it, in two parts: clocks 0 and 1 the factors, then the parts, the sum
    logic signed [23:0]  r_m_k;
    logic signed [41:0]  r_m_a;
    logic signed [41:0]  r_m_lo;
    logic signed [48:0]  r_m_hi;
    logic signed [66:0]  r_m_p;
    logic signed [66:0]  w_m_sum;
    logic signed [30:0]  r_mx, r_my;            // whole dots, any size
    assign w_m_sum = r_m_p + (67'(r_view[w_s][r_q[4]]) <<< 16);
    always_ff @(posedge i_clk) begin
        r_m_k  <= r_tab[{w_s, r_q[0] ? 5'd19 : 5'd20}][23:0];
        r_m_a  <= r_at[r_q[1]];
        r_m_lo <= r_m_k * $signed({1'b0, r_m_a[16:0]});
        r_m_hi <= r_m_k * $signed(r_m_a[41:17]);
        r_m_p  <= (67'(r_m_hi) <<< 17) + 67'(r_m_lo);
        if (r_q[3]) r_mx <= w_m_sum[66:36];
        if (r_q[4]) r_my <= w_m_sum[66:36];
    end

    //-----------------------------------------------------------------------------------
    // Clock 5: outside the map (4.7)
    //-----------------------------------------------------------------------------------
    wire  w_wide = |w_p.pages, w_high = &w_p.pages;
    logic w_out, w_out512;
    always_comb begin
        w_out512 = (|r_mx[30:9]) || (|r_my[30:9]);
        if (w_p.bitmap)
            w_out = w_out512 || (r_my[8] && !w_p.bm_high);
        else
            w_out = (|r_mx[30:12]) || (r_mx[11] && !w_wide) ||
                    (|r_my[30:12]) || (r_my[11] && !w_high);
    end
    logic [11:0] r_x, r_y;
    logic        r_none, r_over;                // nothing there; the over pattern
    always_ff @(posedge i_clk)
        if (r_q[5]) begin
            r_x    <= r_mx[11:0];
            r_y    <= r_my[11:0];
            r_none <= (w_over == 2'd3) ? w_out512 : (w_over == 2'd2) && w_out;
            r_over <= (w_over == 2'd1) && w_out && !w_p.bitmap;
        end

    //-----------------------------------------------------------------------------------
    // Clock 6: the pattern name's address, on a map of 4 x 4 planes (4.6-4.8)
    //-----------------------------------------------------------------------------------
    logic [18:0] w_pn_adr;
    always_comb begin
        logic [1:0]  px, py;                    // the plane
        logic [15:0] map;
        logic [8:0]  page;
        logic [5:0]  cx, cy;
        px   = w_wide ? r_x[11:10] : r_x[10:9];
        py   = w_high ? r_y[11:10] : r_y[10:9];
        map  = r16(9'h050 + {4'd0, w_s, py, px[1], 1'b0});
        page = {w_p.ofs, px[0] ? map[13:8] : map[5:0]};
        if (w_wide) page[0] = r_x[9];
        if (w_high) page[1] = r_y[9];
        cx = r_x[8:3];
        cy = r_y[8:3];
        case ({w_p.pnc[15], w_p.big})
            2'b10:   w_pn_adr = {page[5:0], cy, cx, 1'b0};
            2'b00:   w_pn_adr = {page[4:0], cy, cx, 2'b00};
            2'b11:   w_pn_adr = {page[7:0], cy[5:1], cx[5:1], 1'b0};
            default: w_pn_adr = {page[6:0], cy[5:1], cx[5:1], 2'b00};
        endcase
    end
    logic        r_pn_ok;                       // the name comes from VRAM; its place there
    logic [2:0]  r_pn_at;
    name_t       r_name;
    logic        r_there;                       // there is a name, or none is needed
    always_ff @(posedge i_clk) begin
        if (r_q[6]) begin
            r_pn_ok <= (use_of(w_pn_adr[18:17]) == 2'd2);
            r_pn_at <= {w_pn_adr[18:17], w_pn_adr[1]};
        end
        if (r_q[9]) begin
            r_name  <= r_over ? short_name(w_p, w_s ? w_ovpn[15:0] : w_ovpn[31:16])
                              : name_in(w_p, i_v_dat[r_pn_at[2:1]], r_pn_at[0]);
            r_there <= !r_none && (r_over || w_p.bitmap || r_pn_ok);
        end
    end

    //-----------------------------------------------------------------------------------
    // Clock 10: the dot's longword of character data (4.2-4.4, 4.10)
    //-----------------------------------------------------------------------------------
    wire  [2:0]  w_fx = r_x[2:0] ^ {3{r_name.hf && !w_p.bitmap}};       // in its cell
    logic [18:0] w_cg_adr;
    logic [2:0]  w_lw;
    always_comb begin
        logic [4:0]  row;                       // {cell of the character, line}
        logic [14:0] line;                      // the cell's place in a bitmap
        row  = {w_p.big && (r_y[3] ^ r_name.vf), w_p.big && (r_x[3] ^ r_name.hf),
                r_y[2:0] ^ {3{r_name.vf}}};
        line = {r_y[8] && w_p.bm_high, r_y[7:0], r_x[8:3]};
        case (w_p.l2)
            2'd0:    w_lw = 3'd0;
            2'd1:    w_lw = {2'd0, w_fx[2]};
            2'd2:    w_lw = {1'd0, w_fx[2:1]};
            default: w_lw = w_fx;
        endcase
        if (w_p.bitmap) begin
            w_cg_adr = 19'(line) << (3'd2 + 3'(w_p.l2));
            w_cg_adr[18:17] = w_cg_adr[18:17] + w_p.ofs[1:0];
        end else
            w_cg_adr = {r_name.num[13:0], 5'd0} + (19'(row) << (3'd2 + 3'(w_p.l2)));
        w_cg_adr[4:2] = w_cg_adr[4:2] | w_lw;
    end

    logic        r_cg_ok, r_d_ok;
    logic [1:0]  r_cg_b;
    logic [2:0]  r_cg_x, r_d_x, r_cg_h, r_d_h;
    name_t       r_d_nm;
    logic [31:0] r_d;
    always_ff @(posedge i_clk) begin
        if (r_q[10]) begin
            r_cg_ok <= r_there && (use_of(w_cg_adr[18:17]) == 2'd3);
            r_cg_b  <= w_cg_adr[18:17];
            r_cg_x  <= w_fx;
        end
        if (r_q[7]) r_cg_h <= r_h;              // before the next dot can come
        if (r_q[13]) begin
            r_d    <= i_v_dat[r_cg_b];
            r_d_ok <= r_cg_ok;
            r_d_x  <= r_cg_x;
            r_d_h  <= r_cg_h;
            r_d_nm <= r_name;
        end
    end

    // Clock 14: the dot
    dot_t w_dot;
    logic w_seen;
    assign {w_seen, w_dot} = dot_in(w_p, RBG0, r_d, r_d_x,
                                    w_p.bitmap ? {w_p.bmpal, 4'd0} : r_d_nm.pal,
                                    w_p.bitmap ? w_p.bmpr : r_d_nm.pr,
                                    w_p.bitmap ? w_p.bmcc : r_d_nm.cc);
    (* ram_style = "distributed" *) logic [$bits(dot_t):0] r_ring [8];
    always_ff @(posedge i_clk) begin
        if (r_q[14]) r_ring[r_d_h] <= {w_seen && r_d_ok, w_dot};
        {o_ok, o_dot} <= r_ring[i_h];
        if (!w_bgon[4] || w_p.colors > 3'd4) o_ok <= 1'b0;
    end

    //-----------------------------------------------------------------------------------
    // The address for the caller's register
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_adr   = w_t_adr;
        o_adr_v = w_t_go;
        if (r_q[6]) begin
            o_adr   = w_pn_adr[18:2];
            o_adr_v = (use_of(w_pn_adr[18:17]) == 2'd2);
        end
        if (r_q[10]) begin
            o_adr   = w_cg_adr[18:2];
            o_adr_v = (use_of(w_cg_adr[18:17]) == 2'd3);
        end
    end

    wire unused = &{1'b0, i_reg, w_ramctl, w_bgon, w_mzctl, w_sfsel, w_sfcode, w_chctlb,
                    w_bmpnb, w_plsz, w_mpofr, w_rpmd, w_rprctl, w_rpta, w_craofb, w_sfprmd,
                    w_ccctl, w_sfccmd, w_prir, w_p, w_t_m, w_t_u, w_t_v, w_t_t, w_m_sum[35:0],
                    w_pn_adr[0], w_cg_adr[1:0], r_name, r_d_nm};
endmodule
`default_nettype wire
