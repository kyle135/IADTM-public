//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_irq.sv
//  Module:      ng_irq
//  Description:
//      Neo Geo 68000 interrupt priority encoder and REG_IRQACK. Three pending flags,
//      one per level, drive /IPL2-0 with the highest pending level:
//
//        Level  Source                                  Set by          Acknowledge
//        3      pending after reset (cold boot)         reset           D0
//        2      LSPC timer                              i_timer pulse   D1
//        1      V-blank                                 i_vblank pulse  D2
//
//      A flag stays set until software acknowledges it: a write to REG_IRQACK
//      ($3C000C, LSPC offset 6) clears every level whose data bit is 1. The 68000's
//      interrupt acknowledge cycle does not clear anything, so a handler that does not
//      acknowledge is taken again. A source pulse in the same clock as an acknowledge
//      of its level wins (the flag stays set). The LSPC ignores the data strobes, and a
//      68000 byte write puts its byte on both halves of the bus, so D2-D0 are taken
//      from the bus whatever the byte lanes. /IPL is registered, so it changes the
//      clock after a flag does.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_irq
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Interrupt sources                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank,             // One-clock pulse: level 1 pending
    input  wire           i_timer,              // One-clock pulse: level 2 pending
    //------------------------------------------//---------------------------------------
    // REG_IRQACK                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_lspc_sel,           // The cycle is in the LSPC registers
    input  wire           i_wr,                 // Device write pulse
    input  wire  [ 2:0]   i_adr,                // LSPC word offset (A3-A1)
    input  wire  [ 2:0]   i_dat,                // D2-D0 of the write
    //------------------------------------------//---------------------------------------
    // 68000 and status                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 2:0]   o_ipl_n,              // /IPL2-0, the highest pending level
    output logic [ 3:1]   o_pending             // Pending flags {level 3, 2, 1}
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] LSPC_IRQACK = 3'd6;  // $3C000C

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 3:1]  r_pend;                       // Pending flags
    logic [ 2:0]  r_ipl_n;                      // Registered /IPL

    // Combinational signals
    logic         c_ack_wr;                     // A write to REG_IRQACK
    logic [ 3:1]  c_ack;                        // Levels acknowledged this clock
    logic [ 3:1]  c_set;                        // Levels raised this clock
    logic [ 3:1]  c_pend;                       // Next pending flags
    logic [ 2:0]  c_level;                      // Highest level in c_pend

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_ack_wr = i_lspc_sel && i_wr && (i_adr == LSPC_IRQACK);
    assign c_ack    = c_ack_wr ? {i_dat[0], i_dat[1], i_dat[2]} : 3'b000;
    assign c_set    = {1'b0, i_timer, i_vblank};
    assign c_pend   = (r_pend & ~c_ack) | c_set;

    always_comb begin : PRIORITY
        if (c_pend[3])
            c_level = 3'd3;
        else if (c_pend[2])
            c_level = 3'd2;
        else if (c_pend[1])
            c_level = 3'd1;
        else
            c_level = 3'd0;
    end : PRIORITY

    assign o_ipl_n   = r_ipl_n;
    assign o_pending = r_pend;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PENDING
        if (!i_rst_n) begin
            r_pend  <= 3'b100;
            r_ipl_n <= ~3'd3;
        end
        else begin
            r_pend  <= c_pend;
            r_ipl_n <= ~c_level;
        end
    end : PENDING

endmodule : ng_irq
`default_nettype wire
