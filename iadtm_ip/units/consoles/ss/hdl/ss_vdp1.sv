//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1.sv
//  Module:      ss_vdp1
//  Description:
//      VDP1, the sprite and polygon processor. It walks the command tables in its
//      512 KB VRAM and draws into the back framebuffer of two 256 KB framebuffers; VDP2
//      reads the front one as its sprite layer.
//
//      Memories: VRAM and both framebuffers are outside the module, on one port of 64 bits
//      (ss_v1_axi puts them in the DDR): o_mem_adr[19] = 0 VRAM (512 KB), 1 framebuffers
//      (bit 18 picks the buffer). Everything goes through it, the CPU's accesses too, so
//      VDP1 reads what the CPU wrote before it started a draw.
//
//      Saturn Gate 6 steps 2 to 4 (doc/SS_GATE6.md): registers, frames, the command walk,
//      sprites, polygons, polylines and lines, with colour calculation (step 5). VDP2 reads
//      the framebuffer on display through a line buffer that it asks to fetch each next
//      line into (ss_vdp1_disp, step 6).
//
//      Registers (VDP1 manual 4.x): H'00-H'17, mirrored every 32 bytes, are an ss_regfile
//      that keeps what is written, so the write-only ones read back. Behaviour:
//        TVMR   H'00  TVM works at once; VBE is looked at one line into V-blank
//        FBCR   H'02  FCM and FCT are looked at when the frame may change; EOS, DIE and
//                     DIL are taken at a change
//        PTMR   H'04  PTM = 01 starts a draw when written; PTM = 10 at each change
//        EWDR, EWLR, EWRR  H'06-H'0A  taken at a change
//        ENDR   H'0C  a write ends the draw
//        EDSR   H'10  read only: CEF (bit 1) the current draw read END, BEF (bit 0) CEF
//                     as it was at the last change or start of a draw
//        LOPR   H'12  read only: COPR as it was at the last change
//        COPR   H'14  read only: the address / 8 of the table being processed
//        MODR   H'16  read only: VER = 1 (15-12), PTM1 (8), EOS, DIE, DIL, FCM from FBCR
//                     (7-4), VBE and TVM from TVMR (3-0), as written
//
//      Frames (4.2). i_change comes just before the display starts (2.1), one line early
//      so that VDP2 can read the first line ahead. Then:
//        FCM = 0            the buffers change places every time
//        FCM = 1, FCT = 1   they change if FBCR was written since the last time (FCT
//                           counts for one field), or if V-blank erase was on
//        FCM = 1, FCT = 0   no change; if FBCR was written, this field erases
//      The buffer on display is erased in the V-blank that ends its field, one line in
//      (i_vberase): after every field with FCM = 0, after a manual erase field, and with
//      VBE. The console erases while it displays; nobody can see the difference, as only
//      VDP1 reaches that buffer. At a change a draw under way is broken off, and one
//      starts if PTM = 10. If the erase is late the draw waits, as the erase goes first on the
//      memory port (ss_vdp1_mem), and so do the CPU's accesses to that framebuffer.
//  Date:        2026-12-21 (step 7: the CPU's access is registered before the memory port)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_mem_rst_n,          // The memory port's reset (power-on only)
    //------------------------------------------//---------------------------------------
    // B-bus (VRAM, framebuffer, registers)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_b_req,              // Cycle request
    input  wire  [1:0]    i_b_sel,              // 0 VRAM, 1 framebuffer, 2 registers
    input  wire  [18:0]   i_b_ofs,              // Offset in the window
    input  wire           i_b_we,               // Write
    input  wire  [3:0]    i_b_be,               // Byte enables
    input  wire  [31:0]   i_b_wdat,             // Write data
    output logic          o_b_ready,            // Cycle done
    output logic [31:0]   o_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // VRAM and framebuffer memory port         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Command (see ss_v1_axi)
    output logic          o_mem_we,             // Write
    output logic [19:3]   o_mem_adr,            // Byte address of the first beat
    output logic [3:0]    o_mem_len,            // Beats - 1
    output logic [63:0]   o_mem_wdat,           // Write data, lowest address on top
    output logic [7:0]    o_mem_wstrb,          // Byte strobes, likewise
    input  wire           i_mem_gnt,            // Command taken
    input  wire           i_mem_rvalid,         // Read beat
    input  wire           i_mem_rlast,          // Last beat of its read
    input  wire  [63:0]   i_mem_rdat,           // Read data, lowest address on top
    //------------------------------------------//---------------------------------------
    // Display: VDP2 sprite layer               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_change,             // VDP2: the frame may change (one clock)
    input  wire           i_vberase,            // VDP2: one line into V-blank (one clock)
    input  wire           i_spr_load,           // VDP2: fetch this line (one clock)
    input  wire  [8:0]    i_spr_line,
    input  wire           i_spr_turn,           // VDP2: the rotated line starts (one clock)
    input  wire  [1:0][19:0] i_spr_beg,         // with its first X, Y, a sign and 10.9
    input  wire  [1:0][11:0] i_spr_stp,         // and their steps, a sign and 2.9
    input  wire           i_spr_half,           // VDP2: dot i_spr_x of the line buffer's
    input  wire  [9:0]    i_spr_x,              // half i_spr_half, in half dots,
    input  wire           i_spr_fine,           // VDP2 is in high resolution
    output logic [15:0]   o_spr_dat,            // two clocks later
    output logic          o_spr_b8,             // 8 bits a dot
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_draw_end            // Draw end (to the SCU)
);
    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    wire        w_reg   = (i_b_sel == 2'd2);
    wire  [2:0] w_idx   = i_b_ofs[4:2];
    logic       w_rf_ready;
    logic [31:0] w_rf_rdat;

    ss_regfile #(.WORDS(8)) u_regs
    (   .i_clk   ( i_clk              ),
        .i_req   ( i_b_req && w_reg   ),
        .i_idx   ( w_idx              ),
        .i_we    ( i_b_we             ),
        .i_be    ( i_b_be             ),
        .i_wdat  ( i_b_wdat           ),
        .o_ready ( w_rf_ready         ),
        .o_rdat  ( w_rf_rdat          ));

    logic [3:0]  r_tvmr;                        // VBE, TVM
    logic [4:0]  r_fbcr;                        // EOS, DIE, DIL, FCM, FCT
    logic [1:0]  r_ptm;
    logic [15:0] r_ewdr, r_ewlr, r_ewrr;        // as written
    logic [15:0] r_x_ewdr, r_x_ewlr, r_x_ewrr;  // in force since the last change
    logic [2:0]  r_x_fbcr;                      // EOS, DIE, DIL, likewise
    logic        r_cef, r_bef;
    logic [15:0] r_lopr;
    logic [2:0]  r_rd_idx;

    wire w_first  = i_b_req && w_reg && !w_rf_ready;
    wire w_wr     = w_first && i_b_we;
    wire w_ptm_wr = w_wr && w_idx == 3'd1 && i_b_be[2];
    wire w_end_wr = w_wr && w_idx == 3'd3 && |i_b_be[3:2];

    //-----------------------------------------------------------------------------------
    // Frames
    //-----------------------------------------------------------------------------------
    logic r_dbuf;                               // the framebuffer being drawn
    logic r_armed;                              // FBCR written since the last i_change
    logic r_fld_erase;                          // this field erases what it displays
    logic r_vb_erased;                          // V-blank erase was on

    wire  w_fcm    = r_fbcr[1], w_fct = r_fbcr[0], w_vbe = r_tvmr[3];
    wire  w_swap   = i_change && (!w_fcm || (w_fct && (r_armed || r_vb_erased)));
    wire  w_start  = (w_ptm_wr && i_b_wdat[17:16] == 2'b01) || (w_swap && r_ptm == 2'b10);
    wire  w_stop   = w_end_wr || w_swap;
    wire  w_erase  = i_vberase && (r_fld_erase || w_vbe);

    logic w_er_busy, w_er_buf, w_end;
    logic [15:0] w_copr;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_tvmr <= '0; r_fbcr <= '0; r_ptm <= '0;
            r_ewdr <= '0; r_ewlr <= '0; r_ewrr <= '0;
            r_x_ewdr <= '0; r_x_ewlr <= '0; r_x_ewrr <= '0; r_x_fbcr <= '0;
            r_cef <= 1'b0; r_bef <= 1'b0; r_lopr <= '0; r_rd_idx <= '0;
            r_dbuf <= 1'b0; r_armed <= 1'b0; r_fld_erase <= 1'b0; r_vb_erased <= 1'b0;
            o_draw_end <= 1'b0;
        end else begin
            if (w_first) r_rd_idx <= w_idx;
            if (w_wr) begin
                unique case (w_idx)
                    3'd0: begin
                        if (i_b_be[2]) r_tvmr <= i_b_wdat[19:16];
                        if (i_b_be[0]) r_fbcr <= i_b_wdat[4:0];
                    end
                    3'd1: begin
                        if (i_b_be[2]) r_ptm        <= i_b_wdat[17:16];
                        if (i_b_be[1]) r_ewdr[15:8] <= i_b_wdat[15:8];
                        if (i_b_be[0]) r_ewdr[7:0]  <= i_b_wdat[7:0];
                    end
                    3'd2: begin
                        if (i_b_be[3]) r_ewlr[15:8] <= i_b_wdat[31:24];
                        if (i_b_be[2]) r_ewlr[7:0]  <= i_b_wdat[23:16];
                        if (i_b_be[1]) r_ewrr[15:8] <= i_b_wdat[15:8];
                        if (i_b_be[0]) r_ewrr[7:0]  <= i_b_wdat[7:0];
                    end
                    default: ;
                endcase
            end

            if (i_vberase) r_vb_erased <= w_vbe;
            if (i_change) begin
                r_armed     <= 1'b0;
                r_vb_erased <= 1'b0;
                r_fld_erase <= !w_fcm || (!w_fct && r_armed);
            end
            if (w_wr && w_idx == 3'd0 && i_b_be[0]) r_armed <= 1'b1;
            if (w_swap) begin
                r_dbuf   <= !r_dbuf;
                r_lopr   <= w_copr;
                r_x_ewdr <= r_ewdr;
                r_x_ewlr <= r_ewlr;
                r_x_ewrr <= r_ewrr;
                r_x_fbcr <= r_fbcr[4:2];
            end

            o_draw_end <= w_end;
            if (w_swap || w_start) begin
                r_bef <= r_cef || w_end;        // END just read: that draw was whole
                r_cef <= 1'b0;
            end else if (w_end) r_cef <= 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // The memory port's clients: 0 display (step 6), 1 CPU, 2 erase, 3 drawing
    //-----------------------------------------------------------------------------------
    logic [3:0]        c_req, c_we, c_gnt, c_rvalid;
    logic [3:0][19:3]  c_adr;
    logic [3:0][3:0]   c_len;
    logic [3:0][63:0]  c_wdat;
    logic [3:0][7:0]   c_wstrb;
    logic              w_rlast;
    logic [63:0]       w_rdat;

    ss_vdp1_mem #(.N(4)) u_mem
    (   .i_clk        ( i_clk        ),
        .i_rst_n      ( i_mem_rst_n  ),
        .i_cli_rst_n  ( i_rst_n      ),
        .i_req        ( c_req        ),
        .i_we         ( c_we         ),
        .i_adr        ( c_adr        ),
        .i_len        ( c_len        ),
        .i_wdat       ( c_wdat       ),
        .i_wstrb      ( c_wstrb      ),
        .o_gnt        ( c_gnt        ),
        .o_rvalid     ( c_rvalid     ),
        .o_rlast      ( w_rlast      ),
        .o_rdat       ( w_rdat       ),
        .o_mem_req    ( w_m_req      ),
        .o_mem_we     ( o_mem_we     ),
        .o_mem_adr    ( o_mem_adr    ),
        .o_mem_len    ( o_mem_len    ),
        .o_mem_wdat   ( o_mem_wdat   ),
        .o_mem_wstrb  ( o_mem_wstrb  ),
        .i_mem_gnt    ( w_m_gnt      ),
        .i_mem_rvalid ( i_mem_rvalid ),
        .i_mem_rlast  ( i_mem_rlast  ),
        .i_mem_rdat   ( i_mem_rdat   ));

    // The framebuffers' copy in block RAM follows every write to them
    logic        w_m_req, w_f_hold;
    logic [18:3] w_f_adr;
    logic [63:0] w_f_dat;
    wire         w_m_fb  = o_mem_we && o_mem_adr[19];
    wire         w_m_gnt = i_mem_gnt && o_mem_req;
    assign o_mem_req = w_m_req && !(w_m_fb && w_f_hold);
    ss_vdp1_fbram u_fbram
    (   .i_clk    ( i_clk           ),
        .i_rst_n  ( i_mem_rst_n     ),
        .i_we     ( w_m_gnt && w_m_fb ),
        .i_adr    ( o_mem_adr[18:3] ),
        .i_len    ( o_mem_len       ),
        .i_wdat   ( o_mem_wdat      ),
        .i_wstrb  ( o_mem_wstrb     ),
        .o_hold   ( w_f_hold        ),
        .i_radr   ( w_f_adr         ),
        .o_rdat   ( w_f_dat         ));

    // The framebuffer on display, a line ahead, for VDP2
    ss_vdp1_disp u_disp
    (   .i_clk    ( i_clk          ),
        .i_rst_n  ( i_rst_n        ),
        .i_load   ( i_spr_load     ),
        .i_line   ( i_spr_line     ),
        .i_buf    ( !r_dbuf        ),
        .i_tvm    ( r_tvmr[2:0]    ),
        .o_busy   ( w_disp_busy    ),
        .i_turn   ( i_spr_turn     ),
        .i_beg    ( i_spr_beg      ),
        .i_stp    ( i_spr_stp      ),
        .o_f_adr  ( w_f_adr        ),
        .i_f_dat  ( w_f_dat        ),
        .i_half   ( i_spr_half     ),
        .i_x      ( i_spr_x        ),
        .i_fine   ( i_spr_fine     ),
        .o_dat    ( o_spr_dat      ),
        .o_b8     ( o_spr_b8       ),
        .o_req    ( c_req[0]       ),
        .o_adr    ( c_adr[0]       ),
        .o_len    ( c_len[0]       ),
        .i_gnt    ( c_gnt[0]       ),
        .i_rvalid ( c_rvalid[0]    ),
        .i_rdat   ( w_rdat         ));
    logic w_disp_busy;
    assign c_we[0]    = 1'b0;
    assign c_wdat[0]  = '0;
    assign c_wstrb[0] = '0;

    // The framebuffer being drawn is still being erased (a late erase)
    wire w_er_late = w_er_busy && w_er_buf == r_dbuf;

    //-----------------------------------------------------------------------------------
    // The CPU: VRAM and the framebuffer being drawn (2.1), a longword at a time. A write
    // is done when the memory takes it. The access is held in registers for a clock
    // (C_REQ) before it asks the memory: the bus path to it is long (Gate 6 step 7 build).
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { C_IDLE, C_REQ, C_READ, C_DONE } cpu_t;
    cpu_t        r_cpu;
    logic [31:0] r_cpu_dat;
    logic        r_c_fb, r_c_we;
    logic [18:2] r_c_ofs;
    logic [3:0]  r_c_be;
    logic [31:0] r_c_wdat;
    wire         w_cpu_on = i_b_req && !w_reg && r_cpu == C_IDLE;

    assign c_req[1]   = r_cpu == C_REQ && !(r_c_fb && w_er_late);
    assign c_we[1]    = r_c_we;
    assign c_adr[1]   = r_c_fb ? {1'b1, r_dbuf, r_c_ofs[17:3]} : {1'b0, r_c_ofs[18:3]};
    assign c_len[1]   = '0;
    assign c_wdat[1]  = {2{r_c_wdat}};
    assign c_wstrb[1] = r_c_ofs[2] ? {4'd0, r_c_be} : {r_c_be, 4'd0};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_cpu <= C_IDLE; r_cpu_dat <= '0;
            r_c_fb <= 1'b0; r_c_we <= 1'b0; r_c_ofs <= '0; r_c_be <= '0; r_c_wdat <= '0;
        end else begin
            unique case (r_cpu)
                C_IDLE: if (w_cpu_on) begin
                    r_c_fb   <= (i_b_sel == 2'd1);
                    r_c_we   <= i_b_we;
                    r_c_ofs  <= i_b_ofs[18:2];
                    r_c_be   <= i_b_be;
                    r_c_wdat <= i_b_wdat;
                    r_cpu    <= (i_b_be == 4'd0) ? C_DONE : C_REQ;
                end
                C_REQ: if (c_gnt[1]) r_cpu <= r_c_we ? C_DONE : C_READ;
                C_READ: if (c_rvalid[1]) begin
                    r_cpu_dat <= r_c_ofs[2] ? w_rdat[31:0] : w_rdat[63:32];
                    r_cpu     <= C_DONE;
                end
                default: if (!i_b_req) r_cpu <= C_IDLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Erase and drawing
    //-----------------------------------------------------------------------------------
    ss_vdp1_erase u_erase
    (   .i_clk   ( i_clk       ),
        .i_rst_n ( i_rst_n     ),
        .i_start ( w_erase     ),
        .i_buf   ( !r_dbuf     ),
        .i_tvm   ( r_tvmr[2:0] ),
        .i_ewdr  ( r_x_ewdr    ),
        .i_ewlr  ( r_x_ewlr    ),
        .i_ewrr  ( r_x_ewrr    ),
        .o_busy  ( w_er_busy   ),
        .o_buf   ( w_er_buf    ),
        .o_req   ( c_req[2]    ),
        .o_adr   ( c_adr[2]    ),
        .o_len   ( c_len[2]    ),
        .o_wdat  ( c_wdat[2]   ),
        .o_wstrb ( c_wstrb[2]  ),
        .i_gnt   ( c_gnt[2]    ));
    assign c_we[2] = 1'b1;

    logic         w_draw, w_abort, w_cmd_busy, w_cmd_buf;
    wire          w_draw_go = w_draw;
    wire          w_draw_done, w_drawn;
    assign        w_draw_done = w_drawn;
    logic         w_tab_req, w_tab_gnt, w_dot_req, w_dot_we;
    logic [19:3]  w_tab_adr, w_dot_adr;
    logic [3:0]   w_tab_len, w_dot_len;
    logic [255:0] w_table;
    logic [9:0]   w_sys_x, w_usr_x1, w_usr_x3;
    logic [8:0]   w_sys_y, w_usr_y1, w_usr_y3;
    logic [10:0]  w_loc_x, w_loc_y;

    ss_vdp1_cmd u_cmd
    (   .i_clk       ( i_clk       ),
        .i_rst_n     ( i_rst_n     ),
        .i_start     ( w_start     ),
        .i_stop      ( w_stop      ),
        .i_buf       ( r_dbuf      ),
        .o_busy      ( w_cmd_busy  ),
        .o_buf       ( w_cmd_buf   ),
        .o_end       ( w_end       ),
        .o_copr      ( w_copr      ),
        .o_draw      ( w_draw      ),
        .o_abort     ( w_abort     ),
        .i_draw_done ( w_draw_done ),
        .o_table     ( w_table     ),
        .o_sys_x     ( w_sys_x     ),
        .o_sys_y     ( w_sys_y     ),
        .o_usr_x1    ( w_usr_x1    ),
        .o_usr_y1    ( w_usr_y1    ),
        .o_usr_x3    ( w_usr_x3    ),
        .o_usr_y3    ( w_usr_y3    ),
        .o_loc_x     ( w_loc_x     ),
        .o_loc_y     ( w_loc_y     ),
        .o_req       ( w_tab_req   ),
        .o_adr       ( w_tab_adr   ),
        .o_len       ( w_tab_len   ),
        .i_gnt       ( w_tab_gnt   ),
        .i_rvalid    ( c_rvalid[3] && !w_draw ),
        .i_rlast     ( w_rlast     ),
        .i_rdat      ( w_rdat      ));

    ss_vdp1_draw u_draw
    (   .i_clk    ( i_clk       ),
        .i_rst_n  ( i_rst_n     ),
        .i_go     ( w_draw_go   ),
        .i_abort  ( w_abort     ),
        .o_done   ( w_drawn     ),
        .i_table  ( w_table     ),
        .i_buf    ( w_cmd_buf   ),
        .i_tvm    ( r_tvmr[2:0] ),
        .i_die    ( r_x_fbcr[1] ),
        .i_dil    ( r_x_fbcr[0] ),
        .i_eos    ( r_x_fbcr[2] ),
        .i_sys_x  ( w_sys_x     ),
        .i_sys_y  ( w_sys_y     ),
        .i_usr_x1 ( w_usr_x1    ),
        .i_usr_y1 ( w_usr_y1    ),
        .i_usr_x3 ( w_usr_x3    ),
        .i_usr_y3 ( w_usr_y3    ),
        .i_loc_x  ( w_loc_x     ),
        .i_loc_y  ( w_loc_y     ),
        .o_req    ( w_dot_req   ),
        .o_we     ( w_dot_we    ),
        .o_adr    ( w_dot_adr   ),
        .o_len    ( w_dot_len   ),
        .o_wdat   ( c_wdat[3]   ),
        .o_wstrb  ( c_wstrb[3]  ),
        .i_gnt    ( c_gnt[3] && !w_tab_req ),
        .i_rvalid ( c_rvalid[3] && w_draw ),
        .i_rlast  ( w_rlast     ),
        .i_rdat   ( w_rdat      ));

    // One client: the walk reads tables only while nothing is drawn
    assign c_req[3]  = w_tab_req || w_dot_req;
    assign c_we[3]   = !w_tab_req && w_dot_we;
    assign c_adr[3]  = w_tab_req ? w_tab_adr : w_dot_adr;
    assign c_len[3]  = w_tab_req ? w_tab_len : w_dot_len;
    assign w_tab_gnt = c_gnt[3] && w_tab_req;

    //-----------------------------------------------------------------------------------
    // The B-bus's answers
    //-----------------------------------------------------------------------------------
    wire [15:0] w_modr = {4'h1, 3'd0, r_ptm[1], r_fbcr[4:1], r_tvmr};
    always_comb begin
        o_b_ready = w_reg ? w_rf_ready : (r_cpu == C_DONE);
        o_b_rdat  = r_cpu_dat;
        if (w_reg) begin
            case (r_rd_idx)
                3'd4:    o_b_rdat = {14'd0, r_cef, r_bef, r_lopr};
                3'd5:    o_b_rdat = {w_copr, w_modr};
                default: o_b_rdat = w_rf_rdat;
            endcase
        end
    end


    wire unused = &{1'b0, i_ce, w_disp_busy, c_rvalid[2], w_cmd_busy,
                    i_b_ofs[1:0]};
endmodule
`default_nettype wire
