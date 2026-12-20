//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_cmd.sv
//  Module:      ss_vdp1_cmd
//  Description:
//      VDP1's walk through the command table in VRAM (Saturn Gate 6 step 2, doc/SS_GATE6.md;
//      VDP1 manual 5.4, 6.1, 6.2, 7.1-7.3). From address 0 it reads a table of 32 bytes,
//      does what it says, and goes on as its jump field says until one with the END bit.
//
//        clipping and coordinates (8, 9, A) set the registers here
//        drawing (0, 1, 2, 4, 5, 6)         o_draw with the whole table on o_table, held until
//                                           i_draw_done
//        skipped tables, and the commands the manual prohibits, do nothing
//
//      i_start starts from address 0, also in the middle of a walk; i_stop ends it. Either
//      waits for a read on its way and, through o_abort, for the drawing under way to let go.
//      o_copr is the address / 8 of the table last read (COPR). o_end pulses when END is read.
//      o_buf is the framebuffer the walk draws in: i_buf when it started, so what is left of an
//      interrupted walk cannot reach the other one.
//
//      A call inside a subroutine replaces the return address, and a return outside one goes
//      on to the next table (the manual prohibits both; VERIFY D).
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_cmd
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Start from address 0 (one clock)
    input  wire           i_stop,               // Stop (one clock)
    input  wire           i_buf,                // The framebuffer to draw in
    output logic          o_busy,
    output logic          o_buf,
    output logic          o_end,                // END was read (one clock)
    output logic [15:0]   o_copr,
    // The drawing commands
    output logic          o_draw,               // Draw o_table, until i_draw_done
    output logic          o_abort,              // Let go: i_draw_done as soon as possible
    input  wire           i_draw_done,
    output logic [255:0]  o_table,              // The table, its first word on top
    output logic [9:0]    o_sys_x,              // System clipping: XC, YC
    output logic [8:0]    o_sys_y,
    output logic [9:0]    o_usr_x1,             // User clipping: XA, YA, XC, YC
    output logic [8:0]    o_usr_y1,
    output logic [9:0]    o_usr_x3,
    output logic [8:0]    o_usr_y3,
    output logic [10:0]   o_loc_x,              // Local coordinates, signed
    output logic [10:0]   o_loc_y,
    // Memory port client (ss_vdp1_mem): reads of 4 beats
    output logic          o_req,
    output logic [19:3]   o_adr,
    output logic [3:0]    o_len,
    input  wire           i_gnt,
    input  wire           i_rvalid,
    input  wire           i_rlast,
    input  wire  [63:0]   i_rdat
);
    typedef enum logic [2:0] { S_IDLE, S_REQ, S_READ, S_EXEC, S_DRAW } state_t;
    state_t      r_st;
    logic [13:0] r_adr, r_ret;                  // table addresses / 32
    logic        r_sub;                         // r_ret holds a return address
    logic        r_kill;                        // the walk is to end
    logic        r_again;                       // and to start again

    wire  [15:0] w_ctrl = o_table[255:240];
    wire  [15:0] w_link = o_table[239:224];
    wire         w_skip = w_ctrl[14];
    wire  [1:0]  w_jump = w_ctrl[13:12];
    wire  [3:0]  w_comm = w_ctrl[3:0];
    wire         w_draws = !w_skip && !w_comm[3] && w_comm != 4'd3 && w_comm != 4'd7;
    // words 6, 7 (XA, YA) and 10, 11 (XC, YC)
    wire  [15:0] w_xa = o_table[159:144], w_ya = o_table[143:128];
    wire  [15:0] w_xc = o_table[95:80],   w_yc = o_table[79:64];

    wire  [13:0] w_after = r_adr + 14'd1;
    logic [13:0] w_next;
    always_comb begin
        unique case (w_jump)
            2'd0:    w_next = w_after;
            2'd1:    w_next = w_link[15:2];
            2'd2:    w_next = w_link[15:2];
            default: w_next = r_sub ? r_ret : w_after;
        endcase
    end

    assign o_busy  = (r_st != S_IDLE);
    assign o_copr  = {r_adr, 2'b00};
    assign o_req   = (r_st == S_REQ) && !r_kill;
    assign o_adr   = {1'b0, r_adr, 2'b00};
    assign o_len   = 4'd3;
    assign o_draw  = (r_st == S_DRAW);
    assign o_abort = r_kill;

    wire w_break = i_start || i_stop;
    // the walk lets go on this clock: nothing on its way
    wire w_free  = (r_st == S_IDLE) || (r_st == S_REQ && !o_req) || (r_st == S_EXEC) ||
                   (r_st == S_DRAW && i_draw_done);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_adr <= '0; r_ret <= '0; r_sub <= 1'b0;
            r_kill <= 1'b0; r_again <= 1'b0;
            o_buf <= 1'b0; o_end <= 1'b0; o_table <= '0;
            o_sys_x <= '0; o_sys_y <= '0; o_usr_x1 <= '0; o_usr_y1 <= '0;
            o_usr_x3 <= '0; o_usr_y3 <= '0; o_loc_x <= '0; o_loc_y <= '0;
        end else begin
            o_end <= 1'b0;
            if (w_break) begin
                r_kill  <= 1'b1;
                r_again <= i_start;
            end
            if (i_rvalid) o_table <= {o_table[191:0], i_rdat};

            unique case (r_st)
                S_IDLE: ;
                S_REQ:  if (o_req && i_gnt) r_st <= S_READ;
                S_READ: if (i_rvalid && i_rlast) r_st <= S_EXEC;
                S_EXEC: if (!r_kill && !w_break) begin
                    if (w_ctrl[15]) begin
                        o_end <= 1'b1;
                        r_st  <= S_IDLE;
                    end else if (w_draws) begin
                        r_st  <= S_DRAW;
                    end else begin
                        if (!w_skip) begin
                            if (w_comm == 4'd8) begin
                                o_usr_x1 <= w_xa[9:0]; o_usr_y1 <= w_ya[8:0];
                                o_usr_x3 <= w_xc[9:0]; o_usr_y3 <= w_yc[8:0];
                            end
                            if (w_comm == 4'd9) begin
                                o_sys_x <= w_xc[9:0]; o_sys_y <= w_yc[8:0];
                            end
                            if (w_comm == 4'd10) begin
                                o_loc_x <= w_xa[10:0]; o_loc_y <= w_ya[10:0];
                            end
                        end
                        r_st <= S_REQ;
                    end
                end
                S_DRAW: if (i_draw_done) r_st <= S_REQ;
                default: r_st <= S_IDLE;
            endcase

            // on to the next table, once this one is done
            if (!r_kill && !w_break && !w_ctrl[15] &&
                ((r_st == S_EXEC && !w_draws) || (r_st == S_DRAW && i_draw_done))) begin
                r_adr <= w_next;
                if (w_jump == 2'd2) begin r_ret <= w_after; r_sub <= 1'b1; end
                if (w_jump == 2'd3) r_sub <= 1'b0;
            end

            if (r_kill && w_free && !w_break) begin
                r_kill <= 1'b0;
                r_st   <= r_again ? S_REQ : S_IDLE;
                if (r_again) begin
                    r_adr <= '0;
                    r_sub <= 1'b0;
                    o_buf <= i_buf;
                end
            end
        end
    end

    wire unused = &{1'b0, w_ctrl[11:4], w_link[1:0], w_xa[15:11], w_ya[15:11], w_xc[15:10],
                    w_yc[15:9]};
endmodule
`default_nettype wire
