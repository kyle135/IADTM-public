//---------------------------------------------------------------------------------------
// File Name: nes_joypad.sv
// Module:      nes_joypad
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
//  Description:
//      Minimal NES-compatible joypad serial interface for one controller port.
//      Buttons are active-high in i_buttons with bit order:
//      [0]=A [1]=B [2]=Select [3]=Start [4]=Up [5]=Down [6]=Left [7]=Right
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
    output logic        o_serial_dat                // Serial data output
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [7:0] r_shift;                // Shift register for serializing button states
    logic       r_strobe_q;             // Registered strobe signal for edge detection


    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_shift       <= 8'h00;
            r_strobe_q    <= 1'b0;
            o_serial_dat <= 1'b0;
        end else begin
            r_strobe_q <= i_strobe;

            // Latch on strobe falling edge.
            if (r_strobe_q && !i_strobe) begin
                r_shift <= i_buttons;
            end

            if (i_strobe) begin
                // While strobe is high, repeatedly present A.
                o_serial_dat <= i_buttons[0];
                r_shift       <= i_buttons;
            end else if (i_rd_pulse) begin
                o_serial_dat <= r_shift[0];
                r_shift       <= {1'b1, r_shift[7:1]};
            end
        end
    end

endmodule : nes_joypad
`default_nettype wire
