//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_jtag_debug.sv
//  Module:      ml505_jtag_debug
//  Description:
//      A W-bit debug register on one of the FPGA's JTAG user instructions
//      (CHAIN 1: USER1, IR 0x3C2; CHAIN 2: USER2, IR 0x3C3) through BSCAN_VIRTEX5.
//      Capture-DR loads i_status; the bits leave on TDO
//      bit 0 first, so an OpenOCD `drscan xc5v.tap W 0` returns i_status as one
//      hex number. Bits shifted in during that scan are kept: when Update-DR
//      ends a scan whose first eight bits were 0xA5 (drscan value ...A5), o_cmd
//      pulses for one i_clk cycle; for 0xA6, o_cfg takes the next CW bits
//      (with CW = 8, drscan value 0xCCA6 sets o_cfg = 0xCC) and o_cmd pulses too;
//      for 0xA7, o_op_data takes the next OW bits and o_op pulses instead.
//
//      i_status is meant to be static (results of finished tests), so it crosses
//      from i_clk to the JTAG clock without synchronizers.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_jtag_debug
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer W = 1024,                 // Register width in bits (>= 8 + CW)
    parameter integer CHAIN = 1,                // BSCAN instruction: 1 USER1 (0x3C2), 2 USER2 (0x3C3)
    parameter integer CW = 8,                   // o_cfg width in bits
    parameter [CW-1:0] CFG_RESET = {CW{1'b0}},  // o_cfg after reset
    parameter integer OW = 8                    // o_op_data width in bits (W >= 8 + OW)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Debug data                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [W-1:0]    i_status,            // Loaded at Capture-DR
    output logic           o_cmd,               // One-cycle pulse: a scan wrote 0xA5 or 0xA6
    output logic [CW-1:0]  o_cfg,               // Configuration, set by a 0xA6 scan
    output logic           o_op,                // One-cycle pulse: a scan wrote 0xA7
    output logic [OW-1:0]  o_op_data            // The OW bits after 0xA7
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0] CMD_RUN    = 8'hA5;  // Rerun the probe, BIST and CPU
    localparam logic [7:0] CMD_CONFIG = 8'hA6;  // Set o_cfg, then rerun
    localparam logic [7:0] CMD_OP     = 8'hA7;  // Pass o_op_data on (o_op)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [W-1:0]  r_shift;                     // The shift register (DRCK domain)
    logic [2:0]    r_update_sync;               // Update-DR & SEL, synchronized to i_clk

    // Combinational signals
    logic          c_update;                    // A scan's Update-DR just reached i_clk

    // Wire / connectivity signals (BSCAN outputs)
    wire           w_capture;                   // Capture-DR with this instruction selected
    wire           w_drck;                      // TCK gated to Capture/Shift-DR
    wire           w_sel;                       // This instruction is current
    wire           w_shift;                     // Shift-DR
    wire           w_tdi;                       // TDI
    wire           w_update;                    // Update-DR

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_update = r_update_sync[1] & ~r_update_sync[2];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // The JTAG side. No reset: DRCK only runs during a scan, and every scan starts
    // with Capture-DR, which loads the whole register.
    always_ff @(posedge w_drck) begin : SHIFT_REGISTER
        if (w_capture)
            r_shift <= i_status;
        else if (w_shift)
            r_shift <= {w_tdi, r_shift[W-1:1]};
    end : SHIFT_REGISTER

    // The system side. r_shift is stable once Update-DR has been seen here.
    always_ff @(posedge i_clk) begin : COMMANDS
        if (!i_rst_n) begin
            r_update_sync <= '0;
            o_cmd         <= 1'b0;
            o_cfg         <= CFG_RESET;
            o_op          <= 1'b0;
            o_op_data     <= '0;
        end
        else begin
            r_update_sync <= {r_update_sync[1:0], w_update & w_sel};
            o_cmd         <= c_update & ((r_shift[7:0] == CMD_RUN) | (r_shift[7:0] == CMD_CONFIG));
            o_op          <= c_update & (r_shift[7:0] == CMD_OP);
            if (c_update & (r_shift[7:0] == CMD_CONFIG))
                o_cfg <= r_shift[CW+7:8];
            if (c_update & (r_shift[7:0] == CMD_OP))
                o_op_data <= r_shift[OW+7:8];
        end
    end : COMMANDS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    BSCAN_VIRTEX5 #(.JTAG_CHAIN(CHAIN)) u_bscan
    (   .CAPTURE ( w_capture  ),                // [O][1] Capture-DR
        .DRCK    ( w_drck     ),                // [O][1] Gated TCK
        .RESET   (            ),                // [O][1] Test-Logic-Reset (unused)
        .SEL     ( w_sel      ),                // [O][1] Instruction selected
        .SHIFT   ( w_shift    ),                // [O][1] Shift-DR
        .TDI     ( w_tdi      ),                // [O][1] TDI
        .UPDATE  ( w_update   ),                // [O][1] Update-DR
        .TDO     ( r_shift[0] ));               // [I][1] TDO
endmodule : ml505_jtag_debug
`default_nettype wire
