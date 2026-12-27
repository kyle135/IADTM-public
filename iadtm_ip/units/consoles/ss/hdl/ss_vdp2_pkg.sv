//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_pkg.sv
//  Module:      ss_vdp2_pkg
//  Description:
//      What VDP2's normal planes (ss_vdp2_scroll) and its rotated one (ss_vdp2_rot) have
//      in common: a plane's settings, a pattern name (4.6), and a dot of a plane, from its
//      longword of character data to its colour, priority and special functions (4.3, 10,
//      11.2, 12.2). Section numbers are the VDP2 User's Manual's.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
package ss_vdp2_pkg;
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
        logic        bmpr, bmcc;                // The bitmap's special function bits
        logic [1:0]  prm, ccm;                  // Special priority and calculation modes
        logic [7:0]  codes;                     // Special function code A or B
        logic        cc;                        // Colour calculation enable
        logic        mosaic;
    } plane_t;

    typedef struct packed {                     // What a pattern name says (4.6)
        logic        vf, hf;
        logic        pr, cc;                    // special priority, colour calculation
        logic [6:0]  pal;
        logic [14:0] num;
    } name_t;

    typedef struct packed {
        logic [2:0]  n;                         // 0-3 NBG0-NBG3, or one of those below
        logic [2:0]  prio;                      // 0: nothing there
        logic        cc;                        // colour calculation is allowed, or, if
        logic        msb;                       // msb, when the colour's top bit is set
        logic        direct;                    // rgb is the colour, not an address
        logic [23:0] rgb;                       // {B, G, R}, or colour RAM's 11 bits
    } dot_t;
    // the other screens' numbers: their bits in most registers, but the back screen's
    localparam logic [2:0] RBG0 = 3'd4, LINE = 3'd5, SPRITE = 3'd6, BACK = 3'd7;

    function automatic logic [23:0] rgb555(input logic [14:0] c);       // 3.4
        rgb555 = {c[14:10], 3'd0, c[9:5], 3'd0, c[4:0], 3'd0};
    endfunction

    function automatic logic [1:0] l2_of(input logic [2:0] colors);
        case (colors)
            3'd0:       l2_of = 2'd0;
            3'd1:       l2_of = 2'd1;
            3'd2, 3'd3: l2_of = 2'd2;
            default:    l2_of = 2'd3;
        endcase
    endfunction

    // A pattern name of one word, with the supplement in the pattern name control register
    function automatic name_t short_name(input plane_t p, input logic [15:0] d);
        short_name.pr  = p.pnc[9];
        short_name.cc  = p.pnc[8];
        short_name.vf  = d[11] && !p.pnc[14];
        short_name.hf  = d[10] && !p.pnc[14];
        short_name.pal = (p.colors == 3'd0) ? {p.pnc[7:5], d[15:12]} : {d[14:12], 4'd0};
        case ({p.big, p.pnc[14]})
            2'b00:   short_name.num = {p.pnc[4:0], d[9:0]};
            2'b01:   short_name.num = {p.pnc[4:2], d[11:0]};
            2'b10:   short_name.num = {p.pnc[4:2], d[9:0], p.pnc[1:0]};
            default: short_name.num = {p.pnc[4],   d[11:0], p.pnc[1:0]};
        endcase
    endfunction

    // The pattern name in a longword: two words, or one, in its lower half or its upper
    function automatic name_t name_in(input plane_t p, input logic [31:0] d, input logic half);
        name_in = p.pnc[15] ? short_name(p, half ? d[15:0] : d[31:16])
                            : '{vf: d[31], hf: d[30], pr: d[29], cc: d[28], pal: d[22:16],
                                num: d[14:0]};
    endfunction

    // Dot x of the 8, 4, 2 or 1 in a longword of plane n: {shown, the dot}. pal, pr and cc
    // are its character's palette and special function bits.
    function automatic logic [$bits(dot_t):0] dot_in(input plane_t p, input logic [2:0] n,
            input logic [31:0] d, input logic [2:0] x, input logic [6:0] pal,
            input logic pr, input logic cc);
        logic [3:0]  c4;
        logic [7:0]  c8;
        logic [15:0] c16;
        logic [10:0] code;
        logic [2:0]  pair;                      // the code's low four bits: one of 8 pairs
        logic        seen, match;
        dot_t        o;
        c4       = d[{~x, 2'b00} +: 4];
        c8       = d[{~x[1:0], 3'b000} +: 8];
        c16      = d[{~x[0], 4'b0000} +: 16];
        o.n      = n;
        o.direct = (p.colors >= 3'd3);
        case (p.colors)
            3'd0:    begin code = {pal, c4};      seen = |c4;        pair = c4[3:1];  end
            3'd1:    begin code = {pal[6:4], c8}; seen = |c8;        pair = c8[3:1];  end
            3'd2:    begin code = c16[10:0];      seen = |c16[10:0]; pair = c16[3:1]; end
            3'd3:    begin code = '0;             seen = c16[15];    pair = '0;       end
            default: begin code = '0;             seen = d[31];      pair = '0;       end
        endcase
        code[10:8] = code[10:8] + p.craofs;                             // 10.1
        o.rgb = !o.direct ? {13'd0, code} : (p.colors == 3'd3) ? rgb555(c16[14:0]) : d[23:0];
        match = !o.direct && p.codes[pair];     // 10.3
        case (p.prm)                            // table 11.2
            2'd1:    o.prio = {p.prio[2:1], pr};
            2'd2:    o.prio = {p.prio[2:1], pr && match};
            default: o.prio = p.prio;
        endcase
        case (p.ccm)                            // table 12.3; mode 3 by the colour
            2'd1:    o.cc = p.cc && cc;
            2'd2:    o.cc = p.cc && cc && match;
            default: o.cc = p.cc;
        endcase
        o.msb  = (p.ccm == 2'd3);
        dot_in = {seen || p.opaque, o};
    endfunction
endpackage
`default_nettype wire
