//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_vdp.sv
//  Module:      s32x_vdp
//  Description:
//      The 32X's VDP: its registers, palette and two frame buffers, the fill, and the
//      picture (s32x_line). Sega's 32X Hardware Manual, 3.2.3, 3.3 and 4.4.
//
//      Registers, word offsets from $A15180 and H'4100:
//
//        00  NTSC15(1) PRI7 240_6 M1-0         240 is kept and does nothing: NTSC only
//        02  SFT0
//        04  fill length 7-0, words less 1
//        06  fill address, words; a fill moves the low 8 bits on and keeps the high 8
//        08  fill data; a write starts the fill
//        0A  VBLK15 HBLK14 PEN13 FEN1 FS0      FS is the buffer on show; the rest read only
//
//      i_fm says whose all this is: 0 the Mega Drive's, 1 the SH-2s'. The other side's
//      writes are ignored and its reads give H'FFFF, both at once.
//
//      Frame buffer: both sides see the buffer that is not on show. A byte of 0 is not
//      written by a byte access, nor by any access through the overwrite image. FS changes
//      in V blank or while the mode is 0; a write at another time waits for that. FEN is
//      high in a fill, when accesses wait, and for the refresh, when they do not. A fill
//      takes 7 + 3 SH-2 clocks a word, and writes to its registers wait for its end.
//
//      Palette: the picture has it outside H and V blank in modes 1 and 3; accesses wait
//      for PEN.
//
//      Times: ready holds the Mega Drive for the manual's wait states (M_READ, M_PAL: the
//      clocks from a new address). The SH-2s' clocks a word are s32x_sh2's. Here their
//      frame buffer writes go through the manual's FIFO of four words, which empties one
//      in 5 clocks: a fifth write waits, and so does any other access until it is empty.
//      The FIFO is only a count, since the block RAM takes each write at once.
//
//      Both sides: select, address and data hold until ready. A read has i_*_rd; a write
//      has a one-clock pulse on i_*_wr while ready is high.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_vdp
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [5:0]  M_READ   = 6'd17,    // Mega Drive read: 2 wait states
    parameter logic [5:0]  M_PAL    = 6'd28,    // ... palette write: 3, a new address
    parameter logic [5:0]  M_PAL_2  = 6'd39     // ... the same address, from the last write
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_fm,                 // $A15100 D15: 0 Mega Drive, 1 SH-2s
    //------------------------------------------//---------------------------------------
    // Raster (s32x_raster)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [11:0]   i_h,                  // Master clock in the line
    input  wire  [ 8:0]   i_v,                  // Line
    input  wire           i_hblk,
    input  wire           i_vblk,
    //------------------------------------------//---------------------------------------
    // Mega Drive                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 2:0]   i_m_sel,              // {frame buffer, palette, registers}
    input  wire           i_m_over,             // ... through the overwrite image
    input  wire           i_m_rd,
    input  wire           i_m_wr,
    input  wire  [16:1]   i_m_adr,              // Word address
    input  wire  [ 1:0]   i_m_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_m_dat,
    output logic [15:0]   o_m_dat,
    output logic          o_m_ready,
    //------------------------------------------//---------------------------------------
    // SH-2s                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 2:0]   i_s_sel,              // {frame buffer, palette, registers}
    input  wire           i_s_over,
    input  wire           i_s_rd,
    input  wire           i_s_wr,
    input  wire  [16:1]   i_s_adr,
    input  wire  [ 1:0]   i_s_be,
    input  wire  [15:0]   i_s_dat,
    output logic [15:0]   o_s_dat,
    output logic          o_s_ready,
    output logic          o_s_full,             // H'4006 D15: the write FIFO is full
    output logic          o_s_empty,            // H'4006 D14: it is empty
    //------------------------------------------//---------------------------------------
    // Picture                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_on,                 // A dot of the 32X's picture
    output logic          o_pri,                // PRI for it
    output logic [15:0]   o_dot                 // {through, B, G, R}
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [11:0] H_PEN_ON  = 12'd2560 + 12'd24;
    localparam logic [11:0] H_PEN_OFF = 12'd3412; // s32x_line wants the first dot
    localparam logic [11:0] H_REFRESH = 12'd2560 + 12'd93; // 40 SH-2 clocks of H blank
    localparam logic [ 2:0] RAM_WAIT  = 3'd5;   // Clocks from an address to its word

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 1:0]  r_mode;
    logic         r_240, r_pri, r_sft;
    logic         r_fs, r_fs_next;              // The buffer on show, and the one asked for
    logic [ 7:0]  r_flen;                       // Fill: words less 1
    logic [15:0]  r_fadr, r_fdat;
    logic         r_fill;                       // A fill is on
    logic [ 7:0]  r_fleft;                      // Words after the next one
    logic [ 3:0]  r_fwait;                      // SH-2 clocks until the next one
    logic         r_pen;
    logic         r_refresh;
    logic [22:0]  r_key;                        // The access a clock ago
    logic [ 2:0]  r_age;                        // Clocks the memories have had for it
    logic [ 5:0]  r_mwait;                      // Clocks the Mega Drive still waits
    logic [ 2:0]  r_fifo;                       // Words in the SH-2s' write FIFO
    logic [ 2:0]  r_drain;                      // SH-2 clocks until one leaves
    logic [15:0]  r_fb_adr [2];                 // The two buffers' ports
    logic [ 1:0]  r_fb_we  [2];
    logic [15:0]  r_fb_dat;
    logic [15:0]  m_pal [0:255];
    logic [15:0]  r_pal_q, r_pal_dat;

    // Combinational signals
    logic [ 2:0]  c_sel;                        // The owner's access
    logic         c_over, c_rd, c_wr;
    logic [16:1]  c_adr;
    logic [ 1:0]  c_be;
    logic [15:0]  c_dat;
    logic         c_same;                       // It is the one of a clock ago
    logic         c_wok, c_rok;                 // A write can be taken; the word is there
    logic         c_ready;
    logic [15:0]  c_reg, c_q;
    logic         c_fen;
    logic         c_reg_wr;
    logic         c_fill_go, c_fill_wr;
    logic [ 1:0]  c_fb_we;
    logic [15:0]  c_fb_q [2];
    logic [15:0]  c_line_adr;
    logic [ 7:0]  c_line_pal;
    logic         c_pal_use;
    logic         c_s_push, c_s_out;

    //-----------------------------------------------------------------------------------
    // The owner's access
    //-----------------------------------------------------------------------------------
    assign c_sel  = i_fm ? i_s_sel  : i_m_sel;
    assign c_over = i_fm ? i_s_over : i_m_over;
    assign c_rd   = i_fm ? i_s_rd   : i_m_rd;
    assign c_wr   = i_fm ? i_s_wr   : i_m_wr;
    assign c_adr  = i_fm ? i_s_adr  : i_m_adr;
    assign c_be   = i_fm ? i_s_be   : i_m_be;
    assign c_dat  = i_fm ? i_s_dat  : i_m_dat;

    assign c_same = (r_key == {r_fs, i_fm, c_sel, c_rd, c_over, c_adr});

    always_ff @(posedge i_clk) begin : AGE
        r_key <= {r_fs, i_fm, c_sel, c_rd, c_over, c_adr};
        if (!i_rst_n || !c_same || (c_sel[1] && !r_pen) || (c_sel[2] && r_fill))
            r_age <= 3'd0;
        else if (r_age != RAM_WAIT)
            r_age <= r_age + 3'd1;
        if (!i_rst_n)            r_mwait <= 6'd0;
        else if (!c_same)        r_mwait <= c_rd ? M_READ : (c_sel[1] ? M_PAL : 6'd0);
        else if (i_m_wr)         r_mwait <= c_sel[1] ? M_PAL_2 : 6'd0;
        else if (r_mwait != '0)  r_mwait <= r_mwait - 6'd1;
    end : AGE

    always_comb begin : READY
        c_wok = 1'b1;
        if (c_sel[0]) c_wok = !r_fill || (c_adr[3:1] < 3'd2) || (c_adr[3:1] > 3'd4);
        if (c_sel[1]) c_wok = r_pen;
        if (c_sel[2]) c_wok = !r_fill;
        c_rok = c_sel[0] || (r_age == RAM_WAIT);
        if (i_fm) c_ready = (c_rd || !c_sel[2]) ? o_s_empty : !o_s_full;
        else      c_ready = c_same && (r_mwait == 6'd0);
        c_ready = c_ready && (c_rd ? (c_same && c_rok) : c_wok);
    end : READY

    assign c_q       = c_sel[0] ? c_reg : (c_sel[1] ? r_pal_dat : c_fb_q[!r_fs]);
    assign o_m_ready = i_fm  || c_ready;
    assign o_s_ready = !i_fm || c_ready;
    assign o_m_dat   = i_fm  ? 16'hFFFF : c_q;
    assign o_s_dat   = !i_fm ? 16'hFFFF : c_q;

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    assign c_reg_wr  = c_wr && c_sel[0];
    assign c_fill_go = c_reg_wr && (c_adr[3:1] == 3'd4);
    assign c_fen     = r_fill || r_refresh;

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_mode    <= 2'd0;
            r_240     <= 1'b0;
            r_pri     <= 1'b0;
            r_sft     <= 1'b0;
            r_flen    <= 8'd0;
            r_fdat    <= 16'd0;
            r_fs      <= 1'b0;
            r_fs_next <= 1'b0;
            r_pen     <= 1'b1;
            r_refresh <= 1'b0;
        end
        else begin
            if (c_reg_wr)
                case (c_adr[3:1])
                    3'd0: if (c_be[0]) {r_pri, r_240, r_mode} <= {c_dat[7:6], c_dat[1:0]};
                    3'd1: if (c_be[0]) r_sft     <= c_dat[0];
                    3'd2: if (c_be[0]) r_flen    <= c_dat[7:0];
                    3'd4: begin
                        if (c_be[1]) r_fdat[15:8] <= c_dat[15:8];
                        if (c_be[0]) r_fdat[ 7:0] <= c_dat[ 7:0];
                    end
                    3'd5: if (c_be[0]) r_fs_next <= c_dat[0];
                    default: ;
                endcase
            if (i_vblk || (r_mode == 2'd0)) r_fs <= r_fs_next;
            r_pen     <= i_vblk || !c_pal_use || ((i_h >= H_PEN_ON) && (i_h < H_PEN_OFF));
            r_refresh <= i_hblk && (i_h < H_REFRESH);
        end
    end : REGISTERS

    always_comb begin : READ
        case (c_adr[3:1])
            3'd0:    c_reg = {1'b1, 7'd0, r_pri, r_240, 4'd0, r_mode};
            3'd1:    c_reg = {15'd0, r_sft};
            3'd2:    c_reg = {8'd0, r_flen};
            3'd3:    c_reg = r_fadr;
            3'd4:    c_reg = r_fdat;
            3'd5:    c_reg = {i_vblk, i_hblk, r_pen, 11'd0, c_fen, r_fs};
            default: c_reg = 16'd0;
        endcase
    end : READ

    //-----------------------------------------------------------------------------------
    // Fill
    //-----------------------------------------------------------------------------------
    assign c_fill_wr = r_fill && i_ce && (r_fwait == 4'd0);

    always_ff @(posedge i_clk) begin : FILL
        if (!i_rst_n) begin
            r_fill  <= 1'b0;
            r_fleft <= 8'd0;
            r_fwait <= 4'd0;
            r_fadr  <= 16'd0;
        end
        else if (c_fill_go) begin
            r_fill  <= 1'b1;
            r_fleft <= r_flen;
            r_fwait <= 4'd9;                    // 7 and the first word's 3
        end
        else if (r_fill) begin
            if (c_fill_wr) begin
                r_fadr[7:0] <= r_fadr[7:0] + 8'd1;
                r_fleft     <= r_fleft - 8'd1;
                r_fwait     <= 4'd2;
                r_fill      <= (r_fleft != 8'd0);
            end
            else if (i_ce) r_fwait <= r_fwait - 4'd1;
        end
        else if (c_reg_wr && (c_adr[3:1] == 3'd3)) begin
            if (c_be[1]) r_fadr[15:8] <= c_dat[15:8];
            if (c_be[0]) r_fadr[ 7:0] <= c_dat[ 7:0];
        end
    end : FILL

    //-----------------------------------------------------------------------------------
    // The SH-2s' write FIFO: its time only
    //-----------------------------------------------------------------------------------
    assign o_s_full  = r_fifo[2];
    assign o_s_empty = (r_fifo == 3'd0);
    assign c_s_push  = i_fm && i_s_wr && i_s_sel[2];
    assign c_s_out   = i_ce && !o_s_empty && (r_drain == 3'd0);

    always_ff @(posedge i_clk) begin : FIFO
        if (!i_rst_n) begin
            r_fifo  <= 3'd0;
            r_drain <= 3'd4;
        end
        else begin
            r_fifo <= r_fifo + {2'd0, c_s_push} - {2'd0, c_s_out};
            if (o_s_empty || c_s_out) r_drain <= 3'd4;
            else if (i_ce)            r_drain <= r_drain - 3'd1;
        end
    end : FIFO

    //-----------------------------------------------------------------------------------
    // Frame buffers: one on show, the other for the fill and the owner
    //-----------------------------------------------------------------------------------
    always_comb begin : BYTES
        for (int b = 0; b < 2; b++)
            c_fb_we[b] = c_wr && c_sel[2] && c_be[b] &&
                         ((c_dat[8*b +: 8] != 8'd0) || (!c_over && (c_be == 2'b11)));
        if (r_fill) c_fb_we = {2{c_fill_wr}};
    end : BYTES

    always_ff @(posedge i_clk) begin : PORTS
        for (int k = 0; k < 2; k++) begin
            if (r_fs == k[0]) begin
                r_fb_adr[k] <= c_line_adr;
                r_fb_we [k] <= 2'b00;
            end
            else begin
                r_fb_adr[k] <= r_fill ? r_fadr : c_adr;
                r_fb_we [k] <= c_fb_we;
            end
        end
        r_fb_dat <= r_fill ? r_fdat : c_dat;
    end : PORTS

    for (genvar k = 0; k < 2; k++) begin : g_fb
        s32x_fb u_fb ( .i_clk ( i_clk ), .i_adr ( r_fb_adr[k] ), .i_we ( r_fb_we[k] ),
                       .i_dat ( r_fb_dat ), .o_dat ( c_fb_q[k] ) );
    end : g_fb

    //-----------------------------------------------------------------------------------
    // Palette
    //-----------------------------------------------------------------------------------
    logic [ 7:0]  c_pal_adr;
    assign c_pal_adr = r_pen ? c_adr[8:1] : c_line_pal;

    always_ff @(posedge i_clk) begin : PALETTE
        if (r_pen && c_wr && c_sel[1]) begin
            if (c_be[1]) m_pal[c_pal_adr][15:8] <= c_dat[15:8];
            if (c_be[0]) m_pal[c_pal_adr][ 7:0] <= c_dat[ 7:0];
        end
        r_pal_q   <= m_pal[c_pal_adr];
        r_pal_dat <= r_pal_q;
    end : PALETTE

    //-----------------------------------------------------------------------------------
    // Picture
    //-----------------------------------------------------------------------------------
    s32x_line u_line (
        .i_clk     ( i_clk     ), .i_rst_n   ( i_rst_n    ), .i_h       ( i_h          ), .i_v ( i_v ),
        .i_mode    ( r_mode    ), .i_pri     ( r_pri      ), .i_sft     ( r_sft        ),
        .o_fb_adr  ( c_line_adr ), .i_fb_dat ( c_fb_q[r_fs] ),
        .o_pal_use ( c_pal_use ), .o_pal_adr ( c_line_pal ), .i_pal_dat ( r_pal_dat    ),
        .o_on      ( o_on      ), .o_pri     ( o_pri      ), .o_dot     ( o_dot        )
    );

endmodule : s32x_vdp
`default_nettype wire
