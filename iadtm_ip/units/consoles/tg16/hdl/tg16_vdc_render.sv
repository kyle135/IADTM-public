//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_vdc_render.sv
//  Module:      tg16_vdc_render
//  Description:
//      The HuC6270's picture, one line at a time, for tg16_vdc. A line is composed into
//      one half of a background and a sprite line buffer while the other half is shown.
//
//      Composing line k (i_comp_go), on VRAM port B, in about 900 clocks of the 1,364:
//        1. Sprites: the 64 SAT entries are checked against raster line k + 64 (sprite Y
//           is raster-relative, as the chip's), one a clock; up to 16 16-pixel cells are
//           kept, in SAT order, and a 17th sets o_overflow.
//        2. Background: from BAT entry (pal[15:12], tile[11:0]) at row * width + column
//           (MWR[5:4] 32/64/128 columns, MWR[6] 32/64 rows); tile rows are planes 0/1 at
//           tile * 16 + row (low byte plane 0) and planes 2/3 eight words on, bit 7 the
//           leftmost pixel. Eight clocks a tile, the next tile fetched meanwhile.
//        3. Sprite cells, last kept first, so a lower SAT index overwrites: each cell row
//           is four words, planes 0-3 at cell * 64 + 16 * plane + row, bit 15 leftmost
//           (bit 0 with the horizontal flip). Sixteen clocks a cell.
//      SAT word 0 Y, 1 X (screen X + 32), 2 pattern (bits 10:1), 3 attributes: 3:0 palette,
//      7 in front of the background, 8 two cells wide, 11 horizontal flip, 13:12 height
//      16/32/64/64, 15 vertical flip. A sprite's cell is pattern | column | row << 1, with
//      the low pattern bits its size uses cleared.
//
//      Sprite 0 collision: cells of SAT entry 0 are drawn last; a line on which one of
//      their opaque pixels falls on an opaque pixel of another sprite (inside the display
//      width) gives o_collision. The other sprites' opaque pixels are marked in a
//      512-bit map cleared when the line starts.
//
//      SATB DMA (i_satb_go, in vertical blank): 256 words from VRAM[i_satb_adr] into the
//      internal SAT, then o_satb_done.
//
//      Scan-out: the VGA picture is clocks 123-634 of the 682-clock line and lines 0-479;
//      TG16 line t is VGA lines 2t and 2t + 1. On display lines (i_disp) the window is the
//      dot width (clipped to 512) at 2, 1.5 or 1 VGA clocks a dot (i_dot_div), from VGA
//      clock i_x0 (the part outside the picture is not seen, but is still read, so the
//      sprite half is cleared: i_width must fit before the line ends); the rest of the
//      picture is the overscan color, index
//      $100. A sprite pixel (index $100 | pal << 4 | color) shows if it is in front, or the
//      background pixel is color 0; a background pixel is pal << 4 | color, and color 0 is
//      index 0. The second VGA line of each TG16 line clears the sprite buffer as it reads.
//      Outputs are registered, two clocks after i_h / i_vl.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vdc_render
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Composition                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_comp_go,            // Compose a line (one clock)
    input  wire  [8:0]    i_comp_k,             // Display line number
    input  wire  [9:0]    i_comp_y,             // Its background row
    input  wire  [9:0]    i_comp_bxr,           // Its background X scroll
    input  wire  [2:0]    i_mwr,                // MWR[6:4]
    input  wire           i_bg_en,              // CR[7]
    input  wire           i_spr_en,             // CR[6]
    input  wire  [10:0]   i_width,              // Dots a line
    input  wire           i_satb_go,            // Start a SATB DMA (one clock)
    input  wire  [14:0]   i_satb_adr,           // DVSSR
    output logic          o_satb_done,          // One clock when it ends
    output logic          o_overflow,           // One clock: more than 16 cells on a line
    output logic          o_collision,          // One clock: sprite 0 met another sprite
    //------------------------------------------//---------------------------------------
    // VRAM port B                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [14:0]   o_vram_adr,           // Read address
    output wire           o_vram_en,            // Read enable
    input  wire  [15:0]   i_vram_dat,           // Data, one clock after the address
    //------------------------------------------//---------------------------------------
    // Scan-out                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [9:0]    i_h,                  // Clock in the VGA line (0-681)
    input  wire  [9:0]    i_vl,                 // VGA line (0-525)
    input  wire           i_disp,               // The TG16 line of i_vl is a display line
    input  wire  [9:0]    i_x0,                 // VGA clock of the window's first dot
    input  wire  [1:0]    i_dot_div,            // 0 /4, 1 /3, 2/3 /2
    input  wire  [9:0]    i_vsync_line,         // First of two VGA sync lines
    output logic [8:0]    o_pixel,              // VCE palette index
    output logic          o_pixel_active,       // Inside the VGA picture
    output logic          o_hsync,              // Active low
    output logic          o_vsync               // Active low
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [9:0] H_ACTIVE   = 10'd123;
    localparam logic [9:0] H_END      = 10'd635;
    localparam logic [9:0] HSYNC_END  = 10'd82;
    localparam logic [9:0] V_PICTURE  = 10'd480;

    typedef enum logic [2:0] { S_IDLE, S_SATB, S_EVAL, S_BG, S_SPR } t_state;

    //-----------------------------------------------------------------------------------
    //  Composition state
    //-----------------------------------------------------------------------------------
    t_state      r_st;
    logic        r_pend;                        // A line asked for during a SATB DMA
    logic        r_half;                        // Buffer half being composed
    logic [8:0]  r_k;
    logic [9:0]  r_y, r_bxr;
    logic [2:0]  r_mwr;
    logic        r_bg_en, r_spr_en;
    logic [9:0]  r_w;                           // Width, at most 512

    // SATB DMA
    logic [8:0]  r_si;                          // Word being read
    logic        r_si_v;                        // Last clock's read is a SAT word
    logic [7:0]  r_si_q;                        // Its index

    // Sprite evaluation
    logic [6:0]  r_s;                           // SAT entry being read
    logic        r_ev_v;                        // SAT data is for entry r_s - 1
    logic        r_ev_stop;                     // 16 cells kept: look no further
    logic [4:0]  r_ncell;
    logic [9:0]  r_cx   [0:15];
    logic [14:0] r_cadr [0:15];
    logic [3:0]  r_cpal [0:15];
    logic [15:0] r_cprio, r_chf, r_cs0;         // In front, flipped, from SAT entry 0
    logic [511:0] r_occ;                        // Opaque pixels of sprites other than 0
    wire  [63:0] w_sat_q;
    logic [5:0]  w_sat_radr;

    // Background
    logic [2:0]  r_j;                           // Clock in the tile
    logic [6:0]  r_ftx;                         // Map column being fetched
    logic signed [10:0] r_pix;                  // Pixel being written
    logic [3:0]  r_npal, r_cpal_bg;
    logic [10:0] r_ntile;
    logic [15:0] r_n01, r_n23, r_c01, r_c23;

    // Sprite cells
    logic [3:0]  r_sj;                          // Clock in the cell
    logic [4:0]  r_sfi;                         // Cell being fetched
    logic [4:0]  r_sleft;                       // Cells still to draw (the current one included)
    logic        r_scur_v;                      // The current cell is real (not the prologue)
    logic [15:0] r_np [0:3], r_cp [0:3];
    logic [9:0]  r_ncx, r_ccx;
    logic [3:0]  r_ncpal, r_ccpal;
    logic        r_ncprio, r_ccprio, r_nchf, r_cchf, r_ncs0, r_ccs0;

    // Line buffer writes
    logic        w_bg_we, w_sp_we;
    logic [9:0]  w_bg_wadr, w_sp_wadr;
    logic [7:0]  w_bg_wdat;
    logic [8:0]  w_sp_wdat;

    //-----------------------------------------------------------------------------------
    //  Sprite evaluation (combinational, on the SAT entry read last clock)
    //-----------------------------------------------------------------------------------
    wire  [15:0] q0 = w_sat_q[15:0],  q1 = w_sat_q[31:16];
    wire  [15:0] q2 = w_sat_q[47:32], q3 = w_sat_q[63:48];
    wire  [1:0]  w_cgy  = q3[13:12];
    wire         w_cgx  = q3[8];
    wire         w_hf   = q3[11];
    wire  [9:0]  w_row  = 10'({1'b0, r_k} + 10'd64 - q0[9:0]);
    wire         w_hit  = (w_cgy == 2'd0) ? (w_row < 10'd16) :
                          (w_cgy == 2'd1) ? (w_row < 10'd32) : (w_row < 10'd64);
    wire  [5:0]  w_hm1  = (w_cgy == 2'd0) ? 6'd15 : (w_cgy == 2'd1) ? 6'd31 : 6'd63;
    wire  [5:0]  w_rowf = q3[15] ? (w_hm1 - w_row[5:0]) : w_row[5:0];
    logic [9:0]  w_no;
    always_comb begin : PATTERN
        w_no = q2[10:1];
        if (w_cgx)          w_no[0]   = 1'b0;
        if (w_cgy == 2'd1)  w_no[1]   = 1'b0;
        if (w_cgy[1])       w_no[2:1] = 2'b00;
        w_no = w_no | {7'd0, w_rowf[5:4], 1'b0};
    end : PATTERN
    wire  [9:0]  w_cell_l = w_no | {9'd0, w_cgx && w_hf};
    wire  [9:0]  w_cell_r = w_no | {9'd0, !w_hf};
    wire  [9:0]  w_x0     = 10'(q1[9:0] - 10'd32);
    wire  [4:0]  w_need   = w_cgx ? 5'd2 : 5'd1;

    //-----------------------------------------------------------------------------------
    //  Background fetch address
    //-----------------------------------------------------------------------------------
    wire  [5:0]  w_ty = r_mwr[2] ? r_y[8:3] : {1'b0, r_y[7:3]};
    logic [14:0] w_bat;
    always_comb begin : BAT
        case (r_mwr[1:0])
            2'd0:    w_bat = {4'd0, w_ty, r_ftx[4:0]};
            2'd1:    w_bat = {3'd0, w_ty, r_ftx[5:0]};
            default: w_bat = {2'd0, w_ty, r_ftx[6:0]};
        endcase
    end : BAT

    //-----------------------------------------------------------------------------------
    //  VRAM port B address and line buffer writes
    //-----------------------------------------------------------------------------------
    assign o_vram_en  = 1'b1;
    assign w_sat_radr = r_s[5:0];

    wire  [3:0]  w_sbit  = r_cchf ? r_sj : 4'(4'd15 - r_sj);
    wire  [3:0]  w_scol  = {r_cp[3][w_sbit], r_cp[2][w_sbit], r_cp[1][w_sbit], r_cp[0][w_sbit]};
    wire  [9:0]  w_sx    = 10'(r_ccx + {6'd0, r_sj});
    wire  [2:0]  w_bbit  = 3'(3'd7 - r_j);
    wire  [3:0]  w_bcol  = {r_c23[{1'b1, w_bbit}], r_c23[{1'b0, w_bbit}],
                            r_c01[{1'b1, w_bbit}], r_c01[{1'b0, w_bbit}]};

    always_comb begin : PORTB
        o_vram_adr = 15'(i_satb_adr + {6'd0, r_si});
        w_bg_we   = 1'b0;
        w_bg_wadr = {r_half, r_pix[8:0]};
        w_bg_wdat = r_bg_en ? {r_cpal_bg, w_bcol} : 8'h00;
        w_sp_we   = 1'b0;
        w_sp_wadr = {r_half, w_sx[8:0]};
        w_sp_wdat = {r_ccprio, r_ccpal, w_scol};
        case (r_st)
            S_BG: begin
                case (r_j)
                    3'd0:    o_vram_adr = w_bat;
                    3'd1:    o_vram_adr = {i_vram_dat[10:0], 1'b0, r_y[2:0]};
                    default: o_vram_adr = {r_ntile, 1'b1, r_y[2:0]};
                endcase
                w_bg_we = (r_pix >= 0) && (r_pix < $signed({1'b0, r_w}));
            end
            S_SPR: begin
                o_vram_adr = 15'(r_cadr[r_sfi[3:0]] + {9'd0, r_sj[1:0], 4'd0});
                w_sp_we    = r_scur_v && (w_scol != 4'd0) && (w_sx < r_w);
            end
            default: ;
        endcase
    end : PORTB

    //-----------------------------------------------------------------------------------
    //  Composition
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COMPOSE
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_pend <= 1'b0; r_half <= 1'b0;
            r_k <= '0; r_y <= '0; r_bxr <= '0; r_mwr <= '0; r_bg_en <= 1'b0; r_spr_en <= 1'b0;
            r_w <= '0; r_si <= '0; r_si_v <= 1'b0; r_si_q <= '0;
            r_s <= '0; r_ev_v <= 1'b0; r_ev_stop <= 1'b0; r_ncell <= '0;
            r_cprio <= '0; r_chf <= '0; r_cs0 <= '0; r_occ <= '0;
            r_j <= '0; r_ftx <= '0; r_pix <= '0; r_npal <= '0; r_cpal_bg <= '0; r_ntile <= '0;
            r_n01 <= '0; r_n23 <= '0; r_c01 <= '0; r_c23 <= '0;
            r_sj <= '0; r_sfi <= '0; r_sleft <= '0; r_scur_v <= 1'b0;
            r_ncx <= '0; r_ccx <= '0; r_ncpal <= '0; r_ccpal <= '0;
            r_ncprio <= 1'b0; r_ccprio <= 1'b0; r_nchf <= 1'b0; r_cchf <= 1'b0;
            r_ncs0 <= 1'b0; r_ccs0 <= 1'b0;
            o_satb_done <= 1'b0; o_overflow <= 1'b0; o_collision <= 1'b0;
        end else begin
            o_satb_done <= 1'b0;
            o_overflow  <= 1'b0;
            o_collision <= 1'b0;
            r_si_v      <= 1'b0;

            if (i_comp_go) begin                        // Latch the line; start it next clock
                r_k <= i_comp_k; r_y <= i_comp_y; r_bxr <= i_comp_bxr; r_mwr <= i_mwr;
                r_bg_en <= i_bg_en; r_spr_en <= i_spr_en;
                r_w <= (i_width > 11'd512) ? 10'd512 : i_width[9:0];
                r_pend <= 1'b1;
            end
            if (i_satb_go) begin
                r_st <= S_SATB; r_si <= '0;
            end else if (r_pend && !i_comp_go && r_st != S_SATB) begin
                // Start the line (one still being composed is cut short)
                r_pend    <= 1'b0;
                r_half    <= !r_half;
                r_st      <= r_spr_en ? S_EVAL : S_BG;
                r_s       <= '0; r_ev_v <= 1'b0; r_ev_stop <= 1'b0; r_ncell <= '0;
                r_occ     <= '0;
                r_j       <= '0;
                r_ftx     <= r_bxr[9:3];
                r_pix     <= 11'(-11'sd8 - $signed({8'd0, r_bxr[2:0]}));
            end else begin
                case (r_st)
                    //-------------------------------------------------------------------
                    S_SATB: begin
                        if (r_si != 9'd256) r_si <= r_si + 9'd1;
                        r_si_v <= (r_si != 9'd256);
                        r_si_q <= r_si[7:0];
                        if (!r_si_v && r_si == 9'd256) begin
                            o_satb_done <= 1'b1;
                            r_st        <= S_IDLE;
                        end
                    end
                    //-------------------------------------------------------------------
                    S_EVAL: begin
                        if (r_s != 7'd64) r_s <= r_s + 7'd1;
                        r_ev_v <= (r_s != 7'd64);
                        if (r_ev_v && w_hit && !r_ev_stop) begin
                            if (r_ncell + w_need > 5'd16) begin
                                o_overflow <= 1'b1;
                                r_ev_stop  <= 1'b1;
                            end else begin
                                r_cx[r_ncell[3:0]]      <= w_x0;
                                r_cadr[r_ncell[3:0]]    <= {w_cell_l[8:0], 2'b00, w_rowf[3:0]};
                                r_cpal[r_ncell[3:0]]    <= q3[3:0];
                                r_cprio[r_ncell[3:0]]   <= q3[7];
                                r_chf[r_ncell[3:0]]     <= w_hf;
                                r_cs0[r_ncell[3:0]]     <= (r_s == 7'd1);   // Data is entry r_s - 1
                                if (w_cgx) begin
                                    r_cx[4'(r_ncell + 5'd1)]    <= 10'(w_x0 + 10'd16);
                                    r_cadr[4'(r_ncell + 5'd1)]  <= {w_cell_r[8:0], 2'b00, w_rowf[3:0]};
                                    r_cpal[4'(r_ncell + 5'd1)]  <= q3[3:0];
                                    r_cprio[4'(r_ncell + 5'd1)] <= q3[7];
                                    r_chf[4'(r_ncell + 5'd1)]   <= w_hf;
                                    r_cs0[4'(r_ncell + 5'd1)]   <= (r_s == 7'd1);
                                end
                                r_ncell <= r_ncell + w_need;
                                if (r_ncell + w_need == 5'd16) r_ev_stop <= 1'b1;
                            end
                        end
                        if (!r_ev_v && r_s == 7'd64) r_st <= S_BG;
                    end
                    //-------------------------------------------------------------------
                    S_BG: begin
                        r_j   <= r_j + 3'd1;
                        r_pix <= r_pix + 11'sd1;
                        case (r_j)
                            3'd1: begin r_npal <= i_vram_dat[15:12]; r_ntile <= i_vram_dat[10:0]; end
                            3'd2: r_n01 <= i_vram_dat;
                            3'd3: r_n23 <= i_vram_dat;
                            3'd7: begin
                                r_c01 <= r_n01; r_c23 <= r_n23; r_cpal_bg <= r_npal;
                                r_ftx <= r_ftx + 7'd1;
                            end
                            default: ;
                        endcase
                        if (r_pix == $signed({1'b0, r_w}) - 11'sd1) begin
                            // Background done: the sprite cells, last kept first
                            r_st     <= (r_ncell == 5'd0) ? S_IDLE : S_SPR;
                            r_sj     <= '0;
                            r_sfi    <= 5'(r_ncell - 5'd1);
                            r_sleft  <= r_ncell + 5'd1;          // The prologue as well
                            r_scur_v <= 1'b0;
                        end
                    end
                    //-------------------------------------------------------------------
                    S_SPR: begin
                        r_sj <= r_sj + 4'd1;
                        if (w_sp_we) begin                     // Sprite 0 collision
                            if (r_ccs0) begin
                                if (r_occ[w_sx[8:0]]) o_collision <= 1'b1;
                            end else
                                r_occ[w_sx[8:0]] <= 1'b1;
                        end
                        if (r_sj >= 4'd1 && r_sj <= 4'd4) r_np[2'(r_sj - 4'd1)] <= i_vram_dat;
                        if (r_sj == 4'd0) begin
                            r_ncx    <= r_cx[r_sfi[3:0]];
                            r_ncpal  <= r_cpal[r_sfi[3:0]];
                            r_ncprio <= r_cprio[r_sfi[3:0]];
                            r_nchf   <= r_chf[r_sfi[3:0]];
                            r_ncs0   <= r_cs0[r_sfi[3:0]];
                        end
                        if (r_sj == 4'd15) begin
                            r_cp[0] <= r_np[0]; r_cp[1] <= r_np[1]; r_cp[2] <= r_np[2]; r_cp[3] <= r_np[3];
                            r_ccx <= r_ncx; r_ccpal <= r_ncpal; r_ccprio <= r_ncprio; r_cchf <= r_nchf;
                            r_ccs0 <= r_ncs0;
                            r_scur_v <= 1'b1;
                            r_sfi    <= r_sfi - 5'd1;
                            r_sleft  <= r_sleft - 5'd1;
                            if (r_sleft == 5'd1) r_st <= S_IDLE;
                        end
                    end
                    default: ;
                endcase
            end
        end
    end : COMPOSE

    //-----------------------------------------------------------------------------------
    //  SAT: 64 entries of four words, written a word at a time by the SATB DMA
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  .D          ( 64                ),
        .N          ( 64                ),
        .A          ( 6                 ),
        .REGISTERED ( 1'b1              ))
    u_sat
    (   .i_aclk     ( i_clk             ), .i_arst_n ( 1'b1 ),
        .i_aadr     ( r_si_q[7:2]       ), .i_aena   ( 1'b1 ), .i_awena ( r_si_v ),
        .i_awstrb   ( 8'b11 << {r_si_q[1:0], 1'b0} ), .i_awdat ( {4{i_vram_dat}} ),
        .o_ardat    (                   ),
        .i_bclk     ( i_clk             ), .i_brst_n ( 1'b1 ),
        .i_badr     ( w_sat_radr        ), .i_bena   ( 1'b1 ), .i_bwena ( 1'b0 ),
        .i_bwstrb   ( 8'h00             ), .i_bwdat  ( 64'd0 ), .o_brdat ( w_sat_q ));

    //-----------------------------------------------------------------------------------
    //  Scan-out
    //-----------------------------------------------------------------------------------
    wire         w_v_pic  = (i_vl < V_PICTURE);
    logic [9:0]  r_dw;                          // Width of the line shown
    wire  [9:0]  w_x0s    = i_x0;
    wire  [2:0]  w_add    = (i_dot_div == 2'd0) ? 3'd3 : (i_dot_div == 2'd1) ? 3'd4 : 3'd6;

    logic        r_dhalf;                       // Half being shown
    logic [9:0]  r_dot;
    logic [2:0]  r_acc;
    logic        r_win, r_win_q, r_pic, r_pic_q, r_hs, r_hs_q, r_vs, r_vs_q;
    wire  [3:0]  w_sum    = {1'b0, r_acc} + {1'b0, w_add};
    wire         w_step   = r_win && (w_sum >= 4'd6);
    wire         w_clear  = w_step && i_vl[0];  // Second VGA line: clear as the dot ends
    wire  [7:0]  w_bg_q;
    wire  [8:0]  w_sp_q;

    always_ff @(posedge i_clk) begin : SCAN
        if (!i_rst_n) begin
            r_dhalf <= 1'b0; r_dw <= '0; r_dot <= '0; r_acc <= '0;
            r_win <= 1'b0; r_win_q <= 1'b0; r_pic <= 1'b0; r_pic_q <= 1'b0;
            r_hs <= 1'b1; r_hs_q <= 1'b1; r_vs <= 1'b1; r_vs_q <= 1'b1;
            o_pixel <= '0; o_pixel_active <= 1'b0; o_hsync <= 1'b1; o_vsync <= 1'b1;
        end else begin
            if (i_h == 10'd0 && !i_vl[0]) begin        // (the next line starts composing a clock later)
                r_dhalf <= r_half;
                r_dw    <= r_w;
            end
            if (i_h == w_x0s) begin                    // Shown from picture column w_x0s - 123
                // Every display line, seen or not, so that its sprite half is cleared
                r_dot <= '0; r_acc <= '0; r_win <= i_disp && (r_dw != 10'd0);
            end else if (r_win) begin
                if (w_sum >= 4'd6) begin
                    r_acc <= 3'(w_sum - 4'd6);
                    r_dot <= r_dot + 10'd1;
                    if (r_dot == r_dw - 10'd1) r_win <= 1'b0;
                end else
                    r_acc <= w_sum[2:0];
            end
            r_pic <= w_v_pic && (i_h >= H_ACTIVE) && (i_h < H_END);
            r_hs  <= (i_h >= HSYNC_END);
            r_vs  <= !((i_vl == i_vsync_line) || (i_vl == i_vsync_line + 10'd1));
            // Stage 2: the buffers' data for stage 1's address
            r_win_q <= r_win; r_pic_q <= r_pic; r_hs_q <= r_hs; r_vs_q <= r_vs;
            o_hsync <= r_hs_q;
            o_vsync <= r_vs_q;
            o_pixel_active <= r_pic_q;
            if (!r_pic_q)
                o_pixel <= 9'h000;
            else if (!r_win_q)
                o_pixel <= 9'h100;
            else if ((w_sp_q[3:0] != 4'd0) && (w_sp_q[8] || (w_bg_q[3:0] == 4'd0)))
                o_pixel <= {1'b1, w_sp_q[7:0]};
            else if (w_bg_q[3:0] != 4'd0)
                o_pixel <= {1'b0, w_bg_q};
            else
                o_pixel <= 9'h000;
        end
    end : SCAN

    // The outputs above use r_pic_q / r_win_q with the data read for r_dot one clock earlier:
    // o_hsync and o_vsync go through the same two registers, so all stay aligned.

    //-----------------------------------------------------------------------------------
    //  Line buffers: two halves of 512, port A composes, port B shows
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  .D          ( 8                 ),
        .N          ( 1024              ),
        .A          ( 10                ),
        .REGISTERED ( 1'b1              ))
    u_bg_buf
    (   .i_aclk     ( i_clk             ), .i_arst_n ( 1'b1 ),
        .i_aadr     ( w_bg_wadr         ), .i_aena   ( 1'b1 ), .i_awena ( w_bg_we ),
        .i_awstrb   ( 1'b1              ), .i_awdat  ( w_bg_wdat ), .o_ardat ( ),
        .i_bclk     ( i_clk             ), .i_brst_n ( 1'b1 ),
        .i_badr     ( {r_dhalf, r_dot[8:0]} ), .i_bena ( 1'b1 ), .i_bwena ( 1'b0 ),
        .i_bwstrb   ( 1'b0              ), .i_bwdat  ( 8'h00 ), .o_brdat ( w_bg_q ));

    true_dual_port_memory
    #(  .D          ( 9                 ),
        .N          ( 1024              ),
        .A          ( 10                ),
        .REGISTERED ( 1'b1              ),
        .READ_MODE_B( 0                 ))  // Read first: the clear does not hide the dot
    u_sp_buf
    (   .i_aclk     ( i_clk             ), .i_arst_n ( 1'b1 ),
        .i_aadr     ( w_sp_wadr         ), .i_aena   ( 1'b1 ), .i_awena ( w_sp_we ),
        .i_awstrb   ( 2'b11             ), .i_awdat  ( w_sp_wdat ), .o_ardat ( ),
        .i_bclk     ( i_clk             ), .i_brst_n ( 1'b1 ),
        .i_badr     ( {r_dhalf, r_dot[8:0]} ), .i_bena ( 1'b1 ), .i_bwena ( w_clear ),
        .i_bwstrb   ( 2'b11             ), .i_bwdat  ( 9'h000 ), .o_brdat ( w_sp_q ));

endmodule
`default_nettype wire
