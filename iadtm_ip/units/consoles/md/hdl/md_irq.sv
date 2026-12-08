//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_irq.sv
//  Module:      md_irq
//  Description:
//      Mega Drive 68000 interrupt encoder (the VDP's interrupt side). Three sources,
//      each with a pending flag and an enable:
//
//        Source             Level  Enable (VDP register bit)   Pending set by
//        V-interrupt        6      IE0 (register 1 bit 5)      i_vint (pulse)
//        H-interrupt        4      IE1 (register 0 bit 4)      i_hint (pulse)
//        External (TH)      2      IE2 (register 11 bit 3)     i_ext (pulse)
//
//      A flag is set whether or not its source is enabled, so enabling a source with
//      its flag already set interrupts at once, as on the console. /IPL carries the
//      highest level that is both pending and enabled; the 68000's mask decides
//      whether it is taken. The interrupt acknowledge (i_iack, a one-clock pulse with
//      the level from A3-A1) clears that level's flag; a request in the same clock
//      wins. o_vint_pend is the V-interrupt flag for the VDP status register (F).
//
//      Until Gate 4 the requests and enables come from md's ports.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_irq
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Requests and enables                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vint,               // V-interrupt request (pulse)
    input  wire           i_hint,               // H-interrupt request (pulse)
    input  wire           i_ext,                // External interrupt request (pulse)
    input  wire           i_ie0,                // V-interrupt enable
    input  wire           i_ie1,                // H-interrupt enable
    input  wire           i_ie2,                // External interrupt enable
    //------------------------------------------//---------------------------------------
    // 68000                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_iack,               // Interrupt acknowledge (pulse)
    input  wire  [ 2:0]   i_iack_level,         // Level acknowledged (A3-A1)
    output logic [ 2:0]   o_ipl_n,              // /IPL2-0
    output logic          o_vint_pend,          // V-interrupt pending (status F)
    output logic          o_hint_pend,          // H-interrupt pending
    output logic          o_ext_pend            // External interrupt pending
);

    logic c_ack6, c_ack4, c_ack2;               // Acknowledge of each level
    logic [2:0] c_level;                        // Level presented

    assign c_ack6 = i_iack && (i_iack_level == 3'd6);
    assign c_ack4 = i_iack && (i_iack_level == 3'd4);
    assign c_ack2 = i_iack && (i_iack_level == 3'd2);

    always_comb begin : ENCODE
        if (o_vint_pend && i_ie0)      c_level = 3'd6;
        else if (o_hint_pend && i_ie1) c_level = 3'd4;
        else if (o_ext_pend && i_ie2)  c_level = 3'd2;
        else                           c_level = 3'd0;
    end : ENCODE

    assign o_ipl_n = ~c_level;

    always_ff @(posedge i_clk) begin : PENDING
        if (!i_rst_n) begin
            o_vint_pend <= 1'b0;
            o_hint_pend <= 1'b0;
            o_ext_pend  <= 1'b0;
        end
        else begin
            o_vint_pend <= i_vint || (o_vint_pend && !c_ack6);
            o_hint_pend <= i_hint || (o_hint_pend && !c_ack4);
            o_ext_pend  <= i_ext  || (o_ext_pend  && !c_ack2);
        end
    end : PENDING

endmodule : md_irq
`default_nettype wire
