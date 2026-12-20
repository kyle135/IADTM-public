//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_scroll.sv
//  Module:      ss_vdp2_scroll
//  Description:
//      VDP2's picture (Saturn Gate 5 step 3, doc/SS_GATE5.md): the scroll planes
//      NBG0-NBG3, their priority, the back screen and the colour RAM read, from the
//      VDP2 User's Manual (section numbers below).
//
//      One set of hardware serves the four planes and the four VRAM banks in turn. It
//      needs 8 fabric clocks or more from one i_ce_dot to the next; r_ph[k] marks the
//      k-th clock of a dot.
//
//      THE UNIT is a "cell": 8 dots of one line of a plane, whatever its format. Its
//      number is X / 8. It needs 1, 2, 4 or 8 longwords of character data (3.3).
//
//      THE FETCH follows the VRAM cycle patterns. A cycle is eight dots, T0-T7, and in
//      each dot every bank does the one access its pattern names:
//        cycle k      a plane's pattern name reads, for the next 1, 2 or 4 cells
//                     (by its reduction setting)
//        cycle k + 1  the same cells' character reads
//        cycle k + 2  the cells are ready to show
//      so the order of the slots in a cycle never matters. A bank's i-th read of a kind
//      for a plane fetches the i-th item, if that item is in that bank; and a bank that
//      does not have all the reads the plane needs gives nothing, as in vdp2_ref.py.
//      The three cycles before a line fill the buffer; a magnified plane skips a cycle
//      when it is far enough ahead.
//        clocks 0-3   bank b's command, and the cell it is for
//        next         the VRAM address (the pattern name, or the character data)
//        3 later      the data: to the pattern name store, or to the character buffer
//
//      THE PICTURE, for each dot:
//        clocks 0-3   plane n's dot: its cell's palette and flip, the longword from the
//                     buffer, the dot's code, then its place by priority
//                     (the highest two are kept)
//        clocks 7-10  their two colours, from colour RAM or the dots themselves
//        clock 11     colour calculation (12.1)
//        clock 12     colour offset (13), then the dot to the output
//      X and Y are 11.8 fixed point; a plane repeats, so nothing above matters.
//
//      BEFORE EACH LINE, 32 dots before its first dot (i_setup), the line scroll table
//      (5.3) and the back screen table are read, and the line's X, Y and X step are
//      worked out. So register writes up to then count for the line.
//
//      THE SPRITE LAYER (Gate 6 step 6, doc/SS_GATE6.md; chapter 9): VDP1's dot at the
//      screen's place, from its line buffer (i_spr_*: the dot asked for in clock 1, its
//      data in clock 3). In clock 4 it is decoded by SPCTL's sprite type into priority,
//      colour calculation ratio and colour, or RGB; 0, priority 0 and the normal shadow
//      code are not shown. From clock 7 it goes above the two highest planes whose
//      priority is not higher than its own (the sprite first among equals, table 11.1),
//      and colour calculation takes its condition (9.2) and ratio.
//
//      Not here yet: the features of Gate 8 (the sprite window and shadows among them).
//  Date:        2026-12-20 (Gate 6 step 6: the sprite layer)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2_scroll
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_dot,             // Dot clock enable
    input  wire  [127:0][31:0] i_reg,           // The register area, by longword
    // The screen, for the dot that i_ce_dot ends
    input  wire           i_setup,              // With i_ce_dot: prepare line i_vnext
    input  wire  [7:0]    i_vnext,
    input  wire           i_fetch,              // The picture reads VRAM in this dot
    input  wire           i_cycle,              // With i_ce_dot: a cycle starts after it
    input  wire  [2:0]    i_slot,               // T0-T7
    input  wire           i_act,                // A dot of the picture
    input  wire           i_hs,
    input  wire           i_vs,
    input  wire  [3:0]    i_show,               // The planes that can be shown (4.5)
    input  wire  [8:0]    i_hdot,               // The dot's place on its line and the
    input  wire           i_line0,              // line's lowest bit, as i_act
    // The sprite layer: VDP1's line buffer, the data two clocks after the address
    output logic          o_spr_half,           // The line's lowest bit
    output logic [8:0]    o_spr_x,
    input  wire  [15:0]   i_spr_dat,
    input  wire           i_spr_b8,             // 8 bits a dot (in i_spr_dat[7:0])
    // Memory: address in, data two clocks later
    output logic [3:0][14:0] o_v_adr,
    input  wire  [3:0][31:0] i_v_dat,
    output logic [9:0]    o_c_adr,
    input  wire  [31:0]   i_c_dat,
    // Video
    output logic          o_pix_ce,
    output logic [7:0]    o_r,
    output logic [7:0]    o_g,
    output logic [7:0]    o_b,
    output logic          o_hs,
    output logic          o_vs,
    output logic          o_de
);
    //-----------------------------------------------------------------------------------
    // The registers, by their byte offset in the manual
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] r16(input logic [8:0] a);
        r16 = a[1] ? i_reg[a[8:2]][15:0] : i_reg[a[8:2]][31:16];
    endfunction

    wire [15:0] w_tvmd   = r16(9'h000);
    wire [15:0] w_ramctl = r16(9'h00E);
    wire [15:0] w_bgon   = r16(9'h020);
    wire [15:0] w_chctla = r16(9'h028);
    wire [15:0] w_chctlb = r16(9'h02A);
    wire [15:0] w_bmpna  = r16(9'h02C);
    wire [15:0] w_plsz   = r16(9'h03A);
    wire [15:0] w_mpofn  = r16(9'h03C);
    wire [15:0] w_zmctl  = r16(9'h098);
    wire [15:0] w_craofa = r16(9'h0E4);
    wire [15:0] w_prina  = r16(9'h0F8);
    wire [15:0] w_prinb  = r16(9'h0FA);
    wire [1:0]  w_crmode = w_ramctl[13:12];

    typedef struct packed {                     // One plane's settings
        logic        big;                       // 2 x 2 cell characters
        logic        bitmap;
        logic        bm_wide, bm_high;          // 1024 dots wide; 512 lines high
        logic [2:0]  colors;                    // 0-4: 16, 256, 2048, 32768, 16.77 M
        logic [1:0]  l2;                        // log2 of the longwords in a cell
        logic [1:0]  r2;                        // log2 of the cells in a cycle
        logic        opaque;                    // "Transparent" codes are shown
        logic [1:0]  pages;                     // Plane size (4.7)
        logic [15:0] pnc;                       // Pattern name control (4.6)
        logic [2:0]  ofs;                       // Map offset: the bitmap's VRAM bank
        logic [2:0]  bmpal;                     // Bitmap palette
        logic [2:0]  craofs;                    // Colour RAM offset
        logic [2:0]  prio;
    } plane_t;

    plane_t [3:0] w_p;
    always_comb begin
        for (int n = 0; n < 4; n++) begin
            w_p[n]        = '0;
            w_p[n].opaque = w_bgon[8 + n];
            w_p[n].pages  = w_plsz[2*n +: 2];
            w_p[n].pnc    = r16(9'h030 + 9'(2*n));
            w_p[n].ofs    = w_mpofn[4*n +: 3];
            w_p[n].craofs = w_craofa[4*n +: 3];
            w_p[n].prio   = (n < 2) ? w_prina[8*(n % 2) +: 3] : w_prinb[8*(n % 2) +: 3];
        end
        for (int n = 0; n < 2; n++) begin
            w_p[n].big     = w_chctla[8*n];
            w_p[n].bitmap  = w_chctla[8*n + 1];
            w_p[n].bm_high = w_chctla[8*n + 2];
            w_p[n].bm_wide = w_chctla[8*n + 3];
            w_p[n].bmpal   = w_bmpna[8*n +: 3];
            w_p[n].r2      = w_zmctl[8*n + 1] ? 2'd2 : {1'b0, w_zmctl[8*n]};
            w_p[n+2].big    = w_chctlb[4*n];
            w_p[n+2].colors = {2'b00, w_chctlb[4*n + 1]};
        end
        w_p[0].colors = w_chctla[6:4];
        w_p[1].colors = {1'b0, w_chctla[13:12]};
        for (int n = 0; n < 4; n++)
            case (w_p[n].colors)
                3'd0:    w_p[n].l2 = 2'd0;
                3'd1:    w_p[n].l2 = 2'd1;
                3'd2, 3'd3: w_p[n].l2 = 2'd2;
                default: w_p[n].l2 = 2'd3;
            endcase
    end

    logic [12:0] r_ph;                          // r_ph[k]: the dot's k-th clock
    always_ff @(posedge i_clk)
        if (!i_rst_n) r_ph <= '0;
        else          r_ph <= {r_ph[11:0], i_ce_dot};
    wire       w_four = |r_ph[3:0];             // clocks 0-3, and which of them
    wire [1:0] w_k    = {r_ph[2] || r_ph[3], r_ph[1] || r_ph[3]};

    //-----------------------------------------------------------------------------------
    // Before each line, by r_su, the clock since i_setup:
    //   0-1    where plane 0's and 1's line scroll entries for the line start (5.3)
    //   2-7    read them: X, Y and X step of plane 0, then of plane 1
    //   8      read the back screen's colour (7.1)
    //   12-15  plane 0's to 3's X, Y and X step (5.1, 5.2)
    // Data comes three clocks after its address is chosen.
    //-----------------------------------------------------------------------------------
    localparam logic [4:0] SU_IDLE = 5'd31;
    logic [4:0]  r_su;
    logic [18:0] r_x  [4];                      // the next dot's X
    logic [10:0] r_y  [4];
    logic [10:0] r_dx [4];                      // 3.8
    logic [18:0] r_prod;
    logic [18:0] r_y0;
    logic [1:0]  r_su_n;                        // the plane r_prod and r_y0 are for
    logic        r_su_v;
    logic [17:0] r_back_adr;                    // word address
    logic [14:0] r_back;

    wire [15:0]  w_scrctl = r16(9'h09A);
    logic [1:0][2:0] w_ls_use;                  // the table has {X step, Y, X}
    logic [1:0][1:0] w_ls_int;                  // log2 of the lines an entry serves
    for (genvar g = 0; g < 2; g++) begin : g_ls
        assign w_ls_use[g] = w_scrctl[8*g + 1 +: 3];
        assign w_ls_int[g] = w_scrctl[8*g + 4 +: 2];
    end

    logic [16:0] r_ls_adr [2];                  // the next entry's longword address
    logic [26:8] r_ls_x [2], r_ls_y [2];        // what the table gave, or 0
    logic [18:8] r_ls_dx [2];
    logic [2:0]  r_su_rd1, r_su_rd2, r_su_rd3;  // a read on its way: {valid, its kind}
    logic [2:0]  r_su_pl;                       // its plane and its bank, as it goes
    logic [2:0][1:0] r_su_b;

    wire  [4:0]  w_rd_i   = r_su - 5'd2;        // 0-5: which entry
    wire         w_rd_on  = (r_su >= 5'd2) && (r_su < 5'd8);
    wire         w_rd_n   = (w_rd_i >= 5'd3);
    wire  [1:0]  w_rd_k   = w_rd_n ? 2'(w_rd_i - 5'd3) : w_rd_i[1:0];
    wire         w_rd_use = w_rd_on && w_ls_use[w_rd_n][w_rd_k];
    wire  [16:0] w_su_adr = (r_su == 5'd8) ? r_back_adr[17:1] : r_ls_adr[w_rd_n];
    wire  [31:0] w_su_dat = i_v_dat[r_su_b[2]];

    wire         w_su_run = (r_su[4:2] == 3'd3);            // clocks 12-15
    wire [1:0]   w_sn     = r_su[1:0];
    logic [18:0] w_x0, w_y0;
    logic [10:0] w_dx, w_dy;
    logic [7:0]  w_yn;                          // the lines that the Y step counts
    always_comb begin                           // plane w_sn's scroll and step
        w_dx = 11'h100;
        w_dy = 11'h100;
        w_yn = i_vnext;
        if (w_sn[1]) begin
            w_x0 = {w_sn[0] ? i_reg[7'h25][26:16] : i_reg[7'h24][26:16], 8'd0};
            w_y0 = {w_sn[0] ? i_reg[7'h25][10:0]  : i_reg[7'h24][10:0],  8'd0};
        end else begin
            w_x0 = (w_sn[0] ? i_reg[7'h20][26:8] : i_reg[7'h1C][26:8]) + r_ls_x[w_sn[0]];
            w_y0 = (w_sn[0] ? i_reg[7'h21][26:8] : i_reg[7'h1D][26:8]) + r_ls_y[w_sn[0]];
            w_dx = w_sn[0] ? i_reg[7'h22][18:8] : i_reg[7'h1E][18:8];
            w_dy = w_sn[0] ? i_reg[7'h23][18:8] : i_reg[7'h1F][18:8];
            if (w_ls_use[w_sn[0]][2]) w_dx = r_ls_dx[w_sn[0]];
            if (w_ls_use[w_sn[0]][1])           // from the line the entry was read for
                w_yn = i_vnext & ((8'd1 << w_ls_int[w_sn[0]]) - 8'd1);
        end
    end
    wire [18:0] w_y_sum = r_y0 + r_prod;

    logic [14:0] w_adr_lw;                      // the fetch's address (below)
    logic        r_a_v;
    logic [1:0]  r_a_b;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_su <= SU_IDLE; r_su_v <= 1'b0; r_su_rd1 <= '0; r_su_rd2 <= '0; r_su_rd3 <= '0;
        end else begin
            if (i_ce_dot && i_setup)  r_su <= '0;
            else if (r_su != SU_IDLE) r_su <= r_su + 5'd1;
            r_su_v   <= w_su_run;
            r_su_rd1 <= (r_su == 5'd8) ? 3'b111 : {w_rd_use, w_rd_k};       // kind 3: back
            r_su_rd2 <= r_su_rd1;
            r_su_rd3 <= r_su_rd2;
        end
        r_su_pl <= {r_su_pl[1:0], w_rd_n};
        r_su_b  <= {r_su_b[1:0], w_su_adr[16:15]};

        // the line scroll entries
        if (r_su[4:1] == 4'd0) begin
            automatic logic [7:0] entry;
            entry = i_vnext >> w_ls_int[r_su[0]];
            r_ls_adr[r_su[0]] <= (r_su[0] ? i_reg[7'h29][17:1] : i_reg[7'h28][17:1]) +
                17'(entry) * (17'(w_ls_use[r_su[0]][0]) + 17'(w_ls_use[r_su[0]][1]) +
                              17'(w_ls_use[r_su[0]][2]));
            r_ls_x[r_su[0]] <= '0;
            r_ls_y[r_su[0]] <= '0;
        end
        if (w_rd_use) r_ls_adr[w_rd_n] <= r_ls_adr[w_rd_n] + 17'd1;
        if (r_su_rd3[2])
            case (r_su_rd3[1:0])
                2'd0:    r_ls_x[r_su_pl[2]]  <= w_su_dat[26:8];
                2'd1:    r_ls_y[r_su_pl[2]]  <= w_su_dat[26:8];
                2'd2:    r_ls_dx[r_su_pl[2]] <= w_su_dat[18:8];
                default: r_back <= r_back_adr[0] ? w_su_dat[14:0] : w_su_dat[30:16];
            endcase

        // X, Y and the X step
        r_su_n <= w_sn;
        r_prod <= 19'(w_dy) * 19'(w_yn);       // widened first: a cast's inside is not
        r_y0   <= w_y0;
        if (r_su_v) r_y[r_su_n] <= w_y_sum[18:8];
        if (w_su_run) r_dx[w_sn] <= w_dx;
        r_back_adr <= {i_reg[7'h2B][17:0]} + (i_reg[7'h2B][31] ? 18'(i_vnext) : 18'd0);

        // the VRAM addresses: the fetch's, one bank at a time, and those above
        if (r_a_v) o_v_adr[r_a_b] <= w_adr_lw;
        if (w_rd_on || r_su == 5'd8) o_v_adr <= {4{w_su_adr[14:0]}};
    end

    //-----------------------------------------------------------------------------------
    // Which cells each plane reads in this cycle
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_next [4];                    // the next cell to ask for
    logic [7:0]  r_pn_c [4], r_cg_c [4];        // the first cell of this cycle's reads
    logic [3:0]  r_pn_go, r_cg_go;
    logic [3:0][15:0] r_pn_ok, r_cg_ok;         // by the cell's low four bits: its
                                                // pattern name, and its data, are here
    logic [3:0]  w_more;
    always_comb
        for (int n = 0; n < 4; n++)             // up to three cycles' cells ahead
            w_more[n] = (8'(r_next[n] - r_x[n][18:11]) <= (8'd3 << w_p[n].r2));

    // what the fetch pipe stores (below)
    logic        r_d_v, r_d_cg;
    logic [1:0]  r_d_n, r_d_b;
    logic [7:0]  r_d_c;
    logic [2:0]  r_d_lw;
    logic        r_d_half;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pn_go <= '0; r_cg_go <= '0; r_pn_ok <= '0; r_cg_ok <= '0;
        end else begin
            if (r_d_v && !r_d_cg) r_pn_ok[r_d_n][r_d_c[3:0]] <= 1'b1;
            if (r_d_v &&  r_d_cg) r_cg_ok[r_d_n][r_d_c[3:0]] <= 1'b1;
            if (w_su_run) begin
                r_next[w_sn] <= w_x0[18:11];
                r_pn_go <= '0;
                r_cg_go <= '0;
            end
            if (i_ce_dot && i_cycle)
                for (int n = 0; n < 4; n++) begin
                    r_cg_go[n] <= r_pn_go[n];
                    r_cg_c[n]  <= r_pn_c[n];
                    r_pn_go[n] <= w_more[n];
                    r_pn_c[n]  <= r_next[n];
                    if (w_more[n]) begin
                        r_next[n] <= r_next[n] + (8'd1 << w_p[n].r2);
                        for (int c = 0; c < 4; c++)
                            if (c < (1 << w_p[n].r2)) begin
                                r_pn_ok[n][4'(r_next[n][3:0] + 4'(c))] <= 1'b0;
                                r_cg_ok[n][4'(r_next[n][3:0] + 4'(c))] <= 1'b0;
                            end
                    end
                end
        end
    end

    //-----------------------------------------------------------------------------------
    // Fetch, first clock: bank w_k's command in this dot (3.3)
    //-----------------------------------------------------------------------------------
    logic [2:0]  w_f_i;                         // how many like it came before in the cycle
    logic [3:0]  w_f_all;                       // how many the cycle has
    logic [3:0]  w_f_cmd;
    logic        w_f_hit;
    logic [7:0]  w_f_c;
    logic [2:0]  w_f_lw;
    plane_t      w_fp;
    always_comb begin
        logic [31:0] cyc;
        logic [5:0]  need;
        cyc     = i_reg[7'h04 + 7'(w_ramctl[8 + w_k[1]] ? w_k : {w_k[1], 1'b0})];
        w_f_cmd = cyc[{~i_slot, 2'b00} +: 4];
        w_f_i   = '0;
        w_f_all = '0;
        for (int t = 0; t < 8; t++)
            if (cyc[28 - 4*t +: 4] == w_f_cmd) begin
                w_f_all = w_f_all + 4'd1;
                if (3'(t) < i_slot) w_f_i = w_f_i + 3'd1;
            end
        w_fp    = w_p[w_f_cmd[1:0]];
        need    = w_f_cmd[2] ? (6'd1 << (3'(w_fp.l2) + 3'(w_fp.r2))) : (6'd1 << w_fp.r2);
        w_f_lw  = w_f_i & 3'((4'd1 << w_fp.l2) - 4'd1);
        w_f_hit = !w_f_cmd[3] && (6'(w_f_all) >= need) && (6'(w_f_i) < need) &&
                  (w_f_cmd[2] ? r_cg_go[w_f_cmd[1:0]]
                              : (r_pn_go[w_f_cmd[1:0]] && !w_fp.bitmap));
        w_f_c   = w_f_cmd[2] ? r_cg_c[w_f_cmd[1:0]] + 8'(w_f_i >> w_fp.l2)
                             : r_pn_c[w_f_cmd[1:0]] + 8'(w_f_i);
    end

    logic        r_a_cg;
    logic [1:0]  r_a_n;
    logic [7:0]  r_a_c;
    logic [2:0]  r_a_lw;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_a_v <= 1'b0;
        else          r_a_v <= w_four && i_fetch && w_f_hit;
        r_a_cg <= w_f_cmd[2];
        r_a_n  <= w_f_cmd[1:0];
        r_a_b  <= w_k;
        r_a_c  <= w_f_c;
        r_a_lw <= w_f_lw;
    end

    //-----------------------------------------------------------------------------------
    // Second clock: the address
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // What a pattern name says (4.6)
        logic        vf, hf;
        logic [6:0]  pal;
        logic [14:0] num;
    } name_t;

    (* ram_style = "distributed" *) logic [23:0] r_names [64];  // name_t, by {plane, cell}

    plane_t      w_ap;
    logic [10:0] w_ay;
    name_t       w_an;
    logic [18:0] w_a_pn, w_a_cg, w_adr;
    assign w_ap = w_p[r_a_n];
    assign w_ay = r_y[r_a_n];
    assign w_an = name_t'(r_names[{r_a_n, r_a_c[3:0]}]);

    always_comb begin : pattern_name            // 4.7-4.9
        logic        wide, high;
        logic [1:0]  px, py, src;
        logic [2:0]  ofs;
        logic [15:0] map;
        logic [8:0]  page;
        logic [5:0]  cx, cy;
        wide = |w_ap.pages;
        high = &w_ap.pages;
        px   = {r_a_c[7] && wide, r_a_c[6]};
        py   = {w_ay[10] && (high || w_ap.r2[1]), w_ay[9]};
        // the quarter reduction: the map's lower half is the next-but-one plane's (4.9)
        src  = r_a_n;
        if (w_ap.r2[1] && !high && py[1]) src[1] = 1'b1;
        map  = r16(9'h040 + {5'd0, src, high ? py[1] : py[0], 1'b0});
        ofs  = w_mpofn[{src, 2'b00} +: 3];
        page = {ofs, (wide ? px[1] : px[0]) ? map[13:8] : map[5:0]};
        if (wide) page[0] = px[0];
        if (high) page[1] = py[0];
        cx = r_a_c[5:0];
        cy = w_ay[8:3];
        case ({w_ap.pnc[15], w_ap.big})
            2'b10:   w_a_pn = {page[5:0], cy, cx, 1'b0};
            2'b00:   w_a_pn = {page[4:0], cy, cx, 2'b00};
            2'b11:   w_a_pn = {page[7:0], cy[5:1], cx[5:1], 1'b0};
            default: w_a_pn = {page[6:0], cy[5:1], cx[5:1], 2'b00};
        endcase
    end

    always_comb begin : character_data          // 4.2-4.4, 4.10
        logic [4:0]  row;                       // {cell of the character, line}
        logic [15:0] line;                      // the cell's place in a bitmap
        row  = {w_ap.big && (w_ay[3] ^ w_an.vf), w_ap.big && (r_a_c[0] ^ w_an.hf),
                w_ay[2:0] ^ {3{w_an.vf}}};
        line = w_ap.bm_wide ? {w_ay[8] && w_ap.bm_high, w_ay[7:0], r_a_c[6:0]}
                            : {1'b0, w_ay[8] && w_ap.bm_high, w_ay[7:0], r_a_c[5:0]};
        if (w_ap.bitmap) begin
            w_a_cg = 19'(line) << (3'd2 + 3'(w_ap.l2));
            w_a_cg[18:17] = w_a_cg[18:17] + w_ap.ofs[1:0];
        end else
            w_a_cg = {w_an.num[13:0], 5'd0} + (19'(row) << (3'd2 + 3'(w_ap.l2)));
        w_a_cg[4:2] = w_a_cg[4:2] | r_a_lw;
    end

    assign w_adr    = r_a_cg ? w_a_cg : w_a_pn;
    assign w_adr_lw = w_adr[16:2];

    // only the bank that holds the address reads it; and a cell whose pattern name
    // did not come has no character data
    wire w_a_hit = r_a_v && (w_adr[18:17] == r_a_b) &&
                   (!r_a_cg || w_ap.bitmap || r_pn_ok[r_a_n][r_a_c[3:0]]);

    logic [1:0]       r_bc_v, r_bc_cg, r_bc_half;   // two clocks for the memory
    logic [1:0][1:0]  r_bc_n, r_bc_b;
    logic [1:0][7:0]  r_bc_c;
    logic [1:0][2:0]  r_bc_lw;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_bc_v <= '0; r_d_v <= 1'b0;
        end else begin
            r_bc_v <= {r_bc_v[0], w_a_hit};
            r_d_v  <= r_bc_v[1];
        end
        r_bc_cg   <= {r_bc_cg[0], r_a_cg};       r_d_cg   <= r_bc_cg[1];
        r_bc_half <= {r_bc_half[0], w_adr[1]};   r_d_half <= r_bc_half[1];
        r_bc_n    <= {r_bc_n[0], r_a_n};         r_d_n    <= r_bc_n[1];
        r_bc_b    <= {r_bc_b[0], r_a_b};         r_d_b    <= r_bc_b[1];
        r_bc_c    <= {r_bc_c[0], r_a_c};         r_d_c    <= r_bc_c[1];
        r_bc_lw   <= {r_bc_lw[0], r_a_lw};       r_d_lw   <= r_bc_lw[1];
    end

    //-----------------------------------------------------------------------------------
    // The data: a pattern name (4.6) or a longword of dots
    //-----------------------------------------------------------------------------------
    wire [31:0] w_d_dat = i_v_dat[r_d_b];
    name_t      w_d_name;
    always_comb begin
        plane_t      p;
        logic [15:0] d;
        p = w_p[r_d_n];
        d = r_d_half ? w_d_dat[15:0] : w_d_dat[31:16];
        if (!p.pnc[15])                                         // two words
            w_d_name = '{vf: w_d_dat[31], hf: w_d_dat[30], pal: w_d_dat[22:16],
                         num: w_d_dat[14:0]};
        else begin                                              // one, and the supplement
            w_d_name.vf  = d[11] && !p.pnc[14];
            w_d_name.hf  = d[10] && !p.pnc[14];
            w_d_name.pal = (p.colors == 3'd0) ? {p.pnc[7:5], d[15:12]} : {d[14:12], 4'd0};
            case ({p.big, p.pnc[14]})
                2'b00:   w_d_name.num = {p.pnc[4:0], d[9:0]};
                2'b01:   w_d_name.num = {p.pnc[4:2], d[11:0]};
                2'b10:   w_d_name.num = {p.pnc[4:2], d[9:0], p.pnc[1:0]};
                default: w_d_name.num = {p.pnc[4],   d[11:0], p.pnc[1:0]};
            endcase
        end
    end

    // The character buffer: 32 longwords a plane, by cell and longword
    function automatic logic [4:0] place(input logic [1:0] l2, input logic [7:0] c,
                                         input logic [2:0] lw);
        case (l2)
            2'd0:    place = c[4:0];
            2'd1:    place = {c[3:0], lw[0]};
            2'd2:    place = {c[2:0], lw[1:0]};
            default: place = {c[1:0], lw};
        endcase
    endfunction

    (* ram_style = "distributed" *) logic [31:0] r_chars [128];     // {plane, place}
    always_ff @(posedge i_clk) begin
        if (r_d_v && !r_d_cg) r_names[{r_d_n, r_d_c[3:0]}] <= w_d_name;
        if (r_d_v &&  r_d_cg) r_chars[{r_d_n, place(w_p[r_d_n].l2, r_d_c, r_d_lw)}] <= w_d_dat;
    end

    //-----------------------------------------------------------------------------------
    // The picture: plane w_k's dot, its cell's name, the longword, the code
    //-----------------------------------------------------------------------------------
    plane_t      w_sp;
    logic [18:0] w_sx;
    name_t       w_sname;
    assign w_sp    = w_p[w_k];
    assign w_sx    = r_x[w_k];
    assign w_sname = name_t'(r_names[{w_k, w_sx[14:11]}]);

    logic        r_e_v, r_e_ok, r_f_v, r_f_ok, r_g_v, r_g_ok;
    logic [1:0]  r_e_n, r_f_n, r_g_n;
    logic [7:0]  r_e_c;
    logic [2:0]  r_e_x, r_f_x;
    logic [6:0]  r_e_pal, r_f_pal;
    logic [31:0] r_f_dat;

    typedef struct packed {
        logic [2:0]  n;                         // 0-3 the plane, 4 the back screen
        logic [2:0]  prio;                      // 0: nothing there
        logic        direct;                    // rgb is the colour, not an address
        logic [23:0] rgb;                       // {B, G, R}, or colour RAM's 11 bits
    } dot_t;
    localparam logic [2:0] BACK = 3'd4, SPRITE = 3'd6;
    dot_t r_g, r_top, r_sec;                    // the highest dot and the one below it

    // where dot x of a cell is in its longwords, first dot first
    logic [2:0] w_e_lw;
    always_comb
        case (w_p[r_e_n].l2)
            2'd0:    w_e_lw = 3'd0;
            2'd1:    w_e_lw = {2'd0, r_e_x[2]};
            2'd2:    w_e_lw = {1'd0, r_e_x[2:1]};
            default: w_e_lw = r_e_x;
        endcase

    function automatic logic [23:0] rgb555(input logic [14:0] c);       // 3.4
        rgb555 = {c[14:10], 3'd0, c[9:5], 3'd0, c[4:0], 3'd0};
    endfunction

    dot_t w_back;
    assign w_back = '{n: BACK, prio: 3'd0, direct: 1'b1, rgb: rgb555(r_back)};

    //-----------------------------------------------------------------------------------
    // The sprite layer: clock 0 the place, 1 the address, 3 the data, 4 the dot
    //-----------------------------------------------------------------------------------
    wire [15:0] w_spctl  = r16(9'h0E0);
    wire [15:0] w_craofb = r16(9'h0E6);
    logic        r_s_act, r_s_b8, r_spr_v, r_s_cond;
    logic [15:0] r_sd;
    dot_t        r_spr;
    logic [4:0]  r_s_ratio;
    always_ff @(posedge i_clk) begin
        if (r_ph[0]) begin
            o_spr_x    <= i_hdot;
            o_spr_half <= i_line0;
            r_s_act    <= i_act;
        end
        if (r_ph[3]) begin
            r_sd   <= i_spr_b8 ? {8'd0, i_spr_dat[7:0]} : i_spr_dat;
            r_s_b8 <= i_spr_b8;
        end
    end

    // Figure 9.1: each type's priority, ratio and colour fields, as {lowest bit, bits}
    function automatic logic [15:0] field(input logic [15:0] d, input logic [3:0] lo,
                                          input logic [3:0] n);
        field = (d >> lo) & ((16'd1 << n) - 16'd1);
    endfunction
    logic        w_s_seen, w_s_rgb, w_s_cond;
    logic [2:0]  w_s_prio;
    logic [4:0]  w_s_ratio;
    logic [10:0] w_s_dc;
    logic [15:0] pris, ccrs;                    // the priority and ratio registers used
    logic [15:0] fp, fc, fd;                    // the dot's priority, ratio, colour fields
    always_comb begin
        logic [3:0] pl, pn, cl, cn, dn;
        logic [2:0] pr, cc;
        logic [2:0] number;
        unique case (w_spctl[3:0])
            4'h0: begin pl = 14; pn = 2; cl = 11; cn = 3; dn = 11; end
            4'h1: begin pl = 13; pn = 3; cl = 11; cn = 2; dn = 11; end
            4'h2: begin pl = 14; pn = 1; cl = 11; cn = 3; dn = 11; end
            4'h3: begin pl = 13; pn = 2; cl = 11; cn = 2; dn = 11; end
            4'h4: begin pl = 13; pn = 2; cl = 10; cn = 3; dn = 10; end
            4'h5: begin pl = 12; pn = 3; cl = 11; cn = 1; dn = 11; end
            4'h6: begin pl = 12; pn = 3; cl = 10; cn = 2; dn = 10; end
            4'h7: begin pl = 12; pn = 3; cl = 9;  cn = 3; dn = 9;  end
            4'h8: begin pl = 7;  pn = 1; cl = 0;  cn = 0; dn = 7;  end
            4'h9: begin pl = 7;  pn = 1; cl = 6;  cn = 1; dn = 6;  end
            4'hA: begin pl = 6;  pn = 2; cl = 0;  cn = 0; dn = 6;  end
            4'hB: begin pl = 0;  pn = 0; cl = 6;  cn = 2; dn = 6;  end
            4'hC: begin pl = 7;  pn = 1; cl = 0;  cn = 0; dn = 8;  end
            4'hD: begin pl = 7;  pn = 1; cl = 6;  cn = 1; dn = 8;  end
            4'hE: begin pl = 6;  pn = 2; cl = 0;  cn = 0; dn = 8;  end
            default: begin pl = 0; pn = 0; cl = 6; cn = 2; dn = 8; end
        endcase
        w_s_rgb = w_spctl[5] && !r_s_b8 && r_sd[15];
        fp      = field(r_sd, pl, pn);
        fc      = field(r_sd, cl, cn);
        fd      = field(r_sd, 4'd0, dn);
        pr      = w_s_rgb ? 3'd0 : fp[2:0];
        cc      = w_s_rgb ? 3'd0 : fc[2:0];
        w_s_dc  = fd[10:0];
        pris    = r16(9'h0F0 + {5'd0, pr[2:1], 1'b0});
        ccrs    = r16(9'h100 + {5'd0, cc[2:1], 1'b0});
        w_s_prio  = pr[0] ? pris[10:8] : pris[2:0];
        w_s_ratio = cc[0] ? ccrs[12:8] : ccrs[4:0];
        number    = w_spctl[10:8];
        w_s_seen  = r_s_act && r_sd != '0 && w_s_prio != 3'd0 &&
                    (w_s_rgb || w_s_dc != 11'(field(16'hFFFF, 4'd0, dn) - 16'd1));
        unique case (w_spctl[13:12])            // 9.2; 3 (the colour's MSB) in clock 11
            2'd0:    w_s_cond = (w_s_prio <= number);
            2'd1:    w_s_cond = (w_s_prio == number);
            2'd2:    w_s_cond = (w_s_prio >= number);
            default: w_s_cond = 1'b1;
        endcase
    end
    always_ff @(posedge i_clk) begin
        if (r_ph[4]) begin
            r_spr_v   <= w_s_seen;
            r_spr     <= '{n: SPRITE, prio: w_s_prio, direct: w_s_rgb,
                           rgb: w_s_rgb ? rgb555(r_sd[14:0])
                                        : {13'd0, w_s_dc[10:8] + w_craofb[6:4], w_s_dc[7:0]}};
            r_s_cond  <= w_s_cond;
            r_s_ratio <= w_s_ratio;
        end
    end

    // From clock 7: the sprite among the two highest planes
    dot_t w_top, w_sec;
    always_comb begin
        w_top = r_top;
        w_sec = r_sec;
        if (r_spr_v) begin
            if (!(r_top.n != BACK && r_top.prio > r_spr.prio)) begin
                w_top = r_spr;
                w_sec = r_top;
            end else if (!(r_sec.n != BACK && r_sec.prio > r_spr.prio))
                w_sec = r_spr;
        end
    end

    plane_t      w_gp;
    logic        w_g_seen;                      // not transparent (4.3)
    logic        w_g_direct;
    logic [23:0] w_g_rgb;
    assign w_gp = w_p[r_f_n];
    always_comb begin
        logic [3:0]  c4;
        logic [7:0]  c8;
        logic [15:0] c16;
        logic [10:0] code;
        c4  = r_f_dat[{~r_f_x, 2'b00} +: 4];
        c8  = r_f_dat[{~r_f_x[1:0], 3'b000} +: 8];
        c16 = r_f_dat[{~r_f_x[0], 4'b0000} +: 16];
        w_g_direct = (w_gp.colors >= 3'd3);
        case (w_gp.colors)
            3'd0:    begin code = {r_f_pal, c4};          w_g_seen = |c4; end
            3'd1:    begin code = {r_f_pal[6:4], c8};     w_g_seen = |c8; end
            3'd2:    begin code = c16[10:0];              w_g_seen = |c16[10:0]; end
            3'd3:    begin code = '0;                     w_g_seen = c16[15]; end
            default: begin code = '0;                     w_g_seen = r_f_dat[31]; end
        endcase
        code[10:8] = code[10:8] + w_gp.craofs;                          // 10.1
        w_g_rgb = !w_g_direct ? {13'd0, code} :
                  (w_gp.colors == 3'd3) ? rgb555(c16[14:0]) : r_f_dat[23:0];
        if (w_gp.opaque) w_g_seen = 1'b1;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_e_v <= 1'b0; r_f_v <= 1'b0; r_g_v <= 1'b0;
        end else begin
            r_e_v <= w_four; r_f_v <= r_e_v; r_g_v <= r_f_v;
        end
        // clock 1: the name and the flip
        r_e_n   <= w_k;
        r_e_c   <= w_sx[18:11];
        r_e_x   <= w_sx[10:8] ^ {3{w_sname.hf && !w_sp.bitmap}};
        r_e_pal <= w_sp.bitmap ? {w_sp.bmpal, 4'd0} : w_sname.pal;
        r_e_ok  <= i_act && i_show[w_k] && r_cg_ok[w_k][w_sx[14:11]];
        // clock 2: the longword
        r_f_n   <= r_e_n;
        r_f_dat <= r_chars[{r_e_n, place(w_p[r_e_n].l2, r_e_c, w_e_lw)}];
        r_f_x   <= r_e_x;
        r_f_pal <= r_e_pal;
        r_f_ok  <= r_e_ok;
        // clock 3: the code
        r_g_n   <= r_f_n;
        r_g_ok  <= r_f_ok && w_g_seen;
        r_g     <= '{n: {1'b0, r_f_n}, prio: w_gp.prio, direct: w_g_direct, rgb: w_g_rgb};
        // clock 4: its place: the highest priority, the lowest plane of equals (11.1)
        if (r_g_v) begin
            if (r_g_n == 2'd0) begin
                r_top <= (r_g_ok && r_g.prio != 3'd0) ? r_g : w_back;
                r_sec <= w_back;
            end else if (r_g_ok && r_g.prio > r_top.prio) begin
                r_top <= r_g;
                r_sec <= r_top;
            end else if (r_g_ok && r_g.prio > r_sec.prio)
                r_sec <= r_g;
        end
        // the next dot
        if (w_four && i_act) r_x[w_k] <= w_sx + 19'(r_dx[w_k]);
        if (w_su_run) r_x[w_sn] <= w_x0;
    end

    //-----------------------------------------------------------------------------------
    // The two colours: r_top and r_sec are settled in clocks 7-11. Colour RAM is asked
    // for the top one in clock 7 and the second in clock 8, and answers two later.
    //-----------------------------------------------------------------------------------
    wire [10:0] w_c_i = r_ph[8] ? w_sec.rgb[10:0] : w_top.rgb[10:0];
    assign o_c_adr = (w_crmode == 2'd2) ? w_c_i[9:0]
                                        : {w_crmode[0] && !w_crmode[1] && w_c_i[10], w_c_i[9:1]};

    logic [1:0]  r_c_half;
    logic        r_c_msb;                       // the top colour's MSB (9.2)
    logic [23:0] w_c_rgb, r_c_top, r_c_sec;
    assign w_c_rgb = (w_crmode == 2'd2) ? i_c_dat[23:0]
                                        : rgb555(r_c_half[1] ? i_c_dat[14:0] : i_c_dat[30:16]);
    always_ff @(posedge i_clk) begin
        r_c_half <= {r_c_half[0], w_c_i[0]};
        if (r_ph[9])  r_c_top <= w_top.direct ? w_top.rgb : w_c_rgb;
        if (r_ph[9])  r_c_msb <= w_top.direct || ((w_crmode == 2'd2 || !r_c_half[1]) ? i_c_dat[31]
                                                                                    : i_c_dat[15]);
        if (r_ph[10]) r_c_sec <= w_sec.direct ? w_sec.rgb : w_c_rgb;
    end

    //-----------------------------------------------------------------------------------
    // Clock 11: colour calculation (12.1): by the ratio k, (top * (31 - k) + second *
    // (k + 1)) / 32, or the sum
    //-----------------------------------------------------------------------------------
    wire [15:0] w_ccctl  = r16(9'h0EC);
    wire [15:0] w_ccrna  = r16(9'h108);
    wire [15:0] w_ccrnb  = r16(9'h10A);
    wire [15:0] w_ccrlb  = r16(9'h10E);
    wire [15:0] w_clofen = r16(9'h110);
    wire [15:0] w_clofsl = r16(9'h112);

    logic        w_cc;
    logic [4:0]  w_cc_k;
    logic [23:0] w_cc_rgb, r_cc_rgb;
    always_comb begin
        logic [2:0] who;
        w_cc = (w_top.n != BACK) && w_ccctl[{1'b0, w_top.n}] &&
               (w_top.n != SPRITE || (w_spctl[13:12] == 2'd3 ? r_c_msb : r_s_cond));
        who  = w_ccctl[9] ? w_sec.n : w_top.n;
        case (who)
            SPRITE:  w_cc_k = r_s_ratio;
            3'd0:    w_cc_k = w_ccrna[4:0];
            3'd1:    w_cc_k = w_ccrna[12:8];
            3'd2:    w_cc_k = w_ccrnb[4:0];
            3'd3:    w_cc_k = w_ccrnb[12:8];
            default: w_cc_k = w_ccrlb[12:8];
        endcase
        for (int c = 0; c < 3; c++) begin
            logic [7:0]  a, b;
            logic [8:0]  sum;
            logic [13:0] mix;
            a   = r_c_top[8*c +: 8];
            b   = r_c_sec[8*c +: 8];
            sum = 9'(a) + 9'(b);
            mix = 14'(a) * 14'(5'd31 - w_cc_k) + 14'(b) * (14'(w_cc_k) + 14'd1);
            w_cc_rgb[8*c +: 8] = !w_cc ? a : w_ccctl[8] ? (sum[8] ? 8'hFF : sum[7:0])
                                                        : mix[12:5];
        end
    end

    //-----------------------------------------------------------------------------------
    // Clock 12: colour offset A or B of the top screen, 9 bits with a sign, clipped (13);
    // with the display off, black or the back screen (DISP, BDCLMD)
    //-----------------------------------------------------------------------------------
    logic        r_t_act, r_t_hs, r_t_vs, r_black;
    logic [2:0]  r_cc_n;
    logic [2:0][8:0] w_coa, w_cob;              // offsets A and B: red, green, blue
    assign w_coa = {i_reg[7'h46][24:16], i_reg[7'h45][8:0],   i_reg[7'h45][24:16]};
    assign w_cob = {i_reg[7'h47][8:0],   i_reg[7'h47][24:16], i_reg[7'h46][8:0]};
    logic [23:0] w_rgb;
    always_comb begin
        logic [2:0] at;
        at = (r_cc_n == BACK) ? 3'd5 : r_cc_n;
        for (int c = 0; c < 3; c++) begin
            logic [8:0]        o;
            logic signed [10:0] v;
            o = w_clofsl[{1'b0, at}] ? w_cob[c] : w_coa[c];
            v = $signed({3'b000, r_cc_rgb[8*c +: 8]}) + $signed({{2{o[8]}}, o});
            w_rgb[8*c +: 8] = !w_clofen[{1'b0, at}] ? r_cc_rgb[8*c +: 8] :
                              v[10] ? 8'h00 : v[8] ? 8'hFF : v[7:0];
        end
        if (r_black) w_rgb = 24'd0;
    end

    always_ff @(posedge i_clk) begin
        if (r_ph[6]) begin
            r_t_act <= i_act; r_t_hs <= i_hs; r_t_vs <= i_vs;
        end
        if (r_ph[11]) begin
            r_cc_rgb <= w_tvmd[15] ? w_cc_rgb : rgb555(r_back);
            r_cc_n   <= w_tvmd[15] ? w_top.n  : BACK;
            r_black  <= !r_t_act || (!w_tvmd[15] && !w_tvmd[8]);
        end
        if (!i_rst_n) o_pix_ce <= 1'b0;
        else          o_pix_ce <= r_ph[12];
        if (r_ph[12]) begin
            {o_b, o_g, o_r} <= w_rgb;
            o_de <= r_t_act; o_hs <= r_t_hs; o_vs <= r_t_vs;
        end
    end

    wire unused = &{1'b0, w_spctl, w_craofb, pris, ccrs, fp, fc, fd, w_top.prio, w_sec.prio, r_a_c, r_back_adr, w_scrctl, w_ccctl, w_ccrna, w_ccrnb, w_ccrlb, w_clofen, w_clofsl, w_ap, w_gp, w_sp, w_fp, w_y_sum[7:0],
                    w_adr[0], i_c_dat[31:24], w_tvmd, w_ramctl, w_bgon, w_chctla, w_chctlb,
                    w_bmpna, w_plsz, w_mpofn, w_zmctl, w_craofa, w_prina, w_prinb, i_reg};
endmodule
`default_nettype wire
