//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_controller_port.sv
//  Module:      tg16_controller_port
//  Description:
//      A TG16 pad, two-button or six-button, as its multiplexer chip: with CLR (the CPU's
//      output port bit 1) high the four data lines read low; otherwise SEL (bit 0) high
//      gives Up, Right, Down, Left on bits 0-3 and SEL low gives I, II, Select, Run. The
//      lines are active low (a pressed button reads 0).
//
//      Six-button mode (i_six, the pad's 2/6 switch): the pad has a second bank, and each
//      CLR pulse (counted on its rising edge) switches between them, so a game that scans
//      once per frame sees them alternately. In the second bank SEL high reads 0000 (all
//      four directions pressed, which a real pad cannot do: the game's sign of a
//      six-button pad) and SEL low reads III, IV, V, VI on bits 0-3. With i_six low the
//      pad is the two-button one and the bank stays at the first.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_controller_port
(   //------------------------------------------//---------------------------------------
    // Signals                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire  [7:0]    i_buttons,            // Pressed = 1: Run Sel II I Left Down Right Up
    input  wire  [3:0]    i_buttons6,           // Pressed = 1: VI V IV III
    input  wire           i_six,                // Six-button mode
    input  wire           i_sel,                // Output port bit 0
    input  wire           i_clr,                // Output port bit 1
    output wire  [3:0]    o_data_n              // Input port bits 3:0
);
    logic r_clr_q;                              // CLR last clock
    logic r_bank;                               // Six-button pad: the second bank

    always_ff @(posedge i_clk) begin : BANK
        if (!i_rst_n) begin
            r_clr_q <= 1'b0;
            r_bank  <= 1'b0;
        end else begin
            r_clr_q <= i_clr;
            if (!i_six)                  r_bank <= 1'b0;
            else if (i_clr && !r_clr_q)  r_bank <= !r_bank;
        end
    end : BANK

    assign o_data_n = i_clr  ? 4'b0000 :
                      r_bank ? (i_sel ? 4'b0000 : ~i_buttons6) :
                      i_sel  ? ~i_buttons[3:0] : ~i_buttons[7:4];
endmodule
`default_nettype wire
