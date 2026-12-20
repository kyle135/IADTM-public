//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_pwm.sv
//  Module:      s32x_pwm
//  Description:
//      The 32X's PWM: registers, the two pulse width FIFOs, the interrupt timer, the DMA
//      request and the sound. Sega's 32X Hardware Manual, 3.2 and 3.4.
//
//        $30  control  b11-8 TM, b7 RTP (both written by the SH-2s only), b3-2 RMD (the
//                      right FIFO's output: 1 right, 2 left), b1-0 LMD (the left FIFO's:
//                      1 left, 2 right); 0 and 3 are off
//        $32  cycle    b11-0
//        $34 / $36 / $38  left, right, both pulse widths: b11-0 written, FULL b15 and
//                      EMPTY b14 read. $38 reads FULL or EMPTY when both FIFOs are
//
//      The cycle counter runs on SH-2 clocks while either channel is on (RMD or LMD not
//      0). A cycle is the register's value less one, as in the manual's own example (1047
//      gives 23.01 MHz / 1046 = 22 kHz); 0 counts as 4,096. With the value 1 the counter
//      stands still. Every TM cycles (16 for TM = 0) o_irq is a pulse and, with RTP = 1,
//      o_dreq1 rises for one SH-2 clock.
//
//      Each FIFO has three places and gives a width, whichever channels are on, at the end
//      of each cycle; when it is empty the last width stays. A write to a full one drops
//      the oldest. The width is the value less one: 1 is the lowest, 0 the highest. An
//      even byte alone waits for the odd byte, which writes; without one the high bits
//      are 0. When both sides write in the same
//      clock the Mega Drive's goes in a clock later.
//
//      o_l and o_r are the height the pulse has on average, not the pulse itself: width /
//      cycle x 32,768, less 16,384; a width longer than the cycle counts as the cycle. A
//      serial divider makes both in 32 clocks after each cycle's end. With cycles shorter
//      than that it takes the widths it finds when it is free. A side that is off, or whose
//      FIFO has given nothing yet, is 0.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_pwm
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Register writes (word address A3-A1)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_m_wr,               // Mega Drive write pulse
    input  wire  [ 3:1]   i_m_adr,
    input  wire  [ 1:0]   i_m_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_m_dat,
    input  wire           i_s_wr,               // SH-2 write pulse
    input  wire  [ 3:1]   i_s_adr,
    input  wire  [ 1:0]   i_s_be,
    input  wire  [15:0]   i_s_dat,
    //------------------------------------------//---------------------------------------
    // Register reads                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]   o_m_dat,              // At i_m_adr
    output logic [15:0]   o_s_dat,              // At i_s_adr
    //------------------------------------------//---------------------------------------
    // Interrupt, DMA request, sound            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_irq,                // PWM timer pulse
    output logic          o_dreq1,              // Request to DMA channel 1, rising edge
    output logic signed [15:0] o_l,             // Left, -16,384 to 16,384
    output logic signed [15:0] o_r              // Right
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [ 3:0]  r_tm;
    logic         r_rtp;
    logic [ 3:0]  r_md;                         // RMD, LMD
    logic [11:0]  r_cycle;
    logic [11:0]  r_cnt;                        // SH-2 clocks of this cycle
    logic [ 3:0]  r_tmc;                        // Cycles since the last pulse
    logic [11:0]  c_len;                        // Clocks in a cycle
    logic         c_run, c_end, c_tm;

    // FIFOs: index 0 left, 1 right
    logic [11:0]  r_fifo [2][3];                // Oldest first
    logic [ 1:0]  r_num  [2];                   // Words in it
    logic [ 3:0]  r_high [3];                   // Even byte that waits, $34 to $38
    logic [11:0]  r_width [2];                  // Pulse widths of this cycle
    logic [ 1:0]  r_have;                       // A width has come
    logic [ 1:0]  r_play;                       // ... and r_lvl is its height
    logic         r_late;                       // A Mega Drive write waits a clock
    logic [ 1:0]  r_late_ch;
    logic [11:0]  r_late_dat;
    logic [ 1:0]  c_m_ch, c_s_ch, c_ch;         // Channels written
    logic [11:0]  c_m_val, c_s_val, c_val;
    logic         c_pop;

    // Divider
    logic [ 1:0]  r_new;                        // r_have when it started
    logic         r_due;                        // New widths to divide
    logic         r_busy;
    logic [ 4:0]  r_step;                       // Bit 4: the right channel
    logic [12:0]  r_rem;
    logic [11:0]  r_len;
    logic [14:0]  r_quo;
    logic [15:0]  r_quo_l;
    logic [15:0]  r_lvl [2];                    // 0 to 32,768
    logic         c_one;
    logic [11:0]  c_sub;

    logic [ 1:0]  c_full, c_empty;
    assign c_full  = {r_num[1] == 2'd3, r_num[0] == 2'd3};
    assign c_empty = {r_num[1] == 2'd0, r_num[0] == 2'd0};

    function automatic logic [15:0] read(input logic [3:1] a);
        case (a)
            3'd0:             read = {4'd0, r_tm, r_rtp, 3'd0, r_md};
            3'd1:             read = {4'd0, r_cycle};
            3'd2:             read = {c_full[0], c_empty[0], 14'd0};
            3'd3:             read = {c_full[1], c_empty[1], 14'd0};
            3'd4:             read = {&c_full, &c_empty, 14'd0};
            default:          read = 16'h0000;
        endcase
    endfunction

    always_comb begin : READS
        o_m_dat = read(i_m_adr);
        o_s_dat = read(i_s_adr);
    end : READS

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_tm    <= 4'd0;
            r_rtp   <= 1'b0;
            r_md    <= 4'd0;
            r_cycle <= 12'd0;
        end
        else begin
            if (i_m_wr && (i_m_adr == 3'd0) && i_m_be[0]) r_md <= i_m_dat[3:0];
            if (i_m_wr && (i_m_adr == 3'd1)) begin
                if (i_m_be[1]) r_cycle[11:8] <= i_m_dat[11:8];
                if (i_m_be[0]) r_cycle[ 7:0] <= i_m_dat[ 7:0];
            end
            if (i_s_wr && (i_s_adr == 3'd0)) begin
                if (i_s_be[1]) r_tm          <= i_s_dat[11:8];
                if (i_s_be[0]) {r_rtp, r_md} <= {i_s_dat[7], i_s_dat[3:0]};
            end
            if (i_s_wr && (i_s_adr == 3'd1)) begin
                if (i_s_be[1]) r_cycle[11:8] <= i_s_dat[11:8];
                if (i_s_be[0]) r_cycle[ 7:0] <= i_s_dat[ 7:0];
            end
        end
    end : REGISTERS

    assign c_len = r_cycle - 12'd1;
    assign c_run = (r_md != 4'd0) && (c_len != 12'd0);
    assign c_end = (r_cnt >= c_len - 12'd1);
    assign c_tm  = (r_tmc >= r_tm - 4'd1);      // TM = 0: after 16

    always_ff @(posedge i_clk) begin : TIMER
        o_irq <= 1'b0;
        if (i_ce) o_dreq1 <= 1'b0;
        if (!i_rst_n || !c_run) begin
            r_cnt <= 12'd0;
            r_tmc <= 4'd0;
            if (!i_rst_n) o_dreq1 <= 1'b0;
        end
        else if (i_ce) begin
            r_cnt <= c_end ? 12'd0 : r_cnt + 12'd1;
            if (c_end) begin
                r_tmc <= c_tm ? 4'd0 : r_tmc + 4'd1;
                o_irq <= c_tm;
                o_dreq1 <= c_tm && r_rtp;
            end
        end
    end : TIMER

    //-----------------------------------------------------------------------------------
    // Pulse width FIFOs
    //-----------------------------------------------------------------------------------
    function automatic logic [1:0] channels(input logic wr, input logic [3:1] a);
        case (a)
            3'd2:    channels = {1'b0, wr};
            3'd3:    channels = {wr, 1'b0};
            3'd4:    channels = {2{wr}};
            default: channels = 2'b00;
        endcase
    endfunction

    assign c_m_ch  = channels(i_m_wr && i_m_be[0], i_m_adr);
    assign c_s_ch  = channels(i_s_wr && i_s_be[0], i_s_adr);
    assign c_m_val = {i_m_be[1] ? i_m_dat[11:8] : r_high[i_m_adr[2:1] - 2'd2], i_m_dat[7:0]};
    assign c_s_val = {i_s_be[1] ? i_s_dat[11:8] : r_high[i_s_adr[2:1] - 2'd2], i_s_dat[7:0]};
    assign c_ch    = (c_s_ch != 2'b00) ? c_s_ch  : (r_late ? r_late_ch  : c_m_ch);
    assign c_val   = (c_s_ch != 2'b00) ? c_s_val : (r_late ? r_late_dat : c_m_val);
    assign c_pop   = c_run && i_ce && c_end;

    always_ff @(posedge i_clk) begin : WRITES
        if (!i_rst_n) begin
            r_late <= 1'b0;
            for (int k = 0; k < 3; k++) r_high[k] <= 4'd0;
        end
        else begin
            r_late <= (c_s_ch != 2'b00) && (r_late || (c_m_ch != 2'b00));
            if (!r_late) begin
                r_late_ch  <= c_m_ch;
                r_late_dat <= c_m_val;
            end
            for (int k = 0; k < 3; k++) begin
                if (i_m_wr && (i_m_be != 2'b11) && (i_m_adr == 3'(k + 2)))
                    r_high[k] <= i_m_be[1] ? i_m_dat[11:8] : 4'd0;
                if (i_s_wr && (i_s_be != 2'b11) && (i_s_adr == 3'(k + 2)))
                    r_high[k] <= i_s_be[1] ? i_s_dat[11:8] : 4'd0;
            end
        end
    end : WRITES

    for (genvar k = 0; k < 2; k++) begin : g_fifo
        logic       c_shift;                    // A word leaves: used, or dropped
        logic [1:0] c_at;                       // Place for a new one
        assign c_shift = (c_pop && (r_num[k] != 2'd0)) || (c_ch[k] && (r_num[k] == 2'd3));
        assign c_at    = r_num[k] - {1'b0, c_shift};

        always_ff @(posedge i_clk) begin : FIFO
            if (!i_rst_n) begin
                r_num[k]   <= 2'd0;
                r_have[k]  <= 1'b0;
                r_width[k] <= 12'd0;
            end
            else begin
                r_num[k] <= c_at + {1'b0, c_ch[k]};
                if (c_pop && (r_num[k] != 2'd0)) begin
                    r_width[k] <= r_fifo[k][0] - 12'd1;
                    r_have[k]  <= 1'b1;
                end
            end
            if (c_shift) begin
                r_fifo[k][0] <= r_fifo[k][1];
                r_fifo[k][1] <= r_fifo[k][2];
            end
            if (c_ch[k]) r_fifo[k][c_at] <= c_val;
        end : FIFO
    end : g_fifo

    //-----------------------------------------------------------------------------------
    // Heights: width x 32,768 / cycle, a bit a clock, the left channel first
    //-----------------------------------------------------------------------------------
    assign c_one = (r_rem >= {1'b0, r_len});
    assign c_sub = r_rem[11:0] - r_len;

    always_ff @(posedge i_clk) begin : DIVIDER
        if (!i_rst_n) begin
            r_due    <= 1'b0;
            r_busy   <= 1'b0;
            r_step   <= 5'd0;
            r_play   <= 2'b00;
            r_lvl[0] <= 16'd0;
            r_lvl[1] <= 16'd0;
        end
        else begin
            if (c_pop) r_due <= 1'b1;
            if (!r_busy) begin
                r_step <= 5'd0;
                r_rem  <= {1'b0, r_width[0]};
                r_len  <= c_len;
                r_new  <= r_have;
                if (r_due) begin
                    r_busy <= 1'b1;
                    r_due  <= c_pop;
                end
            end
            else begin
                r_step <= r_step + 5'd1;
                r_quo  <= {r_quo[13:0], c_one};
                if (c_one && (r_step[3:0] == 4'd0)) r_rem <= 13'd0; // The whole cycle
                else r_rem <= {c_one ? c_sub : r_rem[11:0], 1'b0};
                if (r_step == 5'd15) begin
                    r_quo_l <= {r_quo, c_one};
                    r_rem   <= {1'b0, r_width[1]};
                end
                if (r_step == 5'd31) begin
                    r_lvl[0] <= r_quo_l;
                    r_lvl[1] <= {r_quo, c_one};
                    r_play   <= r_new;
                    r_busy   <= 1'b0;
                end
            end
        end
    end : DIVIDER

    //-----------------------------------------------------------------------------------
    // Outputs: which FIFO each side plays
    //-----------------------------------------------------------------------------------
    always_comb begin : SIDES
        o_l = 16'sd0;
        o_r = 16'sd0;
        if (r_play[0] && (r_md[1:0] == 2'd1)) o_l = $signed(r_lvl[0] - 16'd16384);
        if (r_play[0] && (r_md[1:0] == 2'd2)) o_r = $signed(r_lvl[0] - 16'd16384);
        if (r_play[1] && (r_md[3:2] == 2'd1)) o_r = $signed(r_lvl[1] - 16'd16384);
        if (r_play[1] && (r_md[3:2] == 2'd2)) o_l = $signed(r_lvl[1] - 16'd16384);
    end : SIDES

    wire unused = &{1'b0, i_m_dat[15:12], i_s_dat[15:12]};

endmodule : s32x_pwm
`default_nettype wire
