//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sld_virtual_jtag_model.sv
//  Module:      sld_virtual_jtag
//
//  Description:
//      Idle stand-in for the Altera sld_virtual_jtag node in Verilator benches of
//      fpga_top, which cannot elaborate the SLD hub. Same ports and parameters; TCK never
//      runs and no JTAG state is ever entered, so the mips32_1x4 debug block (HW-017)
//      stays idle. The block itself is checked through its own ports by
//      iadtm_ip/units/cpu/mips32_1x4/hvl/mips32_1x4_debug_tb.sv.
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sld_virtual_jtag
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter string  sld_auto_instance_index = "YES", // As on the Altera node (unused)
    parameter integer sld_instance_index      = 0,     // As on the Altera node (unused)
    parameter integer sld_ir_width            = 1      // Virtual IR width
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire                    tck,                 // TCK (held low)
    output wire                    tdi,                 // TDI
    input  wire                    tdo,                 // TDO (ignored)
    output wire [sld_ir_width-1:0] ir_in,               // Virtual IR
    input  wire [sld_ir_width-1:0] ir_out,              // Virtual IR capture (ignored)
    output wire                    virtual_state_cdr,   // Capture-DR
    output wire                    virtual_state_sdr,   // Shift-DR
    output wire                    virtual_state_e1dr,  // Exit1-DR
    output wire                    virtual_state_pdr,   // Pause-DR
    output wire                    virtual_state_e2dr,  // Exit2-DR
    output wire                    virtual_state_udr,   // Update-DR
    output wire                    virtual_state_cir,   // Capture-IR
    output wire                    virtual_state_uir    // Update-IR
);

    assign tck                = 1'b0;
    assign tdi                = 1'b0;
    assign ir_in              = '0;
    assign virtual_state_cdr  = 1'b0;
    assign virtual_state_sdr  = 1'b0;
    assign virtual_state_e1dr = 1'b0;
    assign virtual_state_pdr  = 1'b0;
    assign virtual_state_e2dr = 1'b0;
    assign virtual_state_udr  = 1'b0;
    assign virtual_state_cir  = 1'b0;
    assign virtual_state_uir  = 1'b0;

    wire unused = &{1'b0, tdo, ir_out};

endmodule : sld_virtual_jtag
`default_nettype wire
