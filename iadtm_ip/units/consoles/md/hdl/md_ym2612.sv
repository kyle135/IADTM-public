//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_ym2612.sv
//  Module:      md_ym2612
//  Description:
//      The YM2612 (Gates 3 and 8): its register port, busy bit and two timers here, and
//      the FM, the channel 6 DAC and the output stage in md_fm. An FM sample starts every
//      144 i_ce (o_tick follows it), which is also timer A's count.
//
//        Address (A1-A0)  Write                       Read
//        0, 2             Address, part I or II       Status: D7 busy, D1 timer B
//        1, 3             Data                        flag, D0 timer A flag
//
//      The chip has one address register, and the address port written last chooses the
//      part. A channel or operator register ($30-$B6) then takes its data through either
//      data port; the registers below $30 exist in part I only, and take theirs through
//      data port 1 only. (A console's YM2612 drives the status at address 0 alone; here
//      every address reads it.)
//
//        Register (part I)  Bits
//        $24              D7-D0: timer A N bits 9-2
//        $25              D1-D0: timer A N bits 1-0
//        $26              D7-D0: timer B N
//        $27              D7-D6 channel 3 mode, D5 reset flag B, D4 reset flag A,
//                         D3 enable B, D2 enable A, D1 load B, D0 load A
//        others           md_fm's
//
//      A load bit at 1 runs its timer: the counter starts from N when the bit goes from
//      0 to 1, and on each overflow past its top (1023 for A, 255 for B) reloads N and,
//      if the timer's enable bit is set, sets its flag. Timer A counts samples, timer B
//      every 16th. A load bit at 0 stops the timer. A reset bit written as 1 clears its
//      flag. In mode 2 (CSM) timer A's overflow also keys channel 3 on for a sample. The
//      YM2612's /IRQ is not connected on the Mega Drive, so software polls the flags.
//
//      Busy lasts 192 i_ce (32 of the chip's internal cycles) from a data write to a
//      register that exists. Nothing here waits for it: a write during busy still works,
//      where a console's chip may lose it.
//
//      i_wr is a one-clock pulse with i_a and i_dat; reads are combinational and have
//      no side effects. Reset clears every register and the output (on the console the
//      Z80's reset line also resets the YM2612).
//
//  Date:        2026-12-09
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
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [16:0] o_l,             // Left, held between samples
    output logic signed [16:0] o_r              // Right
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
    localparam logic [7:0] REG_CH     = 8'h30;  // First channel or operator register
    localparam logic [7:0] BUSY_CE    = 8'd192; // i_ce pulses of busy

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [ 8:0]  r_adr;                        // {part II, register}
    logic [ 7:0]  r_busy;                       // i_ce pulses of busy left
    logic [ 9:0]  r_na;                         // Timer A value
    logic [ 7:0]  r_nb;                         // Timer B value
    logic [ 7:0]  r_mode;                       // Register $27
    logic [ 7:0]  r_pre;                        // Sample-clock prescaler
    logic [ 3:0]  r_pre_b;                      // Timer B prescaler
    logic [ 9:0]  r_cnt_a;                      // Timer A counter
    logic [ 7:0]  r_cnt_b;                      // Timer B counter
    logic [ 1:0]  r_flag;                       // {B, A}

    logic         c_wr;                         // Data write to a register that exists
    logic         c_wr_1;                       //   in part I
    logic         c_mode_wr;                    // Write to $27
    logic [ 7:0]  c_mode;                       // $27 after this clock's write
    logic         c_tick_a;                     // A timer A count this clock
    logic         c_tick_b;                     // A timer B count this clock
    logic         c_start_a, c_start_b;         // Load bit goes 0 to 1
    logic         c_over_a, c_over_b;           // Overflow

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign c_wr      = i_wr && i_a[0] && ((r_adr[7:0] >= REG_CH) || (!r_adr[8] && !i_a[1]));
    assign c_wr_1    = c_wr && !r_adr[8];
    assign c_mode_wr = c_wr_1 && (r_adr[7:0] == REG_MODE);
    assign c_mode    = c_mode_wr ? i_dat : r_mode;
    assign c_tick_a  = i_ce && (r_pre == 8'(SAMPLE_DIV - 1));
    assign c_tick_b  = c_tick_a && (r_pre_b == 4'(B_DIV - 1));
    assign c_start_a = c_mode[0] && !r_mode[0];
    assign c_start_b = c_mode[1] && !r_mode[1];
    assign c_over_a  = r_mode[0] && c_mode[0] && c_tick_a && (r_cnt_a == 10'h3FF);
    assign c_over_b  = r_mode[1] && c_mode[1] && c_tick_b && (r_cnt_b == 8'hFF);

    assign o_dat    = {(r_busy != 8'd0), 5'd0, r_flag};
    assign o_flags  = r_flag;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    md_fm u_md_fm                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  Master clock
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset, active-low
        .i_sample           ( c_tick_a          ), // [I][1]  A sample starts
        .i_wr               ( c_wr              ), // [I][1]  Data write pulse
        .i_port             ( r_adr[8]          ), // [I][1]  Part II
        .i_adr              ( r_adr[7:0]        ), // [I][8]  Register
        .i_dat              ( i_dat             ), // [I][8]  Data
        .i_mode             ( r_mode[7:6]       ), // [I][2]  Channel 3 mode
        .i_csm              ( c_over_a          ), // [I][1]  Timer A overflow
        .o_tick             ( o_tick            ), // [O][1]  New sample
        .o_l                ( o_l               ), // [O][17] Left
        .o_r                ( o_r               )); // [O][17] Right

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORT
        if (!i_rst_n) begin
            r_adr   <= 9'd0;
            r_busy  <= 8'd0;
            r_na    <= 10'd0;
            r_nb    <= 8'd0;
            r_mode  <= 8'd0;
        end
        else begin
            if (i_wr && !i_a[0]) r_adr <= {i_a[1], i_dat};
            if (c_wr)
                r_busy <= BUSY_CE;
            else if (i_ce && (r_busy != 8'd0))
                r_busy <= r_busy - 8'd1;
            if (c_wr_1 && (r_adr[7:0] == REG_TA_HI)) r_na[9:2] <= i_dat;
            if (c_wr_1 && (r_adr[7:0] == REG_TA_LO)) r_na[1:0] <= i_dat[1:0];
            if (c_wr_1 && (r_adr[7:0] == REG_TB))    r_nb      <= i_dat;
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
