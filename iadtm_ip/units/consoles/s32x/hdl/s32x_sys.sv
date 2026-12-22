//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_sys.sv
//  Module:      s32x_sys
//  Description:
//      The 32X's system registers, as the Mega Drive ($A15100-$A1513F) and the SH-2s
//      (H'4000-H'403F) see them, and the SH-2s' interrupts. Sega's 32X Hardware Manual,
//      sections 3.2 and 3.3. Offsets in hex; bits not named read 0 and ignore writes.
//
//            Mega Drive                        SH-2s
//        00  FM15 REN7(1) RES1 ADEN0           FM15 ADEN9(r) CART8(r) HEN7 V3 H2 CMD1 PWM0
//        02  INTS1 INTM0                       standby: ignores writes
//        04  bank 1-0                          H count 7-0
//        06  FULL7 68S2 RV0                    FULL15 EMPTY14 68S2 RV0, all (r)
//        08-0E  DREQ source, destination       the same (r)
//        10  DREQ length, words left           the same (r)
//        12  FIFO (w)                          FIFO (r): s32x_dreq
//        14-1C  -                              clear VRES, V, H, CMD, PWM (any write)
//        1A  CM0 (SEGA TV)                     (clear CMD)
//        20-2E  eight communication words, both sides read and write them
//        30-38  PWM (s32x_pwm)
//
//      V, H, CMD and PWM at 00 are each SH-2's own, at one address; the rest is common.
//      A write by both sides to one bit in one clock: the SH-2's wins (the manual calls
//      the value undefined).
//
//      Interrupts, per SH-2, from high to low:
//        VRES 14  i_vres, the Mega Drive's reset button; no mask
//        V    12  V blank starts
//        H    10  every H count + 1 H blanks
//        CMD   8  INTM (master) or INTS (slave)
//        PWM   6  s32x_pwm's timer
//      VRES, V, H and PWM are kept from the moment they happen, if their mask bit is 1
//      then, until the SH-2 writes the clear register; masking one afterwards does not
//      take it away. CMD is INTM or INTS itself while its mask bit is 1: masking hides it,
//      unmasking shows it again, and the clear register clears INTM or INTS.
//
//      H count: the counter steps at each H blank and interrupts when it is 0; at the end
//      of that H blank it takes the register's value. H blanks within V blank count only
//      while HEN is 1. The manual says that HEN affects the interval and not how; here the
//      counter stands still.
//
//      Not from the manual: RES = 0 also clears the interrupts and masks, so a restarted
//      SH-2 finds none. H'4006's FULL and EMPTY are the frame buffer's write FIFO (s32x_vdp).
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_sys
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_ce,                 // SH-2 clock enable (PWM timer)
    input  wire           i_rst_n,              // Active-low synchronous reset (power-on)
    //------------------------------------------//---------------------------------------
    // Mega Drive (s32x_md_map)                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_m_wr,               // Write pulse
    input  wire  [ 6:1]   i_m_adr,              // Word address
    input  wire  [ 1:0]   i_m_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_m_dat,              // Write data
    output logic [15:0]   o_m_dat,              // Read data at i_m_adr
    //------------------------------------------//---------------------------------------
    // SH-2s                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_cpu,              // 0 master, 1 slave
    input  wire           i_s_wr,               // Write pulse
    input  wire           i_s_rd,               // Pulse: a read ended
    input  wire  [ 7:1]   i_s_adr,              // Word address
    input  wire  [ 1:0]   i_s_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_s_dat,              // Write data
    output logic [15:0]   o_s_dat,              // Read data at i_s_adr for i_s_cpu
    //------------------------------------------//---------------------------------------
    // Events                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_hblk,               // H blank
    input  wire           i_vblk,               // V blank
    input  wire           i_vres,               // Pulse: the reset button was pressed
    input  wire           i_cart_n,             // No cartridge
    input  wire           i_fb_full,            // The frame buffer's write FIFO is full
    input  wire           i_fb_empty,           // ... is empty
    //------------------------------------------//---------------------------------------
    // Settings                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_aden,               // The 32X is mapped for the Mega Drive
    output logic          o_res_n,              // The SH-2s run
    output logic          o_fm,                 // The VDP is the SH-2s'
    output logic          o_rv,                 // ROM to VRAM DMA
    output logic [ 1:0]   o_bank,               // Cartridge bank at $900000
    //------------------------------------------//---------------------------------------
    // Interrupt levels, DMA request            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dreq0,              // To DMA channel 0, a rising edge a word
    output logic          o_dreq1,              // Request to DMA channel 1 (PWM)
    output logic signed [15:0] o_pwm_l,         // The PWM's sound, for s32x_snd
    output logic signed [15:0] o_pwm_r,
    output logic [ 3:0]   o_irl [2],            // 0 none; master, slave
    output logic [127:0]  o_dbg                 // s32x_dreq's debug {counts, data}
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 1:0]  r_int;                        // INTS, INTM
    logic [ 3:0]  r_mask [2];                   // V, H, CMD, PWM
    logic         r_hen;
    logic [ 7:0]  r_hreg;                       // H count register
    logic [ 7:0]  r_hcnt;                       // Its counter
    logic         r_hit;                        // It ran out in this H blank
    logic         c_68s, c_full;                // s32x_dreq's
    logic         r_cm;
    logic [23:1]  c_src;
    logic [23:0]  c_dst;
    logic [15:0]  c_len, c_fifo;
    logic [15:0]  r_comm [8];
    logic [ 1:0]  r_vres, r_v, r_h, r_p;        // Kept interrupts {slave, master}
    logic         r_hblk, r_vblk;

    // Combinational signals
    logic         c_m_sys, c_s_sys;             // Register block A6/A7 = 0
    logic         c_hint, c_vint, c_pint;
    logic         c_hstep;                      // This H blank counts
    logic [15:0]  c_pm_dat, c_ps_dat;
    logic [ 1:0]  c_cpu;                        // One-hot i_s_cpu

    assign c_m_sys = i_m_wr && !i_m_adr[6];
    assign c_s_sys = i_s_wr && (i_s_adr[7:6] == 2'b00);
    assign c_cpu   = {i_s_cpu, !i_s_cpu};

    //-----------------------------------------------------------------------------------
    // PWM
    //-----------------------------------------------------------------------------------
    s32x_pwm u_pwm (
        .i_clk   ( i_clk    ), .i_ce    ( i_ce         ), .i_rst_n ( i_rst_n ),
        .i_m_wr  ( c_m_sys && (i_m_adr[5:4] == 2'b11) ),
        .i_m_adr ( i_m_adr[3:1] ), .i_m_be ( i_m_be    ), .i_m_dat ( i_m_dat ),
        .i_s_wr  ( c_s_sys && (i_s_adr[5:4] == 2'b11) ),
        .i_s_adr ( i_s_adr[3:1] ), .i_s_be ( i_s_be    ), .i_s_dat ( i_s_dat ),
        .o_m_dat ( c_pm_dat ), .o_s_dat ( c_ps_dat     ), .o_irq   ( c_pint  ),
        .o_dreq1 ( o_dreq1  ), .o_l     ( o_pwm_l      ), .o_r     ( o_pwm_r )
    );

    //-----------------------------------------------------------------------------------
    // The FIFO and its registers
    //-----------------------------------------------------------------------------------
    s32x_dreq u_dreq (
        .i_clk   ( i_clk   ), .i_ce    ( i_ce    ), .i_rst_n ( i_rst_n ),
        .i_m_wr  ( c_m_sys && !i_m_adr[5] ), .i_m_adr ( i_m_adr[4:1] ),
        .i_m_be  ( i_m_be  ), .i_m_dat ( i_m_dat ),
        .i_s_pop ( i_s_rd && (i_s_adr == 7'h09) ), .o_dreq0 ( o_dreq0 ),
        .o_68s   ( c_68s   ), .o_full  ( c_full  ),
        .o_src   ( c_src   ), .o_dst   ( c_dst   ), .o_len   ( c_len   ), .o_fifo ( c_fifo ),
        .o_dbg_cnt ( o_dbg[127:64] ), .o_dbg_dat ( o_dbg[63:0] )
    );

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            o_fm   <= 1'b0;
            o_res_n <= 1'b0;
            o_aden <= 1'b0;
            r_int  <= 2'b00;
            o_bank <= 2'b00;
            o_rv   <= 1'b0;
            r_cm   <= 1'b0;
            r_hen  <= 1'b0;
            r_hreg <= 8'd0;
            for (int c = 0; c < 2; c++) r_mask[c] <= 4'd0;
            for (int w = 0; w < 8; w++) r_comm[w] <= 16'd0;
        end
        else begin
            // The SH-2s' clear of INTM and INTS, before the Mega Drive's set of them
            if (c_s_sys && (i_s_adr[5:1] == 5'h0D)) r_int <= r_int & ~c_cpu;

            if (c_m_sys) begin
                case (i_m_adr[5:1])
                    5'h00: begin
                        if (i_m_be[1]) o_fm              <= i_m_dat[15];
                        if (i_m_be[0]) {o_res_n, o_aden} <= i_m_dat[1:0];
                    end
                    5'h01: if (i_m_be[0]) r_int  <= i_m_dat[1:0];
                    5'h02: if (i_m_be[0]) o_bank <= i_m_dat[1:0];
                    5'h03: if (i_m_be[0]) o_rv   <= i_m_dat[0];
                    5'h0D: if (i_m_be[0]) r_cm <= i_m_dat[0];
                    default: ;
                endcase
            end

            if (c_s_sys) begin
                case (i_s_adr[5:1])
                    5'h00: begin
                        if (i_s_be[1]) o_fm <= i_s_dat[15];
                        if (i_s_be[0]) begin
                            r_hen            <= i_s_dat[7];
                            r_mask[i_s_cpu]  <= i_s_dat[3:0];
                        end
                    end
                    5'h02: if (i_s_be[0]) r_hreg <= i_s_dat[7:0];
                    default: ;
                endcase
            end

            for (int w = 0; w < 8; w++) begin
                if (c_m_sys && (i_m_adr[5:1] == 5'(16 + w))) begin
                    if (i_m_be[1]) r_comm[w][15:8] <= i_m_dat[15:8];
                    if (i_m_be[0]) r_comm[w][ 7:0] <= i_m_dat[ 7:0];
                end
                if (c_s_sys && (i_s_adr[5:1] == 5'(16 + w))) begin
                    if (i_s_be[1]) r_comm[w][15:8] <= i_s_dat[15:8];
                    if (i_s_be[0]) r_comm[w][ 7:0] <= i_s_dat[ 7:0];
                end
            end

            if (!o_res_n)
                for (int c = 0; c < 2; c++) r_mask[c] <= 4'd0;
        end
    end : REGISTERS

    //-----------------------------------------------------------------------------------
    // Interrupts
    //-----------------------------------------------------------------------------------
    assign c_vint  = i_vblk && !r_vblk;
    assign c_hstep = i_hblk && !r_hblk && (!i_vblk || r_hen);
    assign c_hint  = c_hstep && (r_hcnt == 8'd0);

    always_ff @(posedge i_clk) begin : H_COUNT
        if (!i_rst_n) begin
            r_hblk <= 1'b0;
            r_vblk <= 1'b0;
            r_hcnt <= 8'd0;
            r_hit  <= 1'b0;
        end
        else begin
            r_hblk <= i_hblk;
            r_vblk <= i_vblk;
            if (c_hint)
                r_hit <= 1'b1;
            else if (c_hstep)
                r_hcnt <= r_hcnt - 8'd1;
            else if (r_hit && !i_hblk) begin
                r_hit  <= 1'b0;
                r_hcnt <= r_hreg;
            end
        end
    end : H_COUNT

    always_ff @(posedge i_clk) begin : KEEP
        for (int c = 0; c < 2; c++) begin
            if (!i_rst_n || !o_res_n) begin
                r_vres[c] <= 1'b0;
                r_v[c]    <= 1'b0;
                r_h[c]    <= 1'b0;
                r_p[c]    <= 1'b0;
            end
            else begin
                if (c_s_sys && c_cpu[c]) begin
                    case (i_s_adr[5:1])
                        5'h0A:   r_vres[c] <= 1'b0;
                        5'h0B:   r_v[c]    <= 1'b0;
                        5'h0C:   r_h[c]    <= 1'b0;
                        5'h0E:   r_p[c]    <= 1'b0;
                        default: ;
                    endcase
                end
                if (i_vres)                 r_vres[c] <= 1'b1;
                if (c_vint && r_mask[c][3]) r_v[c]    <= 1'b1;
                if (c_hint && r_mask[c][2]) r_h[c]    <= 1'b1;
                if (c_pint && r_mask[c][0]) r_p[c]    <= 1'b1;
            end
        end
    end : KEEP

    always_comb begin : LEVELS
        for (int c = 0; c < 2; c++) begin
            if (r_vres[c])                      o_irl[c] = 4'd14;
            else if (r_v[c])                    o_irl[c] = 4'd12;
            else if (r_h[c])                    o_irl[c] = 4'd10;
            else if (r_int[c] && r_mask[c][1])  o_irl[c] = 4'd8;
            else if (r_p[c])                    o_irl[c] = 4'd6;
            else                                o_irl[c] = 4'd0;
        end
    end : LEVELS

    //-----------------------------------------------------------------------------------
    // Reads
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] dreq(input logic [2:0] a);
        case (a)
            3'd0:    dreq = {8'd0, c_src[23:16]};
            3'd1:    dreq = {c_src[15:1], 1'b0};
            3'd2:    dreq = {8'd0, c_dst[23:16]};
            3'd3:    dreq = c_dst[15:0];
            3'd4:    dreq = c_len;
            default: dreq = 16'h0000;
        endcase
    endfunction

    always_comb begin : MD_READ
        casez (i_m_adr)
            6'b000000: o_m_dat = {o_fm, 7'd0, 1'b1, 5'd0, o_res_n, o_aden};
            6'b000001: o_m_dat = {14'd0, r_int};
            6'b000010: o_m_dat = {14'd0, o_bank};
            6'b000011: o_m_dat = {8'd0, c_full, 4'd0, c_68s, 1'b0, o_rv};
            6'b0001??,
            6'b001000: o_m_dat = dreq(i_m_adr[3:1] - 3'd4);
            6'b001101: o_m_dat = {15'd0, r_cm};
            6'b010???: o_m_dat = r_comm[i_m_adr[3:1]];
            6'b011???: o_m_dat = c_pm_dat;
            default:   o_m_dat = 16'h0000;
        endcase
    end : MD_READ

    always_comb begin : SH2_READ
        casez (i_s_adr)
            7'b0000000: o_s_dat = {o_fm, 5'd0, o_aden, i_cart_n, r_hen, 3'd0, r_mask[i_s_cpu]};
            7'b0000010: o_s_dat = {8'd0, r_hreg};
            7'b0000011: o_s_dat = {i_fb_full, i_fb_empty, 11'd0, c_68s, 1'b0, o_rv};
            7'b00001??,
            7'b0001000: o_s_dat = dreq(i_s_adr[3:1] - 3'd4);
            7'b0001001: o_s_dat = c_fifo;
            7'b0010???: o_s_dat = r_comm[i_s_adr[3:1]];
            7'b0011???: o_s_dat = c_ps_dat;
            default:    o_s_dat = 16'h0000;
        endcase
    end : SH2_READ

endmodule : s32x_sys
`default_nettype wire
