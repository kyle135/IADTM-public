//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_rdot.sv
//  Module:      ss_vdp2_rdot
//  Description:
//      The dots of one rotated plane of VDP2 (Saturn Gate 8 steps 4 and 5, doc/SS_GATE8.md),
//      from what ss_vdp2_rot works out for each line. Chapter 6 of the VDP2 User's Manual,
//      section numbers below. SECOND = 0 is RBG0, 1 is RBG1.
//
//      A dot starts with i_kick, once a dot clock (8 clocks or more), some dots ahead of the
//      picture. r_q[k] is the k-th clock after it:
//        1       which parameters: A, B, or by the parameter window (i_swap; RPMD mode 3)
//        C       the coefficient's address: C is 2 for RBG0, 3 for RBG1, so that both may
//                use one bank, or colour RAM (6.4)
//        7       the coefficient: the scale or Xp, transparent, or the change to B (mode 2)
//        8-12    X = kx (Xsp + dX h) + Xp, Y alike, whole dots rounded down
//        13      the screen over process (4.7)
//        14, 17  the pattern name's address, its data
//        18, 21  the character's address, its data
//        22      the dot, into a ring of eight, where the picture finds it
//      Each kind of data has VRAM banks to itself (6.2), so these reads never meet. Data in
//      a bank of another kind is not read, and the dot is transparent.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2_rdot
    import ss_vdp2_pkg::*;
#(  parameter bit SECOND = 1'b0)
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire  [127:0][31:0] i_reg,           // The register area, by longword
    input  wire  plane_t  i_p,                  // The plane; its size and map offset are not used
    input  wire           i_both,               // RBG1 is shown
    // The line, for parameters A and B
    input  wire           i_load,               // Before the first dot
    input  wire           i_kick,               // A dot starts
    input  wire           i_swap,               // It is in the parameter window
    input  wire  signed [1:0][1:0][41:0] i_beg, // [B][Y]: Xsp, 20 fraction bits
    input  wire  signed [1:0][1:0][27:0] i_stp, // dX
    input  wire  signed [1:0][1:0][41:0] i_view, // Xp
    input  wire  [1:0][1:0][23:0] i_k,          // kx, 16 fraction bits
    input  wire  [1:0][27:0] i_ka,              // The coefficient's address, 10 fraction bits,
    input  wire  signed [1:0][19:0] i_dka,      // and its step
    input  wire  [1:0]    i_by_dot,             // A coefficient a dot; else the line's:
    input  wire  [1:0][32:0] i_line_c,          // {lower half, longword}
    // Memory: an address by the caller's register; VRAM's data is here 3 clocks later,
    // colour RAM's 2 clocks
    output logic [3:0]    o_adr_v,              // by bank
    output logic [3:0][14:0] o_adr,
    input  wire  [3:0][31:0] i_v_dat,
    output logic          o_c_v,
    output logic [9:0]    o_c_adr,
    input  wire  [31:0]   i_c_dat,
    // The picture: the dot at place i_h of the line, a clock later
    input  wire  [2:0]    i_h,
    output logic          o_ok,                 // Not transparent
    output dot_t          o_dot,
    output logic [7:0]    o_lc                  // {valid, line colour bits of a coefficient}
);
    function automatic logic [15:0] r16(input logic [8:0] a);
        r16 = a[1] ? i_reg[a[8:2]][15:0] : i_reg[a[8:2]][31:16];
    endfunction
    wire [15:0] w_ramctl = r16(9'h00E);
    wire [15:0] w_plsz   = r16(9'h03A);
    wire [15:0] w_mpofr  = r16(9'h03E);
    wire [15:0] w_ktctl  = r16(9'h0B4);
    wire [15:0] w_ktaof  = r16(9'h0B6);
    wire [31:0] w_ovpn   = i_reg[7'h2E];
    wire [1:0]  w_mode   = SECOND ? 2'd1 : i_reg[7'h2C][17:16];     // RPMD (6.3)

    // What a VRAM bank is for (6.2): 1 coefficients, 2 pattern names, 3 character data.
    // With RBG1 on, VRAM-B is its own: names in B1, characters in B0
    function automatic logic [1:0] use_of(input logic [1:0] bank);
        logic [1:0] b;
        b      = {bank[1], bank[0] && w_ramctl[8 + bank[1]]};
        use_of = (i_both && bank[1]) ? 2'd0 : w_ramctl[{b, 1'b0} +: 2];
    endfunction
    function automatic logic has(input logic [1:0] bank, input logic [1:0] kind);
        has = (SECOND && kind != 2'd1) ? bank == {1'b1, kind == 2'd2} : use_of(bank) == kind;
    endfunction

    //-----------------------------------------------------------------------------------
    // The dot's clocks and what steps on with the dots
    //-----------------------------------------------------------------------------------
    localparam int C = SECOND ? 3 : 2;
    logic [22:0]         r_q;
    logic [2:0]          r_h, r_h1, r_h2;       // the dot's place in the ring, as it goes
    logic signed [41:0]  r_at [2][2];           // [B][Y]: Xsp + dX h
    logic [27:0]         r_ka [2];
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_q <= '0;
        else          r_q <= {r_q[21:0], i_kick};
        if (i_kick)  r_h <= r_h + 3'd1;
        if (r_q[7])  r_h1 <= r_h;               // before the next dot has come
        if (r_q[14]) r_h2 <= r_h1;
        for (int s = 0; s < 2; s++) begin
            if (r_q[C]) r_ka[s] <= r_ka[s] + 28'($signed(i_dka[s]));
            if (r_q[9])
                for (int k = 0; k < 2; k++) r_at[s][k] <= r_at[s][k] + 42'($signed(i_stp[s][k]));
        end
        if (i_load) begin
            r_h <= '1;
            for (int s = 0; s < 2; s++) begin
                r_ka[s] <= i_ka[s];
                for (int k = 0; k < 2; k++) r_at[s][k] <= i_beg[s][k];
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // The coefficient (6.4)
    //-----------------------------------------------------------------------------------
    logic        r_s0;                          // the parameters it is read for
    wire  [4:0]  w_kt     = r_s0 ? w_ktctl[12:8] : w_ktctl[4:0];
    wire  [17:0] w_ka     = r_ka[r_s0][27:10];
    wire  [2:0]  w_kofs   = r_s0 ? w_ktaof[10:8] : w_ktaof[2:0];
    wire         w_k_cram = w_ramctl[15];
    logic [16:0] w_k_adr;                       // VRAM, by longword
    assign w_k_adr = w_kt[1] ? {w_kofs[1:0], 15'd0} + w_ka[17:1] : {w_kofs[0], 16'd0} + w_ka[16:0];
    assign o_c_v   = r_q[C] && w_k_cram && i_by_dot[r_s0] && w_kt[0];
    assign o_c_adr = {1'b1, w_kt[1] ? w_ka[9:1] : w_ka[8:0]};
    wire         w_k_v    = r_q[C] && !w_k_cram && i_by_dot[r_s0] && w_kt[0] && has(w_k_adr[16:15], 2'd1);
    logic        r_c_ok, r_c_half;              // it can be read; which word
    logic [1:0]  r_c_b;
    logic [31:0] r_c;
    always_ff @(posedge i_clk) begin
        if (r_q[1]) r_s0 <= (w_mode == 2'd3) ? i_swap : w_mode[0];
        if (r_q[C]) begin
            r_c_ok   <= !i_by_dot[r_s0] || w_k_cram || has(w_k_adr[16:15], 2'd1);
            r_c_half <= i_by_dot[r_s0] ? w_ka[0] : i_line_c[r_s0][32];
            r_c_b    <= w_k_adr[16:15];
            r_c      <= i_line_c[r_s0][31:0];
        end
        if (r_q[C + 2] && i_by_dot[r_s0] &&  w_k_cram) r_c <= i_c_dat;
        if (r_q[C + 3] && i_by_dot[r_s0] && !w_k_cram) r_c <= i_v_dat[r_c_b];
    end

    // Clock 7: {top bit, value with 16 fraction bits} of a coefficient
    function automatic logic [32:0] coef(input logic [4:0] kt, input logic [31:0] d, input logic half);
        logic [15:0] w;
        w = half ? d[15:0] : d[31:16];
        case ({kt[1], kt[3:2] == 2'd3})
            2'b11:   coef = {w[15], {3{w[14]}}, w[14:0], 14'd0};
            2'b10:   coef = {w[15], {11{w[14]}}, w[14:0], 6'd0};
            2'b01:   coef = {d[31], d[23:0], 8'd0};
            default: coef = {d[31], {8{d[23]}}, d[23:0]};
        endcase
    endfunction
    wire  [32:0] w_c0     = coef(w_kt, r_c, r_c_half);
    wire  [32:0] w_c1     = coef(w_ktctl[12:8], i_line_c[1][31:0], i_line_c[1][32]);
    wire         w_to_b   = (w_mode == 2'd2) && w_kt[0] && r_c_ok && w_c0[32];
    wire  [4:0]  w_kt1    = w_to_b ? w_ktctl[12:8] : w_kt;
    wire  [32:0] w_c      = w_to_b ? w_c1 : w_c0;
    logic        r_s, r_none0;                  // the dot's parameters; it is transparent
    logic        r_use, r_use_x, r_use_y, r_use_p;      // where the value goes
    logic signed [31:0] r_val;
    logic [7:0]  r_lring [8];
    always_ff @(posedge i_clk)
        if (r_q[7]) begin
            r_s     <= r_s0 || w_to_b;
            r_none0 <= w_kt[0] && (!r_c_ok || (w_c[32] && w_kt1[0]));
            r_val   <= w_c[31:0];
            r_use   <= w_kt1[0];
            r_use_x <= w_kt1[0] && !w_kt1[3];
            r_use_y <= w_kt1[0] && !w_kt1[2];
            r_use_p <= w_kt1[0] && (&w_kt1[3:2]);
            r_lring[r_h] <= {w_kt[0] && w_kt[4] && !w_kt[1] && r_c_ok, r_c[30:24]};
        end

    //-----------------------------------------------------------------------------------
    // Where the dot is on the map: k times it, in two parts. Clocks 8 and 9 the factors,
    // then the parts, the sum, and with Xp the whole dots
    //-----------------------------------------------------------------------------------
    logic signed [23:0]  r_m_k;
    logic signed [41:0]  r_m_a, w_view;
    logic signed [41:0]  r_m_lo;
    logic signed [48:0]  r_m_hi;
    logic signed [66:0]  r_m_p;
    logic signed [66:0]  w_m_sum;
    logic signed [30:0]  r_mx, r_my;            // whole dots, any size
    assign w_view  = (r_use_p && !r_q[12]) ? 42'(r_val) <<< 4 : i_view[r_s][r_q[12]];
    assign w_m_sum = r_m_p + (67'(w_view) <<< 16);
    always_ff @(posedge i_clk) begin
        r_m_k  <= (r_q[9] ? r_use_y : r_use_x) ? r_val[23:0] : i_k[r_s][r_q[9]];
        r_m_a  <= r_at[r_s][r_q[9]];
        r_m_lo <= r_m_k * $signed({1'b0, r_m_a[16:0]});
        r_m_hi <= r_m_k * $signed(r_m_a[41:17]);
        r_m_p  <= (67'(r_m_hi) <<< 17) + 67'(r_m_lo);
        if (r_q[11]) r_mx <= w_m_sum[66:36];
        if (r_q[12]) r_my <= w_m_sum[66:36];
    end

    //-----------------------------------------------------------------------------------
    // Clock 13: outside the map (4.7)
    //-----------------------------------------------------------------------------------
    logic [1:0]  w_pages, w_over;
    logic        w_wide, w_high, w_out, w_out512;
    always_comb begin
        w_pages  = r_s ? w_plsz[13:12] : w_plsz[9:8];
        w_over   = r_s ? w_plsz[15:14] : w_plsz[11:10];
        w_wide   = |w_pages;
        w_high   = &w_pages;
        w_out512 = (|r_mx[30:9]) || (|r_my[30:9]);
        if (i_p.bitmap)
            w_out = w_out512 || (r_my[8] && !i_p.bm_high);
        else
            w_out = (|r_mx[30:12]) || (r_mx[11] && !w_wide) ||
                    (|r_my[30:12]) || (r_my[11] && !w_high);
    end
    logic [11:0] r_x, r_y;
    logic        r_none, r_over;                // nothing there; the over pattern
    logic        r_t, r_wide, r_high;           // from here on: B; the plane's size
    always_ff @(posedge i_clk)
        if (r_q[13]) begin
            r_x    <= r_mx[11:0];
            r_y    <= r_my[11:0];
            r_none <= r_none0 || ((w_over == 2'd3) ? w_out512 : (w_over == 2'd2) && w_out);
            r_over <= (w_over == 2'd1) && w_out && !i_p.bitmap;
            r_t    <= r_s;
            r_wide <= w_wide;
            r_high <= w_high;
        end
    wire [2:0]   w_ofs = r_t ? w_mpofr[6:4] : w_mpofr[2:0];

    //-----------------------------------------------------------------------------------
    // Clock 14: the pattern name's address, on a map of 4 x 4 planes (4.6-4.8)
    //-----------------------------------------------------------------------------------
    logic [18:0] w_pn_adr;
    always_comb begin
        logic [1:0]  px, py;                    // the plane
        logic [15:0] map;
        logic [8:0]  page;
        logic [5:0]  cx, cy;
        px   = r_wide ? r_x[11:10] : r_x[10:9];
        py   = r_high ? r_y[11:10] : r_y[10:9];
        map  = r16(9'h050 + {4'd0, r_t, 4'd0} + {5'd0, py, px[1], 1'b0});
        page = {w_ofs, px[0] ? map[13:8] : map[5:0]};
        if (r_wide) page[0] = r_x[9];
        if (r_high) page[1] = r_y[9];
        cx = r_x[8:3];
        cy = r_y[8:3];
        case ({i_p.pnc[15], i_p.big})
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
        if (r_q[14]) begin
            r_pn_ok <= has(w_pn_adr[18:17], 2'd2);
            r_pn_at <= {w_pn_adr[18:17], w_pn_adr[1]};
        end
        if (r_q[17]) begin
            r_name  <= r_over ? short_name(i_p, r_t ? w_ovpn[15:0] : w_ovpn[31:16])
                              : name_in(i_p, i_v_dat[r_pn_at[2:1]], r_pn_at[0]);
            r_there <= !r_none && (r_over || i_p.bitmap || r_pn_ok);
        end
    end

    //-----------------------------------------------------------------------------------
    // Clock 18: the dot's longword of character data (4.2-4.4, 4.10)
    //-----------------------------------------------------------------------------------
    wire  [2:0]  w_fx = r_x[2:0] ^ {3{r_name.hf && !i_p.bitmap}};       // in its cell
    logic [18:0] w_cg_adr;
    logic [2:0]  w_lw;
    always_comb begin
        logic [4:0]  row;                       // {cell of the character, line}
        logic [14:0] line;                      // the cell's place in a bitmap
        row  = {i_p.big && (r_y[3] ^ r_name.vf), i_p.big && (r_x[3] ^ r_name.hf),
                r_y[2:0] ^ {3{r_name.vf}}};
        line = {r_y[8] && i_p.bm_high, r_y[7:0], r_x[8:3]};
        case (i_p.l2)
            2'd0:    w_lw = 3'd0;
            2'd1:    w_lw = {2'd0, w_fx[2]};
            2'd2:    w_lw = {1'd0, w_fx[2:1]};
            default: w_lw = w_fx;
        endcase
        if (i_p.bitmap) begin
            w_cg_adr = 19'(line) << (3'd2 + 3'(i_p.l2));
            w_cg_adr[18:17] = w_cg_adr[18:17] + w_ofs[1:0];
        end else
            w_cg_adr = {r_name.num[13:0], 5'd0} + (19'(row) << (3'd2 + 3'(i_p.l2)));
        w_cg_adr[4:2] = w_cg_adr[4:2] | w_lw;
    end

    logic        r_cg_ok, r_d_ok;
    logic [1:0]  r_cg_b;
    logic [2:0]  r_cg_x, r_d_x;
    name_t       r_d_nm;
    logic [31:0] r_d;
    always_ff @(posedge i_clk) begin
        if (r_q[18]) begin
            r_cg_ok <= r_there && has(w_cg_adr[18:17], 2'd3);
            r_cg_b  <= w_cg_adr[18:17];
            r_cg_x  <= w_fx;
        end
        if (r_q[21]) begin
            r_d    <= i_v_dat[r_cg_b];
            r_d_ok <= r_cg_ok;
            r_d_x  <= r_cg_x;
            r_d_nm <= r_name;
        end
    end

    // Clock 22: the dot
    dot_t w_dot;
    logic w_seen;
    assign {w_seen, w_dot} = dot_in(i_p, SECOND ? 3'd0 : RBG0, r_d, r_d_x,
                                    i_p.bitmap ? {i_p.bmpal, 4'd0} : r_d_nm.pal,
                                    i_p.bitmap ? i_p.bmpr : r_d_nm.pr,
                                    i_p.bitmap ? i_p.bmcc : r_d_nm.cc);
    (* ram_style = "distributed" *) logic [$bits(dot_t):0] r_ring [8];
    always_ff @(posedge i_clk) begin
        if (r_q[22]) r_ring[r_h2] <= {w_seen && r_d_ok, w_dot};
        {o_ok, o_dot} <= r_ring[i_h];
        o_lc          <= r_lring[i_h];
    end

    //-----------------------------------------------------------------------------------
    // The addresses, each in a bank of its kind
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_adr_v = '0;
        o_adr   = '0;
        if (w_k_v) begin
            o_adr_v[w_k_adr[16:15]] = 1'b1;
            o_adr[w_k_adr[16:15]]   = w_k_adr[14:0];
        end
        if (r_q[14] && has(w_pn_adr[18:17], 2'd2)) begin
            o_adr_v[w_pn_adr[18:17]] = 1'b1;
            o_adr[w_pn_adr[18:17]]   = w_pn_adr[16:2];
        end
        if (r_q[18] && has(w_cg_adr[18:17], 2'd3)) begin
            o_adr_v[w_cg_adr[18:17]] = 1'b1;
            o_adr[w_cg_adr[18:17]]   = w_cg_adr[16:2];
        end
    end

    wire unused = &{1'b0, i_reg, i_p, w_ramctl, w_plsz, w_mpofr, w_ktctl, w_ktaof, r_use, r_ka[0][9:0],
                    r_ka[1][9:0], w_m_sum[35:0], w_pn_adr[0], w_cg_adr[1:0], r_name, r_d_nm};
endmodule
`default_nettype wire
