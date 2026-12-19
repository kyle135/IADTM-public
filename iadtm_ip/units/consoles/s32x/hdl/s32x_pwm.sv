//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_pwm.sv
//  Module:      s32x_pwm
//  Description:
//      The 32X's PWM registers and their interrupt timer (Gate 2). The pulse width FIFOs,
//      the DMA request and the sound come at Gate 5: until then the pulse width registers
//      ignore writes and read as empty ($4000), and RTP is only a bit.
//
//        $30  control  b11-8 TM, b7 RTP (both written by the SH-2s only), b3-2 LMD,
//                      b1-0 RMD
//        $32  cycle    b11-0
//        $34 / $36 / $38  left, right, both pulse widths
//
//      The cycle counter runs on SH-2 clocks while either channel is on (RMD or LMD not
//      0). A cycle is the register's value less one, as in the manual's own example (1047
//      gives 23.01 MHz / 1046 = 22 kHz); 0 counts as 4,096. With the value 1 the counter
//      stands still. o_irq is a pulse every TM cycles, 16 for TM = 0.
//
//      The manual draws the control register's low bits as RMD0, RMD1, LMD0, LMD1 from bit
//      3 down. Which pair is which matters only for the sound; this module needs no more
//      than "either is not 0".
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
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_irq                 // PWM timer pulse
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [ 3:0]  r_tm;
    logic         r_rtp;
    logic [ 3:0]  r_md;                         // LMD, RMD
    logic [11:0]  r_cycle;
    logic [11:0]  r_cnt;                        // SH-2 clocks of this cycle
    logic [ 3:0]  r_tmc;                        // Cycles since the last pulse
    logic [11:0]  c_len;                        // Clocks in a cycle
    logic         c_run, c_end, c_tm;

    function automatic logic [15:0] read(input logic [3:1] a);
        case (a)
            3'd0:             read = {4'd0, r_tm, r_rtp, 3'd0, r_md};
            3'd1:             read = {4'd0, r_cycle};
            3'd2, 3'd3, 3'd4: read = 16'h4000;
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
        if (!i_rst_n || !c_run) begin
            r_cnt <= 12'd0;
            r_tmc <= 4'd0;
            if (!i_rst_n) o_irq <= 1'b0;
        end
        else if (i_ce) begin
            r_cnt <= c_end ? 12'd0 : r_cnt + 12'd1;
            if (c_end) begin
                r_tmc <= c_tm ? 4'd0 : r_tmc + 4'd1;
                o_irq <= c_tm;
            end
        end
    end : TIMER

    wire unused = &{1'b0, i_m_dat[15:12], i_s_dat[15:12]};

endmodule : s32x_pwm
`default_nettype wire
