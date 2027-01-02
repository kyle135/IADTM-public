//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2.sv
//  Module:      ss_vdp2
//  Description:
//      VDP2, the background processor: NBG0-NBG3, RBG0/RBG1, the sprite layer from
//      VDP1's front framebuffer, priority and colour calculation, and the display
//      timing (H/V counters, blanking to the SCU). Its 512 KB VRAM (four 128 KB banks)
//      and 4 KB colour RAM are inside the module: they are read every dot, and the
//      memory plan keeps them on chip.
//
//      Gate 3 step 3 (doc/SS_GATE3.md): the registers and the display timing. The
//      register area (H'000-H'11F, mirrored every 512 bytes) is an ss_regfile that
//      keeps what is written; these registers have behaviour (VDP2 manual 2.4-3.1):
//        TVMD    H'000  kept in flops too: DISP (bit 15), LSMD (7-6), VRESO (5-4),
//                       HRESO (1-0)
//        EXTEN   H'002  kept in flops too: EXLTEN (bit 9); a read latches HCNT and VCNT
//                       when EXLTEN is 0
//        TVSTAT  H'004  read only: VBLANK (bit 3; 1 also while DISP is 0), HBLANK (2),
//                       ODD (1; without interlace always 1), PAL (0, NTSC: 0)
//        VRSIZE  H'006  VRAMSZ (bit 15) kept; VER (3-0) reads 0
//        HCNT    H'008  read only: the dot at the latch, in HCT9-1; HCT0 is high
//                       resolution's second dot (table 2.3; VERIFY on the board)
//        VCNT    H'00A  read only: the line at the latch (VCT9-0); in double density
//                       the frame's line (table 2.4)
//      The timing, counted on i_ce_dot (the 320- or 352-mode dot clock, which the
//      board picks from o_hres352 = TVMD's HRESO bit 0): a line is 427 dots in the
//      320 modes and 455 in the 352 modes (decision I), the first 320 or 352 the
//      picture, the rest H-blank; a frame is 263 lines (NTSC), the first 224 or 240
//      (VRESO) the picture, the rest V-blank; interlaced, the even field has 262. o_vblank_in, o_vblank_out and o_hblank_in
//      are one-clock pulses as each starts. The counters run while the display is off.
//
//      Gate 5 step 2 (doc/SS_GATE5.md): VRAM and colour RAM, in ss_vdp2_mem. While the
//      picture reads VRAM (from 24 dots before each shown line to its last dot, DISP =
//      1), each dot is one of the slots T0-T7, counted from the line's first dot, and
//      the cycle pattern registers say whether the B-bus may use it (3.3):
//        a half not split (RAMCTL VRxMD = 0)   command E or F in the first register pair
//        a half split                          command E in both banks' registers
//      and a read for a plane that is not shown (4.1, 4.5, table 5.2) counts as E.
//      The picture is ss_vdp2_scroll (step 3 on), with the sprite layer (Gate 6 step 6):
//      at the start of each line VDP2 asks VDP1 to fetch the next shown line into its line
//      buffer (o_spr_load), so the first line is asked for one dot after the frame may have
//      changed; the picture reads each dot from there. The video comes out a fixed 13
//      fabric clocks after each i_ce_dot, one o_pix_ce a dot.
//  Date:        2026-12-20 (Gate 6 step 6: the sprite layer)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce_dot,             // Dot clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, colour RAM, registers)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 colour RAM, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Sprite layer reads (to ss_vdp1)          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_spr_load,           // Fetch line o_spr_line (one clock)
    output logic [8:0]    o_spr_line,
    output logic          o_spr_turn,           // Rotation parameter A for VDP1's rotated
    output logic [1:0][19:0] o_spr_beg,         // framebuffer (6.3): Xst and Yst, a sign and
    output logic [1:0][11:0] o_spr_stp,         // 10.9, and dX and dY, a sign and 2.9
    output logic          o_spr_half,           // Read dot o_spr_x of the line of this
    output logic [9:0]    o_spr_x,              // lowest bit from the line buffer, in half dots,
    output logic          o_spr_fine,           // (high resolution uses both halves)
    input  wire  [15:0]   i_spr_dat,            // two clocks later
    input  wire           i_spr_b8,             // 8 bits a dot
    //------------------------------------------//---------------------------------------
    // Timing outputs                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vblank_in,          // V-blank start pulse (SCU)
    output logic          o_vblank_out,         // V-blank end pulse (SCU)
    output logic          o_hblank_in,          // H-blank start pulse (SCU)
    output logic          o_vblank,             // In V-blank
    output logic          o_hblank,             // In H-blank
    output logic          o_v1_change,          // V-blank's last line starts (VDP1's frame)
    output logic          o_v1_vberase,         // V-blank's second line starts (VDP1's erase)
    output logic          o_hres352,            // 352/704-wide mode (clock choice)
    //------------------------------------------//---------------------------------------
    // Video out                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // One pixel
    output logic [7:0]    o_r,                  // Red
    output logic [7:0]    o_g,                  // Green
    output logic [7:0]    o_b,                  // Blue
    output logic          o_hs,                 // Horizontal sync
    output logic          o_vs,                 // Vertical sync
    output logic          o_de                  // Active picture
);
    localparam int V_TOTAL = 263;

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    wire        w_reg   = (i_b_sel == 2'd2);
    wire  [6:0] w_idx   = i_b_ofs[8:2];
    logic       w_rf_ready;
    logic [31:0] w_rf_rdat;

    ss_regfile #(.WORDS(128)) u_regs
    (   .i_clk   ( i_clk              ),
        .i_req   ( i_b_req && w_reg   ),
        .i_idx   ( w_idx              ),
        .i_we    ( i_b_we             ),
        .i_be    ( i_b_be             ),
        .i_wdat  ( i_b_wdat           ),
        .o_ready ( w_rf_ready         ),
        .o_rdat  ( w_rf_rdat          ));

    logic [15:0] r_tvmd, r_exten;
    logic        r_vramsz;
    logic [9:0]  r_hcnt, r_vcnt;
    logic [8:0]  r_dot;                         // 0 .. 454
    logic [8:0]  r_line;                        // 0 .. 262
    logic [6:0]  r_rd_idx;
    logic [31:0] r_spec;                        // the read value of words 1 and 2

    wire        w_disp  = r_tvmd[15];
    wire        w_352   = r_tvmd[0];
    wire        w_fine  = r_tvmd[1];            // high resolution: two dots a dot clock (2.1)
    wire        w_lace  = r_tvmd[7];            // interlaced; double density (2.2)
    wire        w_double = r_tvmd[7] && r_tvmd[6];
    logic       r_even;                         // the even field is on
    logic [2:0] r_sub;                          // clocks in the dot, up to 4
    // an interlaced frame has 525 lines
    wire [8:0]  w_vtot  = 9'(V_TOTAL) - 9'(w_lace && r_even);
    wire [8:0]  w_htot  = w_352 ? 9'd455 : 9'd427;
    wire [8:0]  w_hact  = w_352 ? 9'd352 : 9'd320;
    wire [8:0]  w_vact  = (r_tvmd[5:4] == 2'b01) ? 9'd240 : 9'd224;
    wire        w_hb    = (r_dot >= w_hact);
    wire        w_vb    = (r_line >= w_vact);
    wire [15:0] w_tvstat = {12'd0, w_vb || !w_disp, w_hb, !(w_lace && r_even), 1'b0};
    wire        w_first = i_b_req && w_reg && !w_rf_ready;  // the request's first clock

    //-----------------------------------------------------------------------------------
    // The registers again, in flops, all readable at once: for the slots and the picture.
    // Synthesis keeps only the words that are used.
    //-----------------------------------------------------------------------------------
    localparam int PRE = 24;                    // dots of fetching before a line
    localparam int PREP = 32;                   // dots from a line's preparation to it
    localparam int RLEAD = 4;                   // dots that RBG0 is ahead of the picture
    logic             w_rclr;
    logic [127:0][31:0] r_reg;                  // what the picture uses is kept
    wire [15:0] w_ramctl = r_reg[7'h03][15:0];  // H'00E
    wire [15:0] w_bgon   = r_reg[7'h08][31:16]; // H'020
    wire [15:0] w_chctla = r_reg[7'h0A][31:16]; // H'028
    wire [15:0] w_zmctl  = r_reg[7'h26][31:16]; // H'098
    logic             r_fetch;                  // the picture reads VRAM in this dot
    logic [2:0]       r_slot;                   // T0-T7

    always_ff @(posedge i_clk)
        if (!i_rst_n) r_reg <= '0;
        else begin
            if (w_rclr) begin                   // RPRCTL's bits last one line (6.3)
                r_reg[7'h2C][2:0]  <= '0;
                r_reg[7'h2C][10:8] <= '0;
            end
            if (w_first && i_b_we)
                for (int k = 0; k < 4; k++)
                    if (i_b_be[k]) r_reg[w_idx][8*k +: 8] <= i_b_wdat[8*k +: 8];
        end

    // The planes that can be shown together (4.5, table 5.2)
    logic [3:0] w_show;
    always_comb begin
        logic [2:0] c0;
        logic [1:0] c1;
        c0 = w_chctla[6:4];
        c1 = w_chctla[13:12];
        w_show = w_bgon[3:0];
        if (c0 > 3'd4) w_show[0] = 1'b0;                        // prohibited
        if (w_bgon[5:4] == 2'b11) w_show = 4'b0000;             // RBG1 is on
        if (w_show[0]) begin
            if (c0 == 3'd4) w_show[3:1] = 3'b000;
            if (c0 >= 3'd2 || w_zmctl[1] || (w_zmctl[0] && c0 == 3'd1)) w_show[2] = 1'b0;
        end
        if (w_show[1] && (c1[1] || w_zmctl[9] || (w_zmctl[8] && c1[0]))) w_show[3] = 1'b0;
    end

    // Which halves the B-bus may use in this dot
    logic [1:0] w_cpu_slot;
    always_comb begin
        logic [3:0][3:0] cmd;
        logic [3:0]      free, none;            // E or an unshown plane's read; F
        for (int b = 0; b < 4; b++) begin
            cmd[b]  = r_reg[7'h04 + 7'(b)][{~r_slot, 2'b00} +: 4];
            free[b] = (cmd[b] == 4'hE) || (!cmd[b][3] && !w_show[cmd[b][1:0]]);
            none[b] = (cmd[b] == 4'hF);
            // a bank that is RBG0's has no free slot (6.2)
            if ((w_bgon[4] && w_ramctl[2*(w_ramctl[8 + b/2] ? b : b/2*2) +: 2] != 2'd0) ||
                (w_bgon[5:4] == 2'b11 && b >= 2)) begin
                free[b] = 1'b0;
                none[b] = 1'b0;
            end
        end
        for (int h = 0; h < 2; h++)
            w_cpu_slot[h] = w_ramctl[8 + h] ? (free[2*h] && free[2*h + 1])
                                            : (free[2*h] || none[2*h]);
    end

    logic        w_mem_ready;
    logic [31:0] w_mem_rdat;
    logic [3:0][14:0] w_v_adr;
    logic [3:0][31:0] w_v_dat;
    logic [9:0]  w_c_adr;
    logic [31:0] w_c_dat;
    ss_vdp2_mem u_mem
    (   .i_clk     ( i_clk                  ),
        .i_rst_n   ( i_rst_n                ),
        .i_ce_dot  ( i_ce_dot               ),
        .i_req     ( i_b_req && !w_reg      ),
        .i_cram    ( i_b_sel == 2'd1        ),
        .i_ofs     ( i_b_ofs                ),
        .i_we      ( i_b_we                 ),
        .i_be      ( i_b_be                 ),
        .i_wdat    ( i_b_wdat               ),
        .o_ready   ( w_mem_ready            ),
        .o_rdat    ( w_mem_rdat             ),
        .i_open    ( !(r_fetch && w_disp)   ),
        .i_slot    ( w_cpu_slot             ),
        .i_crmode0 ( w_ramctl[13:12] == 2'd0 ),
        .i_v_adr   ( w_v_adr                ),
        .o_v_dat   ( w_v_dat                ),
        .i_c_adr   ( w_c_adr                ),
        .o_c_dat   ( w_c_dat                ));

    //-----------------------------------------------------------------------------------
    // The picture. The sync pulses sit in the middle of the blanks: the board's line
    // doubler makes its own from them.
    //-----------------------------------------------------------------------------------
    localparam int HS_FP = 24, HS_W = 32;       // dots after the picture; width
    localparam int VS_FP = 5, VS_W = 3;         // lines after a 240-line picture; width
    wire [8:0] w_line_next = (r_line + 9'd1 >= w_vtot) ? 9'd0 : r_line + 9'd1;
    // the first line is prepared before the field changes
    wire       w_even_next = w_lace && ((w_line_next == 9'd0) ? !r_even : r_even);
    wire       w_shown_next = (w_line_next < w_vact);
    // 8 lines earlier for 224 lines, so that both pictures are in the screen's middle
    wire [8:0] w_vs_l  = (w_vact == 9'd240) ? 9'(240 + VS_FP) : 9'(232 + VS_FP);
    wire [2:0] w_last  = w_fine ? 3'd3 : 3'd7;  // a cycle's last slot (3.3)
    wire       w_lead  = (r_dot + 9'd1 == w_htot - 9'(PRE));

    ss_vdp2_scroll u_scroll
    (   .i_clk    ( i_clk      ),
        .i_rst_n  ( i_rst_n    ),
        .i_ce_dot ( i_ce_dot   ),
        .i_reg    ( r_reg      ),
        .i_setup  ( w_shown_next && (r_dot + 9'd1 == w_htot - 9'(PREP)) ),
        .i_vnext  ( w_line_next[7:0] ),
        .i_even   ( w_even_next ),
        .i_fetch  ( r_fetch    ),
        .i_cycle  ( (w_lead && w_shown_next) || (r_fetch && r_slot == w_last) ),
        .i_slot   ( r_slot     ),
        .i_rstart ( w_shown_next && (r_dot + 9'd1 == w_htot - 9'(RLEAD)) ),
        .o_rclr   ( w_rclr     ),
        .i_act    ( !w_hb && !w_vb ),
        .i_hs     ( r_dot >= w_hact + 9'(HS_FP) && r_dot < w_hact + 9'(HS_FP + HS_W) ),
        .i_vs     ( r_line >= w_vs_l && r_line < w_vs_l + 9'(VS_W) ),
        .i_show   ( w_show     ),
        .i_hdot   ( r_dot      ),
        .i_line0  ( r_line[0]  ),
        .o_spr_turn ( o_spr_turn ),
        .o_spr_beg ( o_spr_beg ),
        .o_spr_stp ( o_spr_stp ),
        .o_spr_half ( o_spr_half ),
        .o_spr_x  ( o_spr_x    ),
        .i_spr_dat ( i_spr_dat ),
        .i_spr_b8 ( i_spr_b8   ),
        .o_v_adr  ( w_v_adr    ),
        .i_v_dat  ( w_v_dat    ),
        .o_c_adr  ( w_c_adr    ),
        .i_c_dat  ( w_c_dat    ),
        .o_pix_ce ( o_pix_ce   ),
        .o_r      ( o_r        ),
        .o_g      ( o_g        ),
        .o_b      ( o_b        ),
        .o_hs     ( o_hs       ),
        .o_vs     ( o_vs       ),
        .o_de     ( o_de       ));

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_tvmd <= '0; r_exten <= '0; r_vramsz <= 1'b0;
            r_hcnt <= '0; r_vcnt <= '0;
            r_dot <= '0; r_line <= '0; r_even <= 1'b0; r_sub <= '0;
            o_vblank_in <= 1'b0; o_vblank_out <= 1'b0; o_hblank_in <= 1'b0;
            o_v1_change <= 1'b0; o_v1_vberase <= 1'b0;
            o_spr_load <= 1'b0; o_spr_line <= '0;
            r_fetch <= 1'b0; r_slot <= '0;
            r_rd_idx <= '0; r_spec <= '0;
        end else begin
            // the request's first clock: writes to the registers with behaviour, the
            // read value of the status words, the counter latch
            if (w_first) begin
                r_rd_idx <= w_idx;
                if (i_b_we) begin
                    if (w_idx == 7'd0) begin
                        if (i_b_be[3]) r_tvmd[15:8]  <= i_b_wdat[31:24];
                        if (i_b_be[2]) r_tvmd[7:0]   <= i_b_wdat[23:16];
                        if (i_b_be[1]) r_exten[15:8] <= i_b_wdat[15:8];
                        if (i_b_be[0]) r_exten[7:0]  <= i_b_wdat[7:0];
                    end
                    if (w_idx == 7'd1 && i_b_be[1]) r_vramsz <= i_b_wdat[15];
                end else begin
                    if (w_idx == 7'd0 && i_b_be[1:0] != 2'b00 && !r_exten[9]) begin
                        r_hcnt <= {r_dot, w_fine && r_sub[2]};  // tables 2.3 and 2.4
                        r_vcnt <= w_double ? {r_line, r_even} : {1'b0, r_line};
                    end
                    r_spec <= (w_idx == 7'd1) ? {w_tvstat, r_vramsz, 15'd0}
                                              : {6'd0, r_hcnt, 6'd0, r_vcnt};
                end
            end

            // the timing
            o_vblank_in <= 1'b0; o_vblank_out <= 1'b0; o_hblank_in <= 1'b0;
            o_v1_change <= 1'b0; o_v1_vberase <= 1'b0;
            o_spr_load  <= 1'b0;
            r_sub <= i_ce_dot ? 3'd0 : r_sub[2] ? r_sub : r_sub + 3'd1;
            if (i_ce_dot) begin
                // the sprite layer: a line asks for the next one, one dot after the frame
                // may have changed
                if (r_dot == 9'd0 && w_shown_next) begin
                    o_spr_load <= 1'b1;
                    o_spr_line <= w_line_next;
                end
                // the picture's reads: the 24 dots before a shown line, and the line
                r_slot <= (r_slot == w_last) ? 3'd0 : r_slot + 3'd1;
                if (w_lead) begin
                    r_fetch <= w_shown_next;
                    r_slot  <= '0;
                end
                if (r_dot + 9'd1 == w_hact) r_fetch <= 1'b0;
                if (r_dot + 9'd1 >= w_htot) begin
                    r_dot <= '0;
                    if (r_line + 9'd1 >= w_vtot) begin
                        r_line <= '0;
                        r_even <= w_lace && !r_even;
                        o_vblank_out <= 1'b1;
                    end else begin
                        r_line <= r_line + 9'd1;
                        if (r_line + 9'd1 == w_vact) o_vblank_in <= 1'b1;
                        if (r_line == w_vact)        o_v1_vberase <= 1'b1;
                        if (r_line + 9'd1 == w_vtot - 9'd1) o_v1_change <= 1'b1;
                    end
                end else begin
                    r_dot <= r_dot + 9'd1;
                    if (r_dot + 9'd1 == w_hact) o_hblank_in <= 1'b1;
                end
            end
        end
    end

    // the read data: words 0-2 from the flops above, the rest from the register file
    always_comb begin
        o_b_ready = w_reg ? w_rf_ready : w_mem_ready;
        o_b_rdat  = w_mem_rdat;
        if (w_reg) begin
            o_b_rdat = w_rf_rdat;
            if (r_rd_idx == 7'd0) o_b_rdat = {r_tvmd, r_exten};
            if (r_rd_idx == 7'd1 || r_rd_idx == 7'd2) o_b_rdat = r_spec;
        end
    end

    assign o_vblank     = w_vb;
    assign o_hblank     = w_hb;
    assign o_hres352    = w_352;
    assign o_spr_fine   = w_fine;

    wire unused = &{1'b0, i_b_ofs[1:0], w_bgon, w_chctla, w_ramctl,
                     w_zmctl, w_line_next[8]};
endmodule
`default_nettype wire
