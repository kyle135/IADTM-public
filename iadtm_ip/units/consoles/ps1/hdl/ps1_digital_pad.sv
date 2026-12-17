//---------------------------------------------------------------------------------------
// File Name: ps1_digital_pad.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: A PS1 digital controller, for a port of ps1_io
//      The controller end of a controller port: give it the state of its
//      buttons from any source (a USB controller, switches) and wire it to one port.
//
//      While attention is low the console clocks bytes in and out together, LSB first.
//      The pad changes its data at the falling clock edge and takes the command bit at the
//      rising edge:
//
//        console  01    42    00    00             00
//        pad      FF    41    5A    buttons 7-0    buttons 15-8   (0 = pressed)
//
//      After each byte but the last it pulls /ACK low for ACK_LEN clocks, ACK_DELAY
//      clocks after the byte's last rising edge (a BIOS ignores one in the first 3 us and
//      gives up after 100 us). Another first byte (81 is the memory card) or second byte
//      is not for this pad, which then stays silent until attention goes high. With
//      i_present low it never answers: an empty port.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_digital_pad
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       ACK_DELAY = 240,// Clocks from a byte's end to /ACK (7 us at 33.87 MHz)
    parameter int       ACK_LEN   = 100 // Clocks /ACK stays low (3 us)
)  (//----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // Buttons (i_clk, pressed = 1)     // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_present,      // A controller is plugged in
    // {Square, Cross, Circle, Triangle, R1, L1, R2, L2,
    //  Left, Down, Right, Up, Start, R3, L3, Select}
    input  wire  [15:0] i_buttons,
    //----------------------------------//-----------------------------------------------
    // The port (i_clk)                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_att_n,        // Attention (active low)
    input  wire         i_sck,          // Serial clock, high when idle
    input  wire         i_cmd,          // Command bit
    output logic        o_dat,          // Data bit (high when not answering)
    output wire         o_ack_n         // Acknowledge (active low)
);

    localparam int W = $clog2(ACK_DELAY + ACK_LEN + 1);

    logic        r_clk_q;               // i_sck a clock ago
    logic        r_listen;              // Still addressed
    logic [ 2:0] r_byte;                // Byte of the sequence, 0-4 (5: finished)
    logic [ 2:0] r_bit;
    logic [ 6:0] r_cmd;                 // Command bits so far, last one at bit 6
    logic [15:0] r_held;                // The buttons, taken at the start of the sequence
    logic [W-1:0] r_wait;               // Clocks until /ACK rises again

    wire  [ 7:0] w_cmd = {i_cmd, r_cmd};
    logic [ 7:0] w_reply;
    always_comb begin
        unique case (r_byte)
            3'd1:    w_reply = 8'h41;
            3'd2:    w_reply = 8'h5A;
            3'd3:    w_reply = ~r_held[7:0];
            3'd4:    w_reply = ~r_held[15:8];
            default: w_reply = 8'hFF;
        endcase
    end

    assign o_ack_n = !(r_wait != '0 && r_wait <= W'(ACK_LEN));

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_clk_q  <= 1'b1;
            r_listen <= 1'b0;
            r_byte   <= 3'd0;
            r_bit    <= 3'd0;
            r_cmd    <= 7'd0;
            r_held   <= 16'd0;
            r_wait   <= '0;
            o_dat    <= 1'b1;
        end else begin
            r_clk_q <= i_sck;
            if (r_wait != '0) r_wait <= r_wait - W'(1);
            if (i_att_n) begin
                r_listen <= i_present;
                r_byte   <= 3'd0;
                r_bit    <= 3'd0;
                r_wait   <= '0;
                r_held   <= i_buttons;
                o_dat    <= 1'b1;
            end else if (r_listen) begin
                if (r_clk_q && !i_sck)                // Falling edge: the next data bit
                    o_dat <= w_reply[r_bit];
                if (!r_clk_q && i_sck) begin          // Rising edge: the command bit
                    r_cmd <= {i_cmd, r_cmd[6:1]};
                    r_bit <= r_bit + 3'd1;
                    if (r_bit == 3'd7) begin
                        r_byte <= r_byte + 3'd1;
                        if ((r_byte == 3'd0 && w_cmd != 8'h01) || (r_byte == 3'd1 && w_cmd != 8'h42)
                            || r_byte == 3'd4)
                            r_listen <= 1'b0;           // Not for this pad, or the last byte
                        else
                            r_wait <= W'(ACK_DELAY + ACK_LEN);
                    end
                end
            end else if (i_sck)
                o_dat <= 1'b1;                          // Data idles high
        end
    end

endmodule : ps1_digital_pad
`default_nettype wire
