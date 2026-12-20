//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_tex.sv
//  Module:      ss_vdp1_tex
//  Description:
//      A sprite's colours (Saturn Gate 6 step 4, doc/SS_GATE6.md; VDP1 manual 5.1, 5.2, 6.3, 6.4):
//      takes the dots of ss_vdp1_line and gives each its colour from the character pattern, or
//      CMDCOLR for the commands without one. Four stages.
//
//        Character data comes through a cache of 4 KB, 32 blocks of 128 bytes, one a place, so the
//        rows of a small sprite come in one burst. It is emptied at each command (i_cmd), as the
//        CPU may have changed VRAM since. A row is at most 1,008 bytes, 9 blocks, so all of it
//        is there at once.
//
//        For each line (i_known): if it differs from the last in row, length or direction, its
//        row's blocks are fetched and, where end codes count, the row is searched for the second
//        one on the way, 8 bytes a clock; nothing from there on is drawn. The search covers the
//        dots a smaller sprite leaves out too (VERIFY G).
//
//        High speed shrink (HSS, fewer dots than the row has) takes the even or odd dots (EOS) and
//        knows no end codes.
//
//        With Gouraud shading (i_gour) each line also gets its shade, stepped from i_ga to i_gb
//        (ss_vdp1_ramp), and each dot its own (o_shade), lines without a pattern too.
//
//      i_abort drops the dots; o_busy stays until no read is on its way.
//  Date:        2026-12-20 (step 5: shades)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_tex
(   input  wire                 i_clk,          // Fabric clock
    input  wire                 i_rst_n,        // Active-low synchronous reset
    input  wire                 i_abort,
    output logic                o_busy,         // Dots or reads under way
    // The command
    input  wire                 i_cmd,          // A new command (one clock), what follows is steady
    input  wire                 i_tex,          // It has a character pattern
    input  wire  [15:0]         i_pmod,
    input  wire  [15:0]         i_colr,
    input  wire  [15:0]         i_srca,
    input  wire  [5:0]          i_wide,         // Width / 8
    input  wire                 i_hflip,
    input  wire                 i_eos,          // FBCR's EOS, of this frame
    // The line
    input  wire                 i_known,        // A new line (one clock)
    input  wire  [7:0]          i_row,          // Its row of the pattern
    input  wire  [11:0]         i_len,          // Its dots - 1
    input  wire                 i_back,         // Drawn from its end
    input  wire                 i_gour,         // Gouraud shading: the line's shades at its ends
    input  wire  [14:0]         i_ga,
    input  wire  [14:0]         i_gb,
    // Dots in
    input  wire                 i_valid,
    output logic                o_ready,
    input  wire                 i_first,
    input  wire                 i_new,
    input  wire  signed [12:0]  i_x,
    input  wire  signed [12:0]  i_y,
    // Dots out
    output logic                o_valid,
    input  wire                 i_ready,
    output logic signed [12:0]  o_x,
    output logic signed [12:0]  o_y,
    output logic [14:0]         o_shade,
    output logic                o_keep,         // 0: nothing to draw
    output logic [15:0]         o_color,
    // Memory port client (ss_vdp1_mem): reads
    output logic                o_req,
    output logic [19:3]         o_adr,
    output logic [3:0]          o_len,
    output logic                o_rbusy,        // Reads on their way
    input  wire                 i_gnt,
    input  wire                 i_rvalid,
    input  wire                 i_rlast,
    input  wire  [63:0]         i_rdat
);
    wire  [2:0] w_mode = i_pmod[5:3];
    wire        w_c4   = (w_mode <= 3'd1);      // 4 bits a dot
    wire        w_c16  = (w_mode >= 3'd5);      // 16
    wire        w_clut = (w_mode == 3'd1);
    wire  [8:0] w_w    = {i_wide, 3'b000};
    wire  [9:0] w_rowb = w_c4 ? {2'b00, w_w[8:1]} : w_c16 ? {w_w, 1'b0} : {1'b0, w_w};

    //-----------------------------------------------------------------------------------
    // The line wanted, and what is ready
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] { T_IDLE, T_CLUT, T_CLUTW, T_ROW, T_TAG, T_WAIT, T_SCAN, T_SCANW,
                               T_PICK, T_GOUR } state_t;
    state_t      r_st;
    logic        r_pend;                        // a line waits to be made ready
    logic        r_have;                        // r_row and the rest are ready
    logic [7:0]  r_row;
    logic [11:0] r_len;
    logic        r_back;
    logic [18:0] r_at;                          // where the row starts
    wire         w_fast = i_pmod[12] && r_len + 12'd1 < {3'd0, w_w};
    wire         w_ends = !i_pmod[7] && !w_fast;
    wire  [8:0]  w_use  = w_fast ? {1'b0, w_w[8:1]} : w_w;
    wire         w_down = i_hflip ^ r_back;     // towards lower dots
    wire  [17:0] w_mul  = r_row * w_rowb;

    //-----------------------------------------------------------------------------------
    // Four stages: A the dot's number in the row, B where that is, C the data, D the colour
    //-----------------------------------------------------------------------------------
    logic               r_av, r_bv, r_cv;
    logic signed [12:0] r_ax, r_ay, r_bx, r_by, r_cx, r_cy;
    logic [10:0]        r_brel, r_crel;         // in 4-bit units from the row's first beat
    wire                w_go   = !o_valid || i_ready;
    wire                w_dry  = !r_av && !r_bv && !r_cv;
    wire                w_open = (!i_tex && !i_gour) || (r_st == T_IDLE && !r_pend && r_have);
    assign o_ready = w_go && w_open;
    wire                w_in   = i_valid && o_ready;

    logic [8:0] w_dot;
    logic       w_pbusy;
    logic       r_pstart;
    ss_vdp1_pick u_pick
    (   .i_clk   ( i_clk    ),
        .i_rst_n ( i_rst_n  ),
        .i_start ( r_pstart ),
        .i_w     ( w_use    ),
        .i_last  ( r_len    ),
        .i_back  ( r_back   ),
        .o_busy  ( w_pbusy  ),
        .i_first ( w_in && i_first ),
        .i_next  ( w_in && i_new && !i_first ),
        .o_dot   ( w_dot    ));

    logic [14:0] w_shade;
    logic        w_gbusy;
    logic [14:0] r_bsh, r_csh;
    ss_vdp1_ramp u_ramp
    (   .i_clk   ( i_clk    ),
        .i_rst_n ( i_rst_n  ),
        .i_start ( r_pstart && i_gour ),
        .i_a     ( r_back ? i_gb : i_ga ),
        .i_b     ( r_back ? i_ga : i_gb ),
        .i_n     ( r_len    ),
        .o_busy  ( w_gbusy  ),
        .i_first ( w_in && i_first ),
        .i_next  ( w_in && i_new && !i_first ),
        .o_v     ( w_shade  ));
    wire w_ready = !w_pbusy && !w_gbusy && !r_pstart;    // the line's picks and shades

    wire [8:0]  w_turn = i_hflip ? w_use - 9'd1 - w_dot : w_dot;
    wire [8:0]  w_u    = w_fast ? {w_turn[7:0], i_eos} : w_turn;
    wire [10:0] w_urel = w_c4 ? {2'b00, w_u} : w_c16 ? {w_u, 2'b00} : {1'b0, w_u, 1'b0};
    wire [10:0] w_rel  = w_urel + {7'd0, r_at[2], 3'b000};

    //-----------------------------------------------------------------------------------
    // The cache
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [63:0] r_mem [512];
    logic [63:0] r_dat;
    logic [31:0] r_tagv;
    logic [6:0]  r_tag [32];
    logic [3:0][4:0] r_into;                    // [0] the place of the burst arriving
    logic [2:0]  r_out;                         // bursts on their way
    logic [3:0]  r_beat;

    logic [11:0] r_blk, r_bend;                 // block being looked at, the row's last
    wire  [4:0]  w_set  = r_blk[4:0];
    wire         w_hit  = r_tagv[w_set] && r_tag[w_set] == r_blk[11:5];
    wire  [18:0] w_end  = r_at + {9'd0, w_rowb} - 19'd1;
    wire         w_get  = (r_st == T_TAG) && !w_hit && !r_out[2];

    assign o_req = (w_get || r_st == T_CLUT) && !i_abort;
    assign o_adr = (r_st == T_CLUT) ? {1'b0, i_colr[15:2], 2'b00} : {1'b0, r_blk, 4'd0};
    assign o_len = (r_st == T_CLUT) ? 4'd3 : 4'd15;

    // The search for the second end code
    logic [6:0]  r_sb;                          // beat being read
    logic        r_sv;                          // r_dat holds beat r_sd
    logic [6:0]  r_sd;
    logic        r_one;                         // one was met
    logic        r_stop;                        // from r_stopat on, nothing is drawn
    logic [10:0] r_stopat;
    wire  [8:0]  w_rown = {8'd0, r_at[2]} + {1'b0, w_rowb[9:2]} - 9'd1;  // the row's last 4 bytes
    wire  [6:0]  w_sbl  = w_rown[7:1];
    wire         w_slast = w_down ? (r_sb == 7'd0) : (r_sb == w_sbl);

    logic [15:0] w_code, w_codr, w_c2nd;        // end codes by their first 4 bits; in the
    logic [3:0]  w_at;                          // order met; the one that stops
    always_comb begin
        w_code = '0;
        for (int k = 0; k < 16; k++) begin
            if (w_c4)                        w_code[k] = (r_dat[63 - 4*k -: 4] == 4'hF);
            else if (w_c16 && k % 4 == 0)    w_code[k] = (r_dat[63 - 4*k -: 16] == 16'h7FFF);
            else if (!w_c16 && k % 2 == 0)   w_code[k] = (r_dat[63 - 4*k -: 8] == 8'hFF);
        end
        if (r_sd == 7'd0 && r_at[2])          w_code[7:0]  = '0;
        if (r_sd == w_sbl && !w_rown[0])      w_code[15:8] = '0;
        for (int k = 0; k < 16; k++) w_codr[k] = w_down ? w_code[15-k] : w_code[k];
        w_c2nd = r_one ? w_codr : w_codr & (w_codr - 16'd1);
        w_at = '0;
        for (int k = 15; k >= 0; k--) if (w_c2nd[k]) w_at = 4'(k);
        if (w_down) w_at = ~w_at;
    end

    wire [6:0] w_rbeat = (r_st == T_SCAN) ? r_sb : r_brel[10:4];
    always_ff @(posedge i_clk) begin
        if (i_rvalid && r_st != T_CLUTW) r_mem[{r_into[0], r_beat}] <= i_rdat;
        if (w_go || r_st == T_SCAN) r_dat <= r_mem[r_at[11:3] + {2'b00, w_rbeat}];
    end

    logic [63:0] r_clut [4];
    always_ff @(posedge i_clk) if (i_rvalid && r_st == T_CLUTW) r_clut[r_beat[1:0]] <= i_rdat;

    //-----------------------------------------------------------------------------------
    // The data's colour
    //-----------------------------------------------------------------------------------
    wire [15:0] w_word = r_dat[63 - 16*32'(r_crel[3:2]) -: 16];
    wire [7:0]  w_byte = r_crel[1] ? w_word[7:0] : w_word[15:8];
    wire [3:0]  w_nib  = r_crel[0] ? w_byte[3:0] : w_byte[7:4];
    wire [63:0] w_lut  = r_clut[w_nib[3:2]];
    logic [15:0] w_col;
    logic        w_end_c, w_zero;
    always_comb begin
        w_end_c = w_c4 ? (w_nib == 4'hF) : w_c16 ? (w_word == 16'h7FFF) : (w_byte == 8'hFF);
        w_zero  = w_c4 ? (w_nib == 4'h0) : w_c16 ? (w_word == 16'h0)    : (w_byte == 8'h0);
        case (w_mode)
            3'd0:    w_col = {i_colr[15:4], w_nib};
            3'd1:    w_col = w_lut[63 - 16*32'(w_nib[1:0]) -: 16];
            3'd2:    w_col = {i_colr[15:6], w_byte[5:0]};
            3'd3:    w_col = {i_colr[15:7], w_byte[6:0]};
            3'd4:    w_col = {i_colr[15:8], w_byte};
            default: w_col = w_word;
        endcase
    end
    wire w_past = r_stop && (w_down ? r_crel <= r_stopat : r_crel >= r_stopat);

    assign o_rbusy = (r_out != 3'd0);
    assign o_busy = r_av || r_bv || r_cv || o_valid || r_out != 3'd0 || r_st != T_IDLE;

    wire w_push = o_req && i_gnt;
    wire w_pop  = i_rvalid && i_rlast;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= T_IDLE; r_pend <= 1'b0; r_have <= 1'b0; r_row <= '0; r_len <= '0;
            r_back <= 1'b0; r_at <= '0; r_pstart <= 1'b0;
            r_av <= 1'b0; r_bv <= 1'b0; r_cv <= 1'b0; o_valid <= 1'b0;
            r_ax <= '0; r_ay <= '0; r_bx <= '0; r_by <= '0; r_cx <= '0; r_cy <= '0;
            r_brel <= '0; r_crel <= '0; r_bsh <= '0; r_csh <= '0; o_shade <= '0; o_x <= '0; o_y <= '0; o_keep <= 1'b0; o_color <= '0;
            r_tagv <= '0; r_into <= '0; r_out <= '0; r_beat <= '0; r_blk <= '0; r_bend <= '0;
            r_sb <= '0; r_sv <= 1'b0; r_sd <= '0; r_one <= 1'b0; r_stop <= 1'b0; r_stopat <= '0;
        end else begin
            logic [3:0][4:0] v_into;
            logic [2:0]      v_out;
            r_pstart <= 1'b0;

            // the stages
            if (w_go) begin
                r_av    <= w_in;
                r_ax    <= i_x;
                r_ay    <= i_y;
                r_bv    <= r_av;
                r_bx    <= r_ax;
                r_by    <= r_ay;
                r_brel  <= w_rel;
                r_bsh   <= w_shade;
                r_csh   <= r_bsh;
                o_shade <= r_csh;
                r_cv    <= r_bv;
                r_cx    <= r_bx;
                r_cy    <= r_by;
                r_crel  <= r_brel;
                o_valid <= r_cv;
                o_x     <= r_cx;
                o_y     <= r_cy;
                o_color <= i_tex ? w_col : i_colr;
                o_keep  <= !i_tex || !(w_past || (w_ends && w_end_c) || (!i_pmod[6] && w_zero));
            end

            // reads
            v_into = r_into;
            v_out  = r_out;
            if (i_rvalid) r_beat <= i_rlast ? 4'd0 : r_beat + 4'd1;
            if (w_pop) begin
                v_into = {5'd0, r_into[3:1]};
                v_out  = v_out - 3'd1;
            end
            if (w_push) begin
                v_into[v_out[1:0]] = w_set;
                v_out              = v_out + 3'd1;
            end
            r_into <= v_into;
            r_out  <= v_out;
            if (w_push && r_st == T_TAG) begin
                r_tagv[w_set] <= 1'b1;
                r_tag[w_set]  <= r_blk[11:5];
            end

            r_sv <= (r_st == T_SCAN);
            r_sd <= r_sb;
            if (r_sv && !r_stop) begin
                if (w_c2nd != '0) begin
                    r_stop   <= 1'b1;
                    r_stopat <= {r_sd, w_at};
                end
                if (w_codr != '0) r_one <= 1'b1;
            end

            // a line made ready
            if (i_known && (i_tex || i_gour)) begin
                if (!r_have || i_gour || i_row != r_row || i_len != r_len || i_back != r_back) begin
                    r_pend <= 1'b1;
                end
            end
            unique case (r_st)
                T_IDLE: if (r_pend && w_dry) begin
                    r_pend   <= 1'b0;
                    r_have   <= 1'b0;
                    r_row    <= i_row;
                    r_len    <= i_len;
                    r_back   <= i_back;
                    r_pstart <= 1'b1;
                    r_st     <= i_tex ? T_ROW : T_GOUR;
                end
                T_CLUT:  if (i_gnt) r_st <= T_CLUTW;
                T_CLUTW: if (w_pop) r_st <= T_IDLE;
                T_ROW: begin
                    r_at   <= {i_srca[15:2], 5'd0} + {1'b0, w_mul};
                    r_stop <= 1'b0;
                    r_one  <= 1'b0;
                    r_st   <= T_PICK;
                end
                T_PICK: begin                   // the row's first and last block
                    r_blk  <= r_at[18:7];
                    r_bend <= w_end[18:7];
                    r_st   <= T_TAG;
                end
                T_TAG: if (w_hit || w_push) begin
                    r_blk <= r_blk + 12'd1;
                    if (r_blk == r_bend) r_st <= T_WAIT;
                end
                T_WAIT: if (r_out == 3'd0) begin
                    r_sb <= w_down ? w_sbl : 7'd0;
                    if (w_ends) r_st <= T_SCAN;
                    else if (w_ready) begin
                        r_have <= 1'b1;
                        r_st   <= T_IDLE;
                    end
                end
                T_SCAN: begin
                    r_sb <= w_down ? r_sb - 7'd1 : r_sb + 7'd1;
                    if (w_slast || r_stop) r_st <= T_SCANW;
                end
                T_GOUR: if (w_ready) begin                      // a line without a pattern
                    r_have <= 1'b1;
                    r_st   <= T_IDLE;
                end
                default: if (!r_sv && w_ready) begin            // T_SCANW
                    r_have <= 1'b1;
                    r_st   <= T_IDLE;
                end
            endcase

            if (i_cmd) begin
                r_have <= 1'b0;
                r_pend <= 1'b0;
                r_tagv <= '0;
                if (i_tex && w_clut) r_st <= T_CLUT;
            end
            if (i_abort) begin
                r_av <= 1'b0; r_bv <= 1'b0; r_cv <= 1'b0; o_valid <= 1'b0;
                r_pend <= 1'b0; r_have <= 1'b0; r_sv <= 1'b0;
                r_st <= T_IDLE;
            end
        end
    end

    wire unused = &{1'b0, i_pmod[15:13], i_pmod[11:8], i_pmod[2:0], i_srca[1:0], w_end[6:0], w_rown[8]};
endmodule
`default_nettype wire
