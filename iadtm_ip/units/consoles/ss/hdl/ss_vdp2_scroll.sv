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
//        clock 13     colour calculation (12.1)
//        clock 14     colour offset (13), then the dot to the output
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
//      WINDOWS (Gate 8 step 1, doc/SS_GATE8.md; chapter 8): W0 and W1 by registers, or
//      with X from a table in VRAM read before the line; the sprite window is the top bit
//      of VDP1's dot. A plane's dot in its screen's window area is dropped in clocks 3-6,
//      the sprite layer's in clock 4, colour calculation in clock 13.
//
//      SHADOWS (chapter 14): a dot of shadow data that would be on top halves the finished
//      colour below it, or its own if it is a sprite with the shadow bit (clock 14).
//
//      SPECIAL FUNCTIONS (Gate 8 step 2; 10.3, 11.2, 12.2): the lowest priority bit and
//      whether colour calculation is allowed can come from two bits of the pattern name (or
//      the bitmap's register), alone or with the dot's code; a dot carries both with it.
//
//      MOSAIC (4.11): a plane's line is worked out for the first line of its area, and
//      its dot is kept from the first dot of the area (clocks 3-6).
//
//      VERTICAL CELL SCROLL (5.3): NBG0's and NBG1's table entry for the next group of cells
//      is read in clocks 5 and 6 of every dot, outside the fetch's clocks, if the bank's
//      cycle pattern has the read for it; a cycle's cells carry their own Y.
//
//      THE SECOND IMAGE (Gate 8 step 3; 7.1, 12.1): the line colour can be put under the top
//      image, extended calculation adds the third and fourth to the second in quarters, and
//      the blur replaces it by its screen's last three dots. So the three highest dots are
//      kept, the third colour RAM read (clock 9) is the third image's or the blur's, and
//      the second image is worked out in clock 12, the calculation in 13, the offset in 14.
//
//      THE ROTATED PLANES RBG0 and RBG1 (Gate 8 steps 4 and 5) are ss_vdp2_rot's. RBG0's dot
//      joins in clock 3, first among planes of equal priority. RBG1's takes NBG0's place,
//      registers included; the other normal planes are off with it (4.1). The VRAM banks that RAMCTL gives it (6.2) are
//      its own: the cycle patterns of the others do not count there.
//
//      HIGH RESOLUTION (Gate 8 step 6; 2.1): each dot is two. The second one's planes take
//      clocks 4-7, its colours the slots of the third image and the blur behind the next
//      dot's first, and it goes out right after the first. The rotated planes have one dot
//      for both.
//
//      Left out: the exclusive monitor modes (2.1).
//  Date:        2026-12-20 (Gate 6 step 6: the sprite layer), 2026-12-27 (Gate 8 step 1)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2_scroll
    import ss_vdp2_pkg::*;
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_dot,             // Dot clock enable
    input  wire  [127:0][31:0] i_reg,           // The register area, by longword
    // The screen, for the dot that i_ce_dot ends
    input  wire           i_setup,              // With i_ce_dot: prepare line i_vnext
    input  wire  [7:0]    i_vnext,
    input  wire           i_even,               // It is in the even field
    input  wire           i_fetch,              // The picture reads VRAM in this dot
    input  wire           i_cycle,              // With i_ce_dot: a cycle starts after it
    input  wire  [2:0]    i_slot,               // T0-T7
    input  wire           i_rstart,             // With i_ce_dot: RBG0's dots start after it
    output logic          o_rclr,               // RPRCTL has been used: clear its bits
    input  wire           i_act,                // A dot of the picture
    input  wire           i_hs,
    input  wire           i_vs,
    input  wire  [3:0]    i_show,               // The planes that can be shown (4.5)
    input  wire  [8:0]    i_hdot,               // The dot's place on its line and the
    input  wire           i_line0,              // line's lowest bit, as i_act
    // The sprite layer: VDP1's line buffer, the data two clocks after the address
    output logic          o_spr_turn,           // Rotation parameter A for VDP1's rotated
    output logic [1:0][19:0] o_spr_beg,         // framebuffer (6.3): Xst and Yst, a sign and
    output logic [1:0][11:0] o_spr_stp,         // 10.9, and dX and dY, a sign and 2.9
    output logic          o_spr_half,           // The line's lowest bit
    output logic [9:0]    o_spr_x,              // In half dots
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
    wire [15:0] w_mzctl  = r16(9'h022);
    wire [15:0] w_sfsel  = r16(9'h024);
    wire [15:0] w_sfcode = r16(9'h026);
    wire [15:0] w_sfprmd = r16(9'h0EA);
    wire [15:0] w_ccctl  = r16(9'h0EC);
    wire [15:0] w_sfccmd = r16(9'h0EE);

    plane_t [3:0] w_p;
    always_comb begin
        for (int n = 0; n < 4; n++) begin
            w_p[n]        = '0;
            w_p[n].opaque = w_bgon[8 + n];
            w_p[n].prm    = w_sfprmd[2*n +: 2];
            w_p[n].ccm    = w_sfccmd[2*n +: 2];
            w_p[n].codes  = w_sfsel[n] ? w_sfcode[15:8] : w_sfcode[7:0];
            w_p[n].cc     = w_ccctl[n];
            w_p[n].mosaic = w_mzctl[n];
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
            w_p[n].bmcc    = w_bmpna[8*n + 4];
            w_p[n].bmpr    = w_bmpna[8*n + 5];
            w_p[n].r2      = w_zmctl[8*n + 1] ? 2'd2 : {1'b0, w_zmctl[8*n]};
            w_p[n+2].big    = w_chctlb[4*n];
            w_p[n+2].colors = {2'b00, w_chctlb[4*n + 1]};
        end
        w_p[0].colors = w_chctla[6:4];
        w_p[1].colors = {1'b0, w_chctla[13:12]};
        for (int n = 0; n < 4; n++)
            w_p[n].l2 = l2_of(w_p[n].colors);
    end

    logic [16:0] r_ph;                          // r_ph[k]: the dot's k-th clock
    always_ff @(posedge i_clk)
        if (!i_rst_n) r_ph <= '0;
        else          r_ph <= {r_ph[15:0], i_ce_dot};
    wire       w_four = |r_ph[3:0];             // clocks 0-3, and which of them, or of 4-7
    wire       w_late = |r_ph[7:4];
    wire [1:0] w_k    = {r_ph[2] || r_ph[3] || r_ph[6] || r_ph[7],
                         r_ph[1] || r_ph[3] || r_ph[5] || r_ph[7]};
    wire       w_fine   = w_tvmd[1];            // high resolution: two dots, the second one's
    wire       w_pic    = w_four || (w_fine && w_late);     // planes in clocks 4-7
    wire       w_double = w_tvmd[7] && w_tvmd[6];           // double density interlace
    wire [8:0] w_vf     = w_double ? {i_vnext, i_even} : {1'b0, i_vnext};   // the frame's line

    wire        w_both = w_bgon[4] && w_bgon[5];        // RBG1 is shown, in NBG0's place
    logic [3:0] w_rbank;                        // the VRAM banks that are RBG0's, or RBG1's (6.2)
    always_comb
        for (int b = 0; b < 4; b++)
            w_rbank[b] = (w_both && b >= 2) || w_bgon[4] && (w_ramctl[8 + b/2] || b % 2 == 0 ? w_ramctl[2*b +: 2]
                                                                       : w_ramctl[2*(b/2*2) +: 2]) != 2'd0;

    //-----------------------------------------------------------------------------------
    // Before each line, by r_su, the clock since i_setup:
    //   0-1    where plane 0's and 1's line scroll entries for the line start (5.3)
    //   2-7    read them: X, Y and X step of plane 0, then of plane 1
    //   8      read the back screen's colour (7.1)
//   9-10   read W0's and W1's X on the line, if they are line windows (8.1)
    //   11     read the line colour's index (7.1)
    //   12-15  plane 0's to 3's X, Y and X step (5.1, 5.2)
    // Data comes three clocks after its address is chosen.
    //-----------------------------------------------------------------------------------
    localparam logic [4:0] SU_IDLE = 5'd31;
    logic [3:0]  w_more;                        // the plane asks for more cells (below)
    logic [4:0]  r_su;
    logic [18:0] r_x  [4];                      // the next dot's X
    logic [18:0] r_y  [4];                      // the line's Y
    logic [10:0] r_yp [4], r_yc [4];            // Y of the cells whose names, and whose
                                                // characters, are read in this cycle
    logic [10:0] r_dx [4];                      // 3.8
    logic [18:0] r_prod;
    logic [18:0] r_y0;
    logic [1:0]  r_su_n;                        // the plane r_prod and r_y0 are for
    logic        r_su_v;
    logic [17:0] r_back_adr;                    // word address
    logic [16:0] r_lw_adr [2];                  // the line windows' entries, by longword
    logic [9:0]  r_lw_s [2], r_lw_e [2];        // and what they gave: first and last dot
    logic [7:0]  r_v;                           // the line prepared last
    logic [17:0] r_lc_adr;                      // the line colour's entry, by word
    logic [10:0] r_lc_i;                        // its colour RAM address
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
    logic [3:0]  r_su_rd1, r_su_rd2, r_su_rd3;  // a read on its way: {valid, its kind}
    logic [2:0]  r_su_pl;                       // its plane and its bank, as it goes
    logic [2:0][1:0] r_su_b;

    wire  [4:0]  w_rd_i   = r_su - 5'd2;        // 0-5: which entry
    wire         w_rd_on  = (r_su >= 5'd2) && (r_su < 5'd8);
    wire         w_rd_n   = (w_rd_i >= 5'd3);
    wire  [1:0]  w_rd_k   = w_rd_n ? 2'(w_rd_i - 5'd3) : w_rd_i[1:0];
    wire         w_rd_use = w_rd_on && w_ls_use[w_rd_n][w_rd_k];
    wire         w_lw_on  = (r_su == 5'd9) || (r_su == 5'd10);
    wire         w_lw_n   = (r_su == 5'd10);                // which window
    wire  [16:0] w_su_adr = (r_su == 5'd8) ? r_back_adr[17:1] :
                            (r_su == 5'd11) ? r_lc_adr[17:1] :
                            w_lw_on        ? r_lw_adr[w_lw_n] : r_ls_adr[w_rd_n];
    wire  [31:0] w_su_dat = i_v_dat[r_su_b[2]];

    wire         w_su_run = (r_su[4:2] == 3'd3);            // clocks 12-15
    wire [1:0]   w_sn     = r_su[1:0];
    logic [18:0] w_x0, w_y0;
    logic [10:0] w_dx, w_dy;
    logic [8:0]  w_yn;                          // the lines that the Y step counts
    logic [7:0]  r_vm;                          // the first line of the mosaic's area
    wire [8:0]   w_vn = w_p[w_sn].mosaic ? {1'b0, r_vm} : w_vf;     // mosaic: single density (4.11)
    always_comb begin                           // plane w_sn's scroll and step
        w_dx = 11'h100;
        w_dy = 11'h100;
        w_yn = w_vn;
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
                w_yn = w_vn & ((9'd1 << w_ls_int[w_sn[0]]) - 9'd1);
        end
    end
    wire [18:0] w_y_sum = r_y0 + r_prod;

    // Vertical cell scroll: the next group's entry
    logic [5:0]  r_vi [2];                      // which entry
    logic [18:0] r_vcs [2];                     // what it adds to Y
    logic [2:0]  r_vp_v, r_vp_n, r_vp_ok;       // reads on their way
    logic [2:0][1:0] r_vp_b;
    wire         w_vp_on   = (r_su == SU_IDLE) && (r_ph[5] || r_ph[6]);
    wire         w_vp_n    = r_ph[6];
    wire         w_vp_both = w_scrctl[0] && w_scrctl[8];
    wire [16:0]  w_vp_adr  = i_reg[7'h27][17:1] + (17'(r_vi[w_vp_n]) << w_vp_both) +
                             17'(w_vp_both && w_vp_n);
    wire [31:0]  w_vp_cyc  = i_reg[7'h04 + 7'(w_ramctl[8 + w_vp_adr[16]] ? w_vp_adr[16:15]
                                                                         : {w_vp_adr[16], 1'b0})];
    wire         w_vp_ok   = !w_rbank[w_vp_adr[16:15]] && (w_vp_n ? (w_vp_cyc[31:28] == 4'hD || w_vp_cyc[27:24] == 4'hD ||
                                       w_vp_cyc[23:20] == 4'hD)
                                    : (w_vp_cyc[31:28] == 4'hC || w_vp_cyc[27:24] == 4'hC));
    wire [31:0]  w_vp_dat  = i_v_dat[r_vp_b[2]];
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_vp_v <= '0;
        else          r_vp_v <= {r_vp_v[1:0], w_vp_on};
        r_vp_n  <= {r_vp_n[1:0], w_vp_n};
        r_vp_ok <= {r_vp_ok[1:0], w_vp_ok};
        r_vp_b  <= {r_vp_b[1:0], w_vp_adr[16:15]};
        if (r_vp_v[2]) r_vcs[r_vp_n[2]] <= r_vp_ok[2] ? w_vp_dat[26:8] : '0;
        for (int n = 0; n < 2; n++)
            if (w_su_run)                               r_vi[n] <= '0;
            else if (i_ce_dot && i_cycle && w_more[n])  r_vi[n] <= r_vi[n] + 6'd1;
        if (i_ce_dot && i_cycle)
            for (int n = 0; n < 4; n++) begin
                automatic logic [18:0] y;
                y = r_y[n];
                if (n < 2 && w_scrctl[8*(n % 2)] && !w_p[n].mosaic && !w_fine) y = y + r_vcs[n % 2];
                r_yp[n] <= y[18:8];
                r_yc[n] <= r_yp[n];
            end
    end

    // The rotated plane; its reads take what the others leave
    wire         w_su_vram = w_rd_on || r_su == 5'd8 || w_lw_on || r_su == 5'd11;
    logic [3:0]  w_r_adr_v;
    logic [3:0][14:0] w_r_adr;
    logic        w_r_c_v;
    logic [9:0]  w_r_c_adr;
    logic [1:0]  w_r_ok;                        // RBG0's dot, RBG1's
    dot_t [1:0]  w_r_dot;
    logic        w_r_lc_v;
    logic [6:0]  w_r_lc;
    logic [8:0]  w_r_pos;
    logic        w_r_swap;
    ss_vdp2_rot u_rot
    (   .i_clk    ( i_clk       ),
        .i_rst_n  ( i_rst_n     ),
        .i_ce_dot ( i_ce_dot    ),
        .i_reg    ( i_reg       ),
        .i_setup  ( i_setup     ),
        .i_vnext  ( i_vnext     ),
        .o_spr_turn ( o_spr_turn ),
        .o_spr_beg ( o_spr_beg ),
        .o_spr_stp ( o_spr_stp ),
        .i_double ( w_double    ),
        .i_even   ( i_even      ),
        .i_start  ( i_rstart    ),
        .o_clr    ( o_rclr      ),
        .i_p0     ( w_p[0]      ),
        .o_pos    ( w_r_pos     ),
        .i_swap   ( w_r_swap    ),
        .i_idle   ( !w_su_vram && !w_vp_on && !r_a_v ),
        .o_adr_v  ( w_r_adr_v   ),
        .o_adr    ( w_r_adr     ),
        .i_v_dat  ( i_v_dat     ),
        .o_c_v    ( w_r_c_v     ),
        .o_c_adr  ( w_r_c_adr   ),
        .i_c_dat  ( i_c_dat     ),
        .i_h      ( i_hdot[2:0] ),
        .o_ok     ( w_r_ok      ),
        .o_dot    ( w_r_dot     ),
        .o_lc_v   ( w_r_lc_v    ),
        .o_lc     ( w_r_lc      ));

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
            // kind 3: the back screen; 4 and 5: the line windows; 6: the line colour
            r_su_rd1 <= (r_su == 5'd8) ? 4'b1011 : (r_su == 5'd11) ? 4'b1110 : w_lw_on ? {3'b110, w_lw_n}
                                                           : {w_rd_use, 1'b0, w_rd_k};
            r_su_rd2 <= r_su_rd1;
            r_su_rd3 <= r_su_rd2;
        end
        r_su_pl <= {r_su_pl[1:0], w_rd_n};
        r_su_b  <= {r_su_b[1:0], w_su_adr[16:15]};

        // the line scroll entries
        if (r_su[4:1] == 4'd0) begin
            automatic logic [8:0] entry;
            entry = (w_p[{1'b0, r_su[0]}].mosaic ? {1'b0, r_vm} : w_vf) >> w_ls_int[r_su[0]];
            r_ls_adr[r_su[0]] <= (r_su[0] ? i_reg[7'h29][17:1] : i_reg[7'h28][17:1]) +
                17'(entry) * (17'(w_ls_use[r_su[0]][0]) + 17'(w_ls_use[r_su[0]][1]) +
                              17'(w_ls_use[r_su[0]][2]));
            r_ls_x[r_su[0]] <= '0;
            r_ls_y[r_su[0]] <= '0;
        end
        if (w_rd_use) r_ls_adr[w_rd_n] <= r_ls_adr[w_rd_n] + 17'd1;
        if (r_su_rd3[3])
            case (r_su_rd3[2:0])
                3'd0:    r_ls_x[r_su_pl[2]]  <= w_su_dat[26:8];
                3'd1:    r_ls_y[r_su_pl[2]]  <= w_su_dat[26:8];
                3'd2:    r_ls_dx[r_su_pl[2]] <= w_su_dat[18:8];
                3'd3:    r_back <= r_back_adr[0] ? w_su_dat[14:0] : w_su_dat[30:16];
                3'd6:    r_lc_i <= r_lc_adr[0] ? w_su_dat[10:0] : w_su_dat[26:16];
                default: begin
                    r_lw_s[r_su_rd3[0]] <= w_su_dat[25:16];
                    r_lw_e[r_su_rd3[0]] <= w_su_dat[9:0];
                end
            endcase
        if (i_ce_dot && i_setup) r_v <= i_vnext;
        r_vm <= i_vnext - 8'(i_vnext % (8'(w_mzctl[15:12]) + 8'd1));
        for (int n = 0; n < 2; n++)
            r_lw_adr[n] <= i_reg[7'h36 + 7'(n)][17:1] + 17'(w_vf);

        // X, Y and the X step
        r_su_n <= w_sn;
        r_prod <= 19'(w_dy) * 19'(w_yn);       // widened first: a cast's inside is not
        r_y0   <= w_y0;
        if (r_su_v) r_y[r_su_n] <= w_y_sum;
        if (w_su_run) r_dx[w_sn] <= w_dx;
        r_back_adr <= {i_reg[7'h2B][17:0]} + (i_reg[7'h2B][31] ? 18'(w_vf) : 18'd0);

        r_lc_adr   <= {i_reg[7'h2A][17:0]} + (i_reg[7'h2A][31] ? 18'(w_vf) : 18'd0);

        // the VRAM addresses: the fetch's, one bank at a time, and those above
        if (r_a_v) o_v_adr[r_a_b] <= w_adr_lw;
        if (w_vp_on) o_v_adr[w_vp_adr[16:15]] <= w_vp_adr[14:0];
        for (int b = 0; b < 4; b++)
            if (w_r_adr_v[b]) o_v_adr[b] <= w_r_adr[b];
        if (w_su_vram) o_v_adr <= {4{w_su_adr[14:0]}};
    end

    //-----------------------------------------------------------------------------------
    // Which cells each plane reads in this cycle
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_next [4];                    // the next cell to ask for
    logic [7:0]  r_pn_c [4], r_cg_c [4];        // the first cell of this cycle's reads
    logic [3:0]  r_pn_go, r_cg_go;
    logic [3:0][15:0] r_pn_ok, r_cg_ok;         // by the cell's low four bits: its
                                                // pattern name, and its data, are here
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
            if (cyc[28 - 4*t +: 4] == w_f_cmd && !(w_fine && t > 3)) begin
                w_f_all = w_f_all + 4'd1;
                if (3'(t) < i_slot) w_f_i = w_f_i + 3'd1;
            end
        w_fp    = w_p[w_f_cmd[1:0]];
        need    = w_f_cmd[2] ? (6'd1 << (3'(w_fp.l2) + 3'(w_fp.r2))) : (6'd1 << w_fp.r2);
        w_f_lw  = w_f_i & 3'((4'd1 << w_fp.l2) - 4'd1);
        w_f_hit = !w_f_cmd[3] && !w_rbank[w_k] && (6'(w_f_all) >= need) && (6'(w_f_i) < need) &&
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
    (* ram_style = "distributed" *) logic [25:0] r_names [64];  // name_t, by {plane, cell}

    plane_t      w_ap;
    logic [10:0] w_ay;
    name_t       w_an;
    logic [18:0] w_a_pn, w_a_cg, w_adr;
    assign w_ap = w_p[r_a_n];
    assign w_ay = r_a_cg ? r_yc[r_a_n] : r_yp[r_a_n];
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
    assign w_d_name = name_in(w_p[r_d_n], w_d_dat, r_d_half);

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
    logic        r_e_pr, r_e_cc, r_f_pr, r_f_cc;    // the special function bits
    logic [31:0] r_f_dat;

    dot_t r_g, r_top, r_sec, r_thi;             // the highest dot and the two below it
    logic w_g_ok;                               // r_g is shown: not in its window's area

    // where dot x of a cell is in its longwords, first dot first
    logic [2:0] w_e_lw;
    always_comb
        case (w_p[r_e_n].l2)
            2'd0:    w_e_lw = 3'd0;
            2'd1:    w_e_lw = {2'd0, r_e_x[2]};
            2'd2:    w_e_lw = {1'd0, r_e_x[2:1]};
            default: w_e_lw = r_e_x;
        endcase

    dot_t w_back;
    assign w_back = '{n: BACK, prio: 3'd0, cc: 1'b0, msb: 1'b0, direct: 1'b1, rgb: rgb555(r_back)};

    wire [15:0] w_spctl  = r16(9'h0E0);

    //-----------------------------------------------------------------------------------
    // Windows (chapter 8): whether the dot is in W0 and W1, from clock 1, and in the
    // sprite window, from clock 3; and in each screen's area, by its control byte
    // {AND, -, SW on, SW outside, W1 on, outside, W0 on, outside}
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_win;                         // the dot's in clocks 3-6, or 7-10
    logic [1:0]  r_pwin;                        // the same for the rotated planes' next dot, some
    logic        r_psw;                         // dots ahead; VDP1's dot there is asked for in
                                                // clock 2 and here in clock 5
    function automatic logic [1:0] inside_w(input logic [9:0] h);
        for (int n = 0; n < 2; n++) begin
            logic [31:0] first, last;           // {X, Y} registers
            logic [9:0]  sx, ex;
            logic        y;
            first = i_reg[7'h30 + 7'(2*n)];
            last  = i_reg[7'h31 + 7'(2*n)];
            sx    = i_reg[7'h36 + 7'(n)][31] ? r_lw_s[n] : first[25:16];
            ex    = i_reg[7'h36 + 7'(n)][31] ? r_lw_e[n] : last[25:16];
            if (!w_fine) begin                  // the lowest bit is not used (table 8.1)
                sx[0] = 1'b0;
                ex[0] = 1'b0;
            end
            y = w_double ? r_v >= first[8:1] && r_v <= last[8:1] && last[8:2] != 7'h7F  // table 8.2
                         : {1'b0, r_v} >= first[8:0] && {1'b0, r_v} <= last[8:0];
            inside_w[n] = (h >= sx) && (h <= ex) && y;
        end
    endfunction
    always_ff @(posedge i_clk) begin
        if (r_ph[2] || r_ph[6]) r_win <= inside_w({i_hdot, r_ph[6] && w_fine});
        if (r_ph[5]) begin
            r_pwin <= inside_w({w_r_pos, 1'b0});
            r_psw  <= w_s_has && (w_spctl[5:4] == 2'b01) && i_spr_dat[15];
        end
    end
    assign w_r_swap = area(w_wctl2[7:0], {r_psw, r_pwin});

    // the types with a shadow or window bit are 2-7 (figure 9.1)
    wire         w_s_has = !w_spctl[3] && (w_spctl[2:0] >= 3'd2) && !i_spr_b8;
    wire         w_sw    = w_s_has && (w_spctl[5:4] == 2'b01) &&
                           ((r_ph[3] || r_ph[7]) ? i_spr_dat[15] : r_sd[15]);

    function automatic logic area(input logic [7:0] c, input logic [2:0] in);
        logic [2:0] on, hit;
        on   = {c[5], c[3], c[1]};
        hit  = in ^ {c[4], c[2], c[0]};
        area = c[7] ? &(hit | ~on) : |(hit & on);
    endfunction
    wire [2:0]   w_in     = {w_sw, r_win};
    wire [31:0]  w_wctl   = i_reg[7'h34];               // NBG1, NBG0, NBG3, NBG2
    wire [31:0]  w_wctl2  = i_reg[7'h35];               // sprites, RBG0, colour calc, RP
    wire [3:0]   w_hide   = {area(w_wctl[15:8],  w_in), area(w_wctl[7:0],   w_in),
                             area(w_wctl[31:24], w_in), area(w_wctl[23:16], w_in)};

    //-----------------------------------------------------------------------------------
    // The sprite layer: clock 0 the place, 1 the address, 3 the data, 4 the dot
    //-----------------------------------------------------------------------------------
    wire [15:0] w_craofb = r16(9'h0E6);
    wire [15:0] w_sdctl  = r16(9'h0E2);
    logic        r_s_act, r_s_b8, r_spr_v;
    logic        r_s_cast, r_s_self;            // it casts a shadow below; on itself
    logic        r_s_nocc;                      // the colour calculation window
    logic [15:0] r_sd;
    dot_t        r_spr;
    logic [4:0]  r_s_ratio;
    always_ff @(posedge i_clk) begin
        if (r_ph[0] || r_ph[4]) begin
            o_spr_x    <= {i_hdot, r_ph[4]};
            o_spr_half <= i_line0;
            r_s_act    <= i_act;
        end
        if (r_ph[2]) begin
            o_spr_x    <= {w_r_pos, 1'b0};
            o_spr_half <= r_v[0];
        end
        if (r_ph[3] || (r_ph[7] && w_fine)) begin
            r_sd   <= i_spr_b8 ? {8'd0, i_spr_dat[7:0]} : i_spr_dat;
            r_s_b8 <= i_spr_b8;
        end
    end

    // Figure 9.1: each type's priority, ratio and colour fields, as {lowest bit, bits}
    function automatic logic [15:0] field(input logic [15:0] d, input logic [3:0] lo,
                                          input logic [3:0] n);
        field = (d >> lo) & ((16'd1 << n) - 16'd1);
    endfunction
    logic        w_s_seen, w_s_rgb, w_s_cond, w_s_here, w_s_code, w_s_bit;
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
        w_s_here  = r_s_act && r_sd != '0 && w_s_prio != 3'd0 && !area(w_wctl2[31:24], w_in);
        w_s_code  = !w_s_rgb && w_s_dc == 11'(field(16'hFFFF, 4'd0, dn) - 16'd1);
        w_s_bit   = !w_s_rgb && w_s_has && r_sd == 16'h8000;    // nothing but the top bit
        w_s_seen  = w_s_here && !w_s_code && !w_s_bit;
        unique case (w_spctl[13:12])            // 9.2; 3 (the colour's MSB) in clock 11
            2'd0:    w_s_cond = (w_s_prio <= number);
            2'd1:    w_s_cond = (w_s_prio == number);
            2'd2:    w_s_cond = (w_s_prio >= number);
            default: w_s_cond = 1'b1;
        endcase
    end
    always_ff @(posedge i_clk) begin
        if (r_ph[4] || (r_ph[8] && w_fine)) begin
            r_spr_v   <= w_s_seen;
            r_spr     <= '{n: SPRITE, prio: w_s_prio, cc: w_ccctl[6] && w_s_cond,
                           msb: w_spctl[13:12] == 2'd3, direct: w_s_rgb,
                           rgb: w_s_rgb ? rgb555(r_sd[14:0])
                                        : {13'd0, w_s_dc[10:8] + w_craofb[6:4], w_s_dc[7:0]}};
            r_s_ratio <= w_s_ratio;
            r_s_cast  <= w_s_here && (w_s_code || (w_s_bit && w_sdctl[8] && !w_spctl[4]));
            r_s_self  <= !w_s_rgb && w_s_has && r_sd[15] && !w_spctl[4];
            r_s_nocc  <= area(w_wctl2[15:8], w_in);
        end
    end

    // From clock 7: the sprite among the three highest planes
    typedef struct packed {
        dot_t       top, sec, thi;
        logic       dark;                       // the dot is in shadow
        logic       nocc;                       // no colour calculation, by its window
        logic [4:0] ratio;                      // the sprite's
    } pile_t;
    dot_t w_top, w_sec, w_thi;
    logic w_dark;
    always_comb begin
        w_top = r_top;
        w_sec = r_sec;
        w_thi = r_thi;
        w_dark = r_spr_v ? (r_s_self && (r_top.n == BACK || r_top.prio <= r_spr.prio)) :
                 r_s_cast && (r_top.n == BACK ? w_sdctl[5] :
                              w_sdctl[{1'b0, r_top.n}] && r_top.prio <= r_spr.prio);
        if (r_spr_v) begin
            if (!(r_top.n != BACK && r_top.prio > r_spr.prio)) begin
                w_top = r_spr;
                w_sec = r_top;
                w_thi = r_sec;
            end else if (!(r_sec.n != BACK && r_sec.prio > r_spr.prio)) begin
                w_sec = r_spr;
                w_thi = r_sec;
            end else if (!(r_thi.n != BACK && r_thi.prio > r_spr.prio))
                w_thi = r_spr;
        end
    end

    // In high resolution the second dot is settled in clock 11, while the first of the next is on
    // its way: it waits, and its colours are read and worked out behind the next dot's first
    pile_t w_now, r_now, w_pa, r_wait, r_pb;
    assign w_now = '{top: w_top, sec: w_sec, thi: w_thi, dark: w_dark, nocc: r_s_nocc,
                     ratio: r_s_ratio};
    assign w_pa  = r_ph[7] ? w_now : r_now;     // the first, or only, dot's
    always_ff @(posedge i_clk) begin
        if (r_ph[7])  r_now  <= w_now;
        if (r_ph[11]) r_wait <= w_now;
        if (r_ph[8])  r_pb   <= r_wait;
    end

    assign w_g_ok = w_m_ok && (w_m.prio != 3'd0) && !w_hide[r_g_n];

    dot_t        w_g;
    logic        w_g_seen;                      // not transparent (4.3)
    assign {w_g_seen, w_g} = dot_in(w_p[r_f_n], {1'b0, r_f_n}, r_f_dat, r_f_x, r_f_pal, r_f_pr,
                                    r_f_cc);

    // Mosaic: the dot of each plane that its area repeats
    logic [3:0]  r_mz;                          // the dot's place in its area, from clock 1
    logic [3:0]  r_h_ok;
    dot_t        r_h [4];
    logic [3:0]  r_mzf;                         // the same for the dots of high resolution, and
    logic        r_mzh;                         // for the dot whose planes are in clocks 3-6 or
                                                // 7-10. The rotated planes' are the wider dots
    wire         w_mz_held = (w_both ? r_mz != 4'd0 : r_mzh) && w_p[r_g_n].mosaic;
    wire         w_m_ok    = w_mz_held ? r_h_ok[r_g_n] : r_g_ok;
    dot_t        w_m;
    assign w_m = w_mz_held ? r_h[r_g_n] : r_g;
    // and RBG0's, used in clock 3
    logic        r_rh_ok;
    dot_t        r_rh;
    wire         w_rmz    = (r_mz != 4'd0) && w_mzctl[4];
    wire         w_rm_ok  = w_rmz ? r_rh_ok : w_r_ok[0];
    dot_t        w_rm;
    assign w_rm = w_rmz ? r_rh : w_r_dot[0];
    wire         w_ro     = i_act && w_rm_ok && (w_rm.prio != 3'd0) && !area(w_wctl2[23:16], w_in);
    always_ff @(posedge i_clk) begin
        if (r_ph[0]) r_mz <= (i_hdot == 9'd0 || r_mz >= w_mzctl[11:8]) ? 4'd0 : r_mz + 4'd1;
        if (r_ph[0] || (r_ph[4] && w_fine))
            r_mzf <= ((i_hdot == 9'd0 && r_ph[0]) || r_mzf >= w_mzctl[11:8]) ? 4'd0 : r_mzf + 4'd1;
        if (r_ph[2] || r_ph[6]) r_mzh <= (r_mzf != 4'd0);
        if (r_ph[3]) begin
            r_rh_ok <= w_rm_ok;
            r_rh    <= w_rm;
        end
        if (r_g_v) begin
            r_h_ok[r_g_n] <= w_m_ok;
            r_h[r_g_n]    <= w_m;
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_e_v <= 1'b0; r_f_v <= 1'b0; r_g_v <= 1'b0;
        end else begin
            r_e_v <= w_pic; r_f_v <= r_e_v; r_g_v <= r_f_v;
        end
        // clock 1: the name and the flip
        r_e_n   <= w_k;
        r_e_c   <= w_sx[18:11];
        r_e_x   <= w_sx[10:8] ^ {3{w_sname.hf && !w_sp.bitmap}};
        r_e_pr  <= w_sp.bitmap ? w_sp.bmpr : w_sname.pr;
        r_e_cc  <= w_sp.bitmap ? w_sp.bmcc : w_sname.cc;
        r_e_pal <= w_sp.bitmap ? {w_sp.bmpal, 4'd0} : w_sname.pal;
        r_e_ok  <= i_act && i_show[w_k] && r_cg_ok[w_k][w_sx[14:11]];
        // clock 2: the longword
        r_f_n   <= r_e_n;
        r_f_dat <= r_chars[{r_e_n, place(w_p[r_e_n].l2, r_e_c, w_e_lw)}];
        r_f_x   <= r_e_x;
        r_f_pal <= r_e_pal;
        r_f_pr  <= r_e_pr;
        r_f_cc  <= r_e_cc;
        r_f_ok  <= r_e_ok;
        // clock 3: the code
        r_g_n   <= r_f_n;
        r_g_ok  <= r_f_ok && w_g_seen;          // its window: with the sprite's data below
        if (w_both) r_g_ok <= i_act && r_f_n == 2'd0 && w_r_ok[1];
        r_g     <= w_both ? w_r_dot[1] : w_g;
        // its place: the highest priority; of equals RBG0, then the lowest plane (11.1)
        if (r_g_v) begin
            if (r_g_n == 2'd0) begin
                r_top <= (w_ro && !(w_g_ok && w_m.prio > w_rm.prio)) ? w_rm :
                         w_g_ok ? w_m : w_back;
                r_sec <= !(w_ro && w_g_ok) ? w_back : (w_m.prio > w_rm.prio) ? w_rm : w_m;
                r_thi <= w_back;
            end else if (w_g_ok && w_m.prio > r_top.prio) begin
                r_top <= w_m;
                r_sec <= r_top;
                r_thi <= r_sec;
            end else if (w_g_ok && w_m.prio > r_sec.prio) begin
                r_sec <= w_m;
                r_thi <= r_sec;
            end else if (w_g_ok && w_m.prio > r_thi.prio)
                r_thi <= w_m;
        end
        // the next dot
        if (w_pic && i_act) r_x[w_k] <= w_sx + 19'(r_dx[w_k]);
        if (w_su_run) r_x[w_sn] <= w_x0;
    end

    //-----------------------------------------------------------------------------------
    // The blur's screen (12.1): its dot, wherever it is in the order
    //-----------------------------------------------------------------------------------
    wire         w_blur = w_ccctl[15] && (w_crmode == 2'd0) && !w_fine;
    logic [2:0]  w_bn;                          // which screen; BACK: none
    always_comb
        case (w_ccctl[14:12])
            3'd0:    w_bn = SPRITE;
            3'd1:    w_bn = RBG0;
            3'd2:    w_bn = 3'd0;
            3'd4:    w_bn = 3'd1;
            3'd5:    w_bn = 3'd2;
            3'd6:    w_bn = 3'd3;
            default: w_bn = BACK;
        endcase
    dot_t        r_bd;
    logic        r_bv;
    always_ff @(posedge i_clk)
        if (r_ph[3] && w_bn == RBG0) begin
            r_bd <= w_rm;
            r_bv <= w_ro;
        end else if (r_g_v && {1'b0, r_g_n} == w_bn) begin
            r_bd <= w_m;
            r_bv <= w_g_ok;
        end
    dot_t        w_bd;
    wire         w_bv = (w_bn == SPRITE) ? r_spr_v : (w_bn != BACK) && r_bv;
    assign w_bd = (w_bn == SPRITE) ? r_spr : r_bd;

    //-----------------------------------------------------------------------------------
    // The colours: the dots are settled in clocks 7-11. Colour RAM is asked for the top one
    // in clock 7, the second in 8, the third (or the blur's) in 9, and answers two later;
    // the line colour in 6 (its low bits can come from a coefficient, 6.4). The rotated planes
    // read coefficients in 3 and 4, and before the line.
    //-----------------------------------------------------------------------------------
    dot_t w_3rd;
    assign w_3rd = w_blur ? w_bd : w_pa.thi;
    wire [10:0] w_c_i = r_ph[6] ? {r_lc_i[10:7], w_r_lc_v ? w_r_lc : r_lc_i[6:0]} : r_ph[8] ? w_pa.sec.rgb[10:0] :
                        r_ph[9] ? (w_fine ? r_pb.top.rgb[10:0] : w_3rd.rgb[10:0]) :
                        r_ph[10] ? r_pb.sec.rgb[10:0] : w_pa.top.rgb[10:0];
    assign o_c_adr = w_r_c_v ? w_r_c_adr : (w_crmode == 2'd2) ? w_c_i[9:0]
                                        : {w_crmode[0] && !w_crmode[1] && w_c_i[10], w_c_i[9:1]};

    logic [1:0]  r_c_half;
    logic        r_c_msb;                       // the top colour's MSB (9.2)
    logic [23:0] w_c_rgb, r_c_top, r_c_sec, r_c_thi, r_c_line;
    logic [23:0] r_b_top, r_b_sec, r_b_line, r_m_line;      // the second dot's; the line's in use
    logic        r_b_msb;
    wire         w_c_msb = (w_crmode == 2'd2 || !r_c_half[1]) ? i_c_dat[31] : i_c_dat[15];
    pile_t       w_pm;
    assign w_pm = r_ph[10] ? w_pa : r_pb;
    assign w_c_rgb = (w_crmode == 2'd2) ? i_c_dat[23:0]
                                        : rgb555(r_c_half[1] ? i_c_dat[14:0] : i_c_dat[30:16]);
    // what else the calculation needs of the dots, from clock 11
    logic [2:0]  r_m_top, r_m_sec, r_m_thi;     // which screens
    logic        r_m_cc, r_m_srgb, r_m_trgb, r_m_dark, r_m_bv;
    logic [4:0]  r_m_ratio;
    always_ff @(posedge i_clk) begin
        r_c_half <= {r_c_half[0], w_c_i[0]};
        if (r_ph[8]) begin
            r_c_line <= w_c_rgb;
            r_b_line <= r_c_line;               // the dot before's
        end
        if (r_ph[9]) begin
            r_c_top <= w_pa.top.direct ? w_pa.top.rgb : w_c_rgb;
            r_c_msb <= w_pa.top.direct || w_c_msb;
        end
        if (r_ph[10]) r_c_sec <= w_pa.sec.direct ? w_pa.sec.rgb : w_c_rgb;
        if (r_ph[11]) begin
            r_c_thi  <= w_3rd.direct ? w_3rd.rgb : w_c_rgb;
            r_m_line <= r_c_line;
            r_b_top  <= r_pb.top.direct ? r_pb.top.rgb : w_c_rgb;
            r_b_msb  <= r_pb.top.direct || w_c_msb;
        end
        if (r_ph[12]) r_b_sec <= r_pb.sec.direct ? r_pb.sec.rgb : w_c_rgb;
        if (r_ph[10] || (r_ph[13] && w_fine)) begin
            r_m_top   <= w_pm.top.n;
            r_m_sec   <= w_pm.sec.n;
            r_m_thi   <= w_pm.thi.n;
            r_m_cc    <= w_pm.top.cc && !w_pm.nocc &&
                         (!w_pm.top.msb || (r_ph[10] ? r_c_msb : r_b_msb));
            r_m_srgb  <= w_pm.sec.direct;
            r_m_trgb  <= w_pm.thi.direct;
            r_m_dark  <= w_pm.dark;
            r_m_bv    <= w_bv;
            r_m_ratio <= w_pm.ratio;
        end
        if (r_ph[13] && w_fine) begin           // the second dot's, behind the first's
            r_c_top  <= r_b_top;
            r_c_sec  <= r_b_sec;
            r_m_line <= r_b_line;
        end
    end

    //-----------------------------------------------------------------------------------
    // Clock 12: the second image (12.1, table 12.2), and the blur's last two dots
    //-----------------------------------------------------------------------------------
    wire [15:0] w_lnclen = r16(9'h0E8);
    wire        w_c_m0   = (w_crmode == 2'd0);
    logic [1:0]  r_bh_v;
    logic [23:0] r_bh1, r_bh2, r_two, w_two;
    logic [2:0]  r_two_n, w_two_n;
    logic        r_two_no, w_two_no;            // no calculation with it
    always_comb begin
        logic ins, ext, s_on;
        logic [23:0] b1, b2;
        ins  = !w_ccctl[15] && (r_m_top == SPRITE ? w_lnclen[5] :
                                r_m_top != BACK && w_lnclen[{1'b0, r_m_top}]);
        ext  = w_ccctl[10] && !w_ccctl[15] && !w_fine;
        s_on = (r_m_sec != BACK) && w_ccctl[{1'b0, r_m_sec}];
        b1   = r_bh_v[0] ? r_bh1 : r_c_thi;
        b2   = r_bh_v[1] ? r_bh2 : r_c_thi;
        w_two_n = ins ? LINE : r_m_sec;
        w_two   = ins ? r_m_line : r_c_sec;
        // high resolution cannot add a palette dot with colour RAM modes 1 and 2 (table 12.1)
        w_two_no = w_fine && !w_c_m0 && (ins || !r_m_srgb);
        for (int c = 0; c < 3; c++) begin
            logic [7:0] l, s, t;
            l = r_m_line[8*c +: 8];
            s = r_c_sec[8*c +: 8];
            t = r_c_thi[8*c +: 8];
            if (ext && ins) begin
                if (w_ccctl[5] && (w_c_m0 || r_m_srgb))
                    w_two[8*c +: 8] = (s_on && (w_c_m0 || r_m_trgb))
                                      ? 8'((10'({l, 1'b0}) + 10'(s) + 10'(t)) >> 2)
                                      : 8'((9'(l) + 9'(s)) >> 1);
            end else if (ext && s_on && (w_c_m0 || r_m_trgb))
                w_two[8*c +: 8] = 8'((9'(s) + 9'(t)) >> 1);
            if (w_blur && r_m_bv && (r_m_top == w_bn || r_m_sec == w_bn))
                w_two[8*c +: 8] = 8'((10'({t, 1'b0}) + 10'(b1[8*c +: 8]) + 10'(b2[8*c +: 8])) >> 2);
        end
        if (w_blur && r_m_bv && (r_m_top == w_bn || r_m_sec == w_bn)) w_two_n = w_bn;
    end
    always_ff @(posedge i_clk)
        if (r_ph[12] || (r_ph[14] && w_fine)) begin
            r_two_no <= w_two_no;
            r_two   <= w_two;
            r_two_n <= w_two_n;
            r_bh1   <= r_c_thi;
            r_bh2   <= r_bh1;
            r_bh_v  <= {r_bh_v[0], r_m_bv && w_blur};
        end

    //-----------------------------------------------------------------------------------
    // Clock 13: colour calculation (12.1): by the ratio k, (top * (31 - k) + second *
    // (k + 1)) / 32, or the sum
    //-----------------------------------------------------------------------------------
    wire [15:0] w_ccrna  = r16(9'h108);
    wire [15:0] w_ccrnb  = r16(9'h10A);
    wire [15:0] w_ccrr   = r16(9'h10C);
    wire [15:0] w_ccrlb  = r16(9'h10E);
    wire [15:0] w_clofen = r16(9'h110);
    wire [15:0] w_clofsl = r16(9'h112);

    logic [4:0]  w_cc_k;
    logic [23:0] w_cc_rgb, r_cc_rgb;
    always_comb begin
        case (w_ccctl[9] ? r_two_n : r_m_top)
            SPRITE:  w_cc_k = r_m_ratio;
            LINE:    w_cc_k = w_ccrlb[4:0];
            3'd0:    w_cc_k = w_ccrna[4:0];
            3'd1:    w_cc_k = w_ccrna[12:8];
            3'd2:    w_cc_k = w_ccrnb[4:0];
            3'd3:    w_cc_k = w_ccrnb[12:8];
            RBG0:    w_cc_k = w_ccrr[4:0];
            default: w_cc_k = w_ccrlb[12:8];
        endcase
        for (int c = 0; c < 3; c++) begin
            logic [7:0]  a, b;
            logic [8:0]  sum;
            logic [13:0] mix;
            a   = r_c_top[8*c +: 8];
            b   = r_two[8*c +: 8];
            sum = 9'(a) + 9'(b);
            mix = 14'(a) * 14'(5'd31 - w_cc_k) + 14'(b) * (14'(w_cc_k) + 14'd1);
            w_cc_rgb[8*c +: 8] = (!r_m_cc || r_two_no) ? a : w_ccctl[8] ? (sum[8] ? 8'hFF : sum[7:0])
                                                          : mix[12:5];
        end
    end

    //-----------------------------------------------------------------------------------
    // Clock 14: colour offset A or B of the top screen, 9 bits with a sign, clipped (13);
    // with the display off, black or the back screen (DISP, BDCLMD)
    //-----------------------------------------------------------------------------------
    logic        r_t_act, r_t_hs, r_t_vs, r_black, r_dark;
    logic        r_u_act, r_u_hs, r_u_vs, r_w_act;
    logic [23:0] r_first;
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
        if (r_dark)                             // half of each (14.1)
            w_rgb = {1'b0, w_rgb[23:17], 1'b0, w_rgb[15:9], 1'b0, w_rgb[7:1]};
        if (r_black) w_rgb = 24'd0;
    end

    always_ff @(posedge i_clk) begin
        if (r_ph[6]) begin
            r_t_act <= i_act;   r_t_hs <= i_hs;   r_t_vs <= i_vs;
            r_u_act <= r_t_act; r_u_hs <= r_t_hs; r_u_vs <= r_t_vs;     // the dot before's
        end
        if (r_ph[13] || (r_ph[15] && w_fine)) begin
            r_cc_rgb <= w_tvmd[15] ? w_cc_rgb : rgb555(r_back);
            r_cc_n   <= w_tvmd[15] ? r_m_top  : BACK;
            r_dark   <= w_tvmd[15] && r_m_dark;
            if (r_ph[13]) r_w_act <= r_u_act;   // r_u_act can be the next dot's in clock 15
            r_black  <= !(r_ph[13] ? r_t_act : r_w_act) || (!w_tvmd[15] && !w_tvmd[8]);
        end
        if (!i_rst_n) o_pix_ce <= 1'b0;
        else          o_pix_ce <= r_ph[14] || (r_ph[16] && w_fine);
        // in high resolution the first dot waits for the second
        if (r_ph[14]) begin
            r_first <= w_rgb;
            {o_b, o_g, o_r} <= w_fine ? r_first : w_rgb;
            o_de <= w_fine ? r_u_act : r_t_act;
            o_hs <= w_fine ? r_u_hs  : r_t_hs;
            o_vs <= w_fine ? r_u_vs  : r_t_vs;
        end
        if (r_ph[16] && w_fine) {o_b, o_g, o_r} <= w_rgb;
    end

    wire unused = &{1'b0, w_spctl, w_craofb, pris, ccrs, fp, fc, fd, r_pb, w_pm, w_3rd, w_bd, w_lnclen, r_m_thi, r_a_c, r_back_adr, w_scrctl, w_ccctl, w_ccrna, w_ccrnb, w_ccrr, w_ccrlb, w_clofen, w_clofsl, w_ap, w_sp, w_fp, w_y_sum[7:0],
                    w_adr[0], i_c_dat[31:24], w_tvmd, w_ramctl, w_bgon, w_chctla, w_chctlb,
                    w_bmpna, w_plsz, w_mpofn, w_zmctl, w_craofa, w_prina, w_prinb, i_reg};
endmodule
`default_nettype wire
