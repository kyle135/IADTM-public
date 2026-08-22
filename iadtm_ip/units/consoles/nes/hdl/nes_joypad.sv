//---------------------------------------------------------------------------------------
//  File:        nes_joypad.sv
//  Module:      nes_joypad
//  Description:
//      Minimal NES-compatible joypad serial interface for one controller port.
//      Buttons are active-high in i_buttons with bit order:
//      [0]=A [1]=B [2]=Select [3]=Start [4]=Up [5]=Down [6]=Left [7]=Right
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_joypad (
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_strobe,
    input  wire       i_read_pulse,
    input  wire [7:0] i_buttons,
    output logic      o_serial_data
);

    logic [7:0] r_shift;
    logic       r_strobe_q;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_shift       <= 8'h00;
            r_strobe_q    <= 1'b0;
            o_serial_data <= 1'b0;
        end else begin
            r_strobe_q <= i_strobe;

            // Latch on strobe falling edge.
            if (r_strobe_q && !i_strobe) begin
                r_shift <= i_buttons;
            end

            if (i_strobe) begin
                // While strobe is high, repeatedly present A.
                o_serial_data <= i_buttons[0];
                r_shift       <= i_buttons;
            end else if (i_read_pulse) begin
                o_serial_data <= r_shift[0];
                r_shift       <= {1'b1, r_shift[7:1]};
            end
        end
    end

endmodule
