//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_smpc.sv
//  Module:      ss_smpc
//  Description:
//      System manager and peripheral control, at the level of its command interface
//      (decision D3): the registers at 0x010_0000 (IREG0-6, COMREG, OREG0-31, SR, SF,
//      PDR/DDR, IOSEL, EXLE), the commands MSHON, SSHON/SSHOFF, SNDON/SNDOFF, CDON/CDOFF,
//      SYSRES, CKCHG320/352, NMIREQ, RESENAB/RESDISA, INTBACK, SETTIME and SETSMEM, the
//      two pad ports and the RTC. Registers sit on odd byte addresses (i_ofs[6:1]).
//
//      Gate 0: the port list. Reads 0; out of reset the slave and the sound CPU stay
//      off and the clock is the 320 one. The commands are Gate 3; INTBACK's peripheral
//      data, the RTC and SMEM are Gate 9.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_smpc
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // SMPC clock enable (4 MHz class)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU port (C-bus, SMPC region)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [6:0]    i_ofs,                // Byte offset in the window
    input  wire           i_we,                 // Write
    input  wire  [7:0]    i_wdat,               // Write data (the odd byte)
    output logic          o_ready,              // Cycle done
    output logic [7:0]    o_rdat,               // Read data
    //------------------------------------------//---------------------------------------
    // System control                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_slave_on,           // SSHON/SSHOFF: slave SH-2 out of reset
    output logic          o_snd_on,             // SNDON/SNDOFF: 68000 out of reset
    output logic          o_cd_on,              // CDON/CDOFF
    output logic          o_clk352,             // CKCHG352 (1) / CKCHG320 (0)
    output logic          o_sys_reset,          // SYSRES / CKCHG: reset the system
    output logic          o_nmi,                // NMI to the master SH-2
    output logic          o_irq,                // SMPC interrupt to the SCU
    output logic          o_pad_irq,            // Pad interrupt to the SCU
    //------------------------------------------//---------------------------------------
    // Peripherals                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_pad1,               // Port 1 standard pad, active-high
    input  wire  [15:0]   i_pad2,               // Port 2 standard pad, active-high
    input  wire           i_reset_btn           // Console reset button
);
    assign o_ready     = i_req;
    assign o_rdat      = '0;
    assign o_slave_on  = 1'b0;
    assign o_snd_on    = 1'b0;
    assign o_cd_on     = 1'b0;
    assign o_clk352    = 1'b0;
    assign o_sys_reset = 1'b0;
    assign o_nmi       = 1'b1;          // the NMI pin idles high: low as reset ends is a manual reset (HM 4.2)
    assign o_irq       = 1'b0;
    assign o_pad_irq   = 1'b0;

    wire unused = &{1'b0, i_clk, i_ce, i_rst_n, i_ofs, i_we, i_wdat, i_pad1, i_pad2,
                    i_reset_btn};
endmodule
`default_nettype wire
