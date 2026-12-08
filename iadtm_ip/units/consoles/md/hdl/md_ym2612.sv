//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_ym2612.sv
//  Module:      md_ym2612
//  Description:
//      YM2612 (OPN2), Gate 3: the register port and the two timers. Gate 8 adds the FM
//      channels (from ng_fm), the DAC and the output stage.
//
//        A1-A0  Write                    Read (any address)
//        0      part I address           status: {busy (0), 0, 0, 0, 0, 0,
//        1      part I data                       timer B flag, timer A flag}
//        2      part II address
//        3      part II data
//
//      The status reads the same at all four addresses, as on the discrete YM2612 of
//      the early consoles. The chip is never busy here: a write takes effect at once.
//
//      Timers, as ng_ym2610's: they count on the sample clock, i_ce (the YM2612 clock,
//      MCLK/7) divided by 144, so one timer A count is 144 x 7 = 1,008 master clocks
//      (18.8 us) and one timer B count 16 of those. The prescalers run freely from
//      reset, so the first period after a load is up to one count short.
//
//        Part I register  Bits
//        $24              timer A value N A, bits 9-2
//        $25              timer A value N A, bits 1-0 (D1-D0)
//        $26              timer B value N B
//        $27              D7-D6 channel 3 mode (kept for Gate 8), D5 reset flag B,
//                         D4 reset flag A, D3 enable B, D2 enable A, D1 load B, D0 load A
//
//      A load bit at 1 runs its timer: the counter starts from N when the bit goes from
//      0 to 1, and on each overflow past its top (1023 for A, 255 for B) reloads N and,
//      if the timer's enable bit is set, sets its flag. A load bit at 0 stops the
//      timer. A reset bit written as 1 clears its flag. The YM2612's /IRQ is not
//      connected on the Mega Drive, so software polls the flags.
//
//      i_wr is a one-clock pulse with i_a and i_dat; reads are combinational and have
//      no side effects. Reset clears every register (on the console the Z80's reset
//      line also resets the YM2612).
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_ym2612
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // YM2612 clock enable, MCLK / 7
    //------------------------------------------//---------------------------------------
    // Register port                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse
    input  wire  [ 1:0]   i_a,                  // A1-A0
    input  wire  [ 7:0]   i_dat,                // Write data
    output logic [ 7:0]   o_dat,                // Status
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 1:0]   o_flags,              // {timer B flag, timer A flag}
    output logic          o_tick_a,             // Pulse: a timer A count (sample clock)
    output logic [ 7:0]   o_mode                // Register $27, as written
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer     SAMPLE_DIV = 144;    // i_ce pulses per timer A count
    localparam integer     B_DIV      = 16;     // Timer A counts per timer B count
    localparam logic [7:0] REG_TA_HI  = 8'h24;
    localparam logic [7:0] REG_TA_LO  = 8'h25;
    localparam logic [7:0] REG_TB     = 8'h26;
    localparam logic [7:0] REG_MODE   = 8'h27;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [ 7:0]  r_adr_1;                      // Part I address
    logic [ 9:0]  r_na;                         // Timer A value
    logic [ 7:0]  r_nb;                         // Timer B value
    logic [ 7:0]  r_mode;                       // Register $27
    logic [ 7:0]  r_pre;                        // Sample-clock prescaler
    logic [ 3:0]  r_pre_b;                      // Timer B prescaler
    logic [ 9:0]  r_cnt_a;                      // Timer A counter
    logic [ 7:0]  r_cnt_b;                      // Timer B counter
    logic [ 1:0]  r_flag;                       // {B, A}

    logic         c_wr_1;                       // Data write to part I
    logic         c_mode_wr;                    // Write to $27
    logic [ 7:0]  c_mode;                       // $27 after this clock's write
    logic         c_tick_a;                     // A timer A count this clock
    logic         c_tick_b;                     // A timer B count this clock
    logic         c_start_a, c_start_b;         // Load bit goes 0 to 1
    logic         c_over_a, c_over_b;           // Overflow

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign c_wr_1    = i_wr && (i_a == 2'd1);
    assign c_mode_wr = c_wr_1 && (r_adr_1 == REG_MODE);
    assign c_mode    = c_mode_wr ? i_dat : r_mode;
    assign c_tick_a  = i_ce && (r_pre == 8'(SAMPLE_DIV - 1));
    assign c_tick_b  = c_tick_a && (r_pre_b == 4'(B_DIV - 1));
    assign c_start_a = c_mode[0] && !r_mode[0];
    assign c_start_b = c_mode[1] && !r_mode[1];
    assign c_over_a  = r_mode[0] && c_mode[0] && c_tick_a && (r_cnt_a == 10'h3FF);
    assign c_over_b  = r_mode[1] && c_mode[1] && c_tick_b && (r_cnt_b == 8'hFF);

    assign o_dat    = {6'd0, r_flag};
    assign o_flags  = r_flag;
    assign o_tick_a = c_tick_a;
    assign o_mode   = r_mode;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORT
        if (!i_rst_n) begin
            r_adr_1 <= 8'd0;
            r_na    <= 10'd0;
            r_nb    <= 8'd0;
            r_mode  <= 8'd0;
        end
        else begin
            if (i_wr && (i_a == 2'd0)) r_adr_1 <= i_dat;
            if (c_wr_1 && (r_adr_1 == REG_TA_HI)) r_na[9:2] <= i_dat;
            if (c_wr_1 && (r_adr_1 == REG_TA_LO)) r_na[1:0] <= i_dat[1:0];
            if (c_wr_1 && (r_adr_1 == REG_TB))    r_nb      <= i_dat;
            r_mode <= c_mode;
        end
    end : PORT

    always_ff @(posedge i_clk) begin : TIMERS
        if (!i_rst_n) begin
            r_pre   <= 8'd0;
            r_pre_b <= 4'd0;
            r_cnt_a <= 10'd0;
            r_cnt_b <= 8'd0;
            r_flag  <= 2'b00;
        end
        else begin
            if (i_ce)
                r_pre <= c_tick_a ? 8'd0 : r_pre + 8'd1;
            if (c_tick_a)
                r_pre_b <= r_pre_b + 4'd1;

            if (c_start_a || c_over_a)
                r_cnt_a <= r_na;
            else if (c_mode[0] && c_tick_a)
                r_cnt_a <= r_cnt_a + 10'd1;

            if (c_start_b || c_over_b)
                r_cnt_b <= r_nb;
            else if (c_mode[1] && c_tick_b)
                r_cnt_b <= r_cnt_b + 8'd1;

            // Flags: an overflow with its enable sets, a reset bit clears; set wins.
            if (c_over_a && c_mode[2])
                r_flag[0] <= 1'b1;
            else if (c_mode_wr && i_dat[4])
                r_flag[0] <= 1'b0;
            if (c_over_b && c_mode[3])
                r_flag[1] <= 1'b1;
            else if (c_mode_wr && i_dat[5])
                r_flag[1] <= 1'b0;
        end
    end : TIMERS

endmodule : md_ym2612
`default_nettype wire
