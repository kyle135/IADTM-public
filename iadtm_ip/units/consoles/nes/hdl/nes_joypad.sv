//---------------------------------------------------------------------------------------
// File Name: nes_joypad.sv
// Module:      nes_joypad
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
//  Description:
//      Minimal NES-compatible joypad serial interface for one controller port.
//      Buttons are active-high in i_buttons with bit order:
//      [0]=A [1]=B [2]=Select [3]=Start [4]=Up [5]=Down [6]=Left [7]=Right
//      A 4021 shift register, as in the pad: while the strobe is high it follows the
//      buttons, and each read shifts it at the end of the CPU cycle. The CPU takes the
//      data within the read's cycle, so the output is the register itself: A on the
//      first read. (A register after it once gave A twice, every other button a read
//      late and never Right.)
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_joypad (
    //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire         i_clk,                      // Clock
    input  wire         i_rst_n,                    // Reset (active low)
    //----------------------------------------------//-----------------------------------
    // Joypad Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire         i_strobe,                   // Strobe signal
    input  wire         i_rd_pulse,                 // Read pulse signal
    input  wire  [7:0]  i_buttons,                  // Button states
    output wire         o_serial_dat                // Serial data output
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [7:0] r_shift;                // Shift register for serializing button states

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n)        r_shift <= 8'h00;
        else if (i_strobe)   r_shift <= i_buttons;
        else if (i_rd_pulse) r_shift <= {1'b1, r_shift[7:1]};   // Reads after the eighth give 1
    end

    assign o_serial_dat = i_strobe ? i_buttons[0] : r_shift[0];

endmodule : nes_joypad
`default_nettype wire
