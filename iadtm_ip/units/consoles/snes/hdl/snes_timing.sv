//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_timing.sv
//  Module:      snes_timing
//  Description:
//      5A22 H/V position counters, NMI generation and IRQ timer.
//        $4200 NMITIMEN  [7] NMI enable, [5:4] IRQ mode (00 off, 01 H, 10 V, 11 H+V)
//        $4207/$4208     HTIME (9 bits)       $4209/$420A  VTIME (9 bits)
//        $4210 RDNMI     [7] NMI flag (cleared by a read), [3:0] CPU version
//        $4211 TIMEUP    [7] IRQ flag (cleared by a read)
//        $4212 HVBJOY    [7] V-blank, [6] H-blank, [0] auto-joypad busy
//      The counters advance one dot per i_dot_tick: H runs 0..339 and V runs
//      0..LINES-1. V-blank is lines VBLANK_START..LINES-1 (225 without overscan, 240
//      with it). o_joy_start pulses at dot 33 of that line when $4200[0] is set. The NMI flag is set at dot 1 of the first V-blank line and cleared at
//      the end of V-blank or by a $4210 read; /NMI is the flag ANDed with the enable, so
//      enabling NMI during V-blank with the flag set raises an edge. The H-IRQ and
//      H+V-IRQ flags set at dot HTIME + 3 and the V-IRQ flag at dot 2 of line VTIME
//      (approximations of the ~14 and ~10 master-clock latencies). The long dots at 323
//      and 327 are not modelled; the caller derives i_dot_tick from the master clock.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_timing #(
    parameter int LINES = 262                   // 262 = NTSC, 312 = PAL
)
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] System clock
    input  wire          i_rst_n,               // Active-low synchronous reset
    input  wire          i_dot_tick,            // One dot elapsed
    input  wire          i_overscan,            // Overscan: V-blank starts at line 240
    input  wire          i_interlace,           // SETINI interlace: an extra line in even frames
    input  wire          i_joy_busy,            // Auto-joypad read in progress
    input  wire          i_we,                  // Register write strobe
    input  wire          i_re,                  // Register read strobe (clears flags)
    input  wire  [15:0]  i_adr,                 // Register address ($42xx)
    input  wire  [7:0]   i_dat,                 // Write data
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_dat,                 // Read data for $4210-$4212
    output logic         o_hit,                 // i_adr is one of the readable registers
    output logic         o_nmi_n,               // [/NMI] To the CPU (active-low)
    output logic         o_irq_n,               // [/IRQ] To the CPU (active-low, level)
    output logic [8:0]   o_h,                   // Dot counter
    output logic [8:0]   o_v,                   // Line counter
    output logic         o_field,               // Interlace field
    output logic         o_vblank,              // In V-blank
    output logic         o_joy_start,           // Auto-joypad read start (line VBLANK_START, dot 33)
    output logic         o_hblank,              // In H-blank
    output logic [7:0]   o_nmitimen             // $4200 for the auto-joypad block
);

    localparam logic [8:0] DOTS            = 9'd340;
    localparam logic [8:0] HBLANK_START    = 9'd274;
    localparam logic [3:0] CPU_VERSION     = 4'd2;

    logic [7:0] r_nmitimen;
    logic [8:0] r_htime;
    logic [8:0] r_vtime;
    logic       r_field;                        // Toggles with each frame
    wire        w_last_line;                    // Interlace adds a line to even frames
    logic [8:0] r_h;
    logic [8:0] r_v;
    logic       r_nmi_flag;
    logic       r_irq_flag;
    logic [8:0] w_vblank_start;
    logic       w_nmi_en;
    logic [1:0] w_irq_mode;
    logic       w_irq_hit;
    logic [8:0] w_h_irq_dot;

    assign w_vblank_start = i_overscan ? 9'd240 : 9'd225;
    assign w_nmi_en       = r_nmitimen[7];
    assign w_irq_mode     = r_nmitimen[5:4];
    assign w_h_irq_dot    = r_htime + 9'd3;

    always_comb begin : IRQ_CONDITION
        case (w_irq_mode)
            2'b01:   w_irq_hit = (r_h == w_h_irq_dot);
            2'b10:   w_irq_hit = (r_v == r_vtime) && (r_h == 9'd2);
            2'b11:   w_irq_hit = (r_v == r_vtime) && (r_h == w_h_irq_dot);
            default: w_irq_hit = 1'b0;
        endcase
    end : IRQ_CONDITION

    always_comb begin : READ_MUX
        o_hit = 1'b1;
        case (i_adr)
            16'h4210: o_dat = {r_nmi_flag, 3'b000, CPU_VERSION};
            16'h4211: o_dat = {r_irq_flag, 7'b0000000};
            16'h4212: o_dat = {o_vblank, o_hblank, 5'b00000, i_joy_busy};
            default: begin o_dat = 8'h00; o_hit = 1'b0; end
        endcase
    end : READ_MUX

    // Interlace adds a line to frames with field 0.
    assign w_last_line = (r_v == (9'(LINES - 1) + ((i_interlace && !r_field) ? 9'd1 : 9'd0)));
    assign o_field    = r_field;
    assign o_h        = r_h;
    assign o_v        = r_v;
    assign o_vblank   = (r_v >= w_vblank_start);
    assign o_hblank   = (r_h >= HBLANK_START) || (r_h == 9'd0);
    assign o_nmi_n    = !(r_nmi_flag && w_nmi_en);
    assign o_irq_n    = !r_irq_flag;
    assign o_nmitimen = r_nmitimen;
    assign o_joy_start = i_dot_tick && r_nmitimen[0] && (r_v == w_vblank_start) && (r_h == 9'd33);

    always_ff @(posedge i_clk) begin : TIMING
        if (!i_rst_n) begin
            r_nmitimen <= 8'h00;
            r_htime    <= 9'h1FF;
            r_vtime    <= 9'h1FF;
            r_h        <= 9'd0;
            r_v        <= 9'd0;
            r_field    <= 1'b0;
            r_nmi_flag <= 1'b0;
            r_irq_flag <= 1'b0;
        end
        else begin
            if (i_dot_tick) begin
                if (r_h == DOTS - 9'd1) begin
                    r_h <= 9'd0;
                    r_v <= w_last_line ? 9'd0 : r_v + 9'd1;
                    if (w_last_line) begin
                        r_nmi_flag <= 1'b0;
                        r_field    <= !r_field;
                    end
                end
                else begin
                    r_h <= r_h + 9'd1;
                end
                if (r_h == 9'd1 && r_v == w_vblank_start) r_nmi_flag <= 1'b1;
                if (w_irq_hit)                            r_irq_flag <= 1'b1;
            end
            if (i_re && i_adr == 16'h4210) r_nmi_flag <= 1'b0;
            if (i_re && i_adr == 16'h4211) r_irq_flag <= 1'b0;
            if (i_we) begin
                case (i_adr)
                    16'h4200: begin
                        r_nmitimen <= i_dat;
                        if (i_dat[5:4] == 2'b00) r_irq_flag <= 1'b0;
                    end
                    16'h4207: r_htime[7:0]  <= i_dat;
                    16'h4208: r_htime[8]    <= i_dat[0];
                    16'h4209: r_vtime[7:0]  <= i_dat;
                    16'h420A: r_vtime[8]    <= i_dat[0];
                    default: ;
                endcase
            end
        end
    end : TIMING

endmodule
`default_nettype wire
