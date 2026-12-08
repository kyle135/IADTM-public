//---------------------------------------------------------------------------------------
// File Name: ps1_io.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 Controller / Memory Card / Serial I/O
//      Two SIO0 ports, each shared electrically between a controller and a
//      memory card (the attached peripheral is selected by command byte,
//      not by separate select lines). Registers live at 0x1F801040-
//      0x1F80105F (JOY_*) plus a secondary serial port, SIO1, for link-cable
//      style communication.
//
//      Stub (BUG-047): until Gate 7 gives this block its registers, every
//      access is acknowledged a cycle later, writes are dropped, reads return 0,
//      and every output holds its inactive level.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_io
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [ 4:2] i_adr,          // Word offset from 0x1F801040
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables (JOY_CTRL is lanes 2-3 of 0x48)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 1  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_ctl1_cmd,     // Serial command data to peripheral
    input  wire         i_ctl1_dat,     // Serial data from peripheral
    output wire         o_ctl1_att_n,   // Attention/select (active low)
    output wire         o_ctl1_clk,     // Serial shift clock
    input  wire         i_ctl1_ack_n,   // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 2  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_ctl2_cmd,     // Serial command data to peripheral
    input  wire         i_ctl2_dat,     // Serial data from peripheral
    output wire         o_ctl2_att_n,   // Attention/select (active low)
    output wire         o_ctl2_clk,     // Serial shift clock
    input  wire         i_ctl2_ack_n,   // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // SIO1 (auxiliary serial port)     // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_sio1_tx,      // Serial transmit
    input  wire         i_sio1_rx,      // Serial receive
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq_pad,      // Controller/memory-card interrupt (IRQ7)
    output wire         o_irq_sio1      // SIO1 interrupt (IRQ8)
);

    // Inputs the stub ignores
    wire w_unused = &{1'b0, i_adr, i_wdat, i_byte_en, i_ctl1_dat, i_ctl1_ack_n, i_ctl2_dat, i_ctl2_ack_n,
                      i_sio1_rx};

    // Same registered acknowledgement as ps1_ram: high from the second cycle of an access
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) o_ack <= 1'b0;
        else          o_ack <= i_sel && (i_we || i_re);
    end

    // Idle serial lines: command and clock high, attention deasserted, SIO1 marking
    assign o_rdat       = 32'd0;
    assign o_ctl1_cmd   = 1'b1;
    assign o_ctl1_att_n = 1'b1;
    assign o_ctl1_clk   = 1'b1;
    assign o_ctl2_cmd   = 1'b1;
    assign o_ctl2_att_n = 1'b1;
    assign o_ctl2_clk   = 1'b1;
    assign o_sio1_tx    = 1'b1;
    assign o_irq_pad    = 1'b0;
    assign o_irq_sio1   = 1'b0;

endmodule : ps1_io
`default_nettype wire
