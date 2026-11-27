//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
    parameter integer CHAIN = 1,                // BSCAN user instruction: 1 USER1 (IR 0x3C2), 2 USER2 (0x3C3)
    parameter integer CW = 8,                   // o_cfg width in bits
    parameter [CW-1:0] CFG_RESET = {CW{1'b0}},  // o_cfg after reset
    parameter integer OW = 8                    // o_op_data width in bits (W >= 8 + OW)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low reset
    //------------------------------------------//---------------------------------------
    // Debug data                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [W-1:0]    i_status,            // Loaded at Capture-DR
    output reg             o_cmd,               // One-cycle pulse: a scan wrote 0xA5 or 0xA6
    output reg  [CW-1:0]   o_cfg,               // Configuration, set by a 0xA6 scan
    output reg             o_op,                // One-cycle pulse: a scan wrote 0xA7
    output reg  [OW-1:0]   o_op_data            // The OW bits after 0xA7
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire        w_capture;                      // BSCAN: Capture-DR with this instruction selected
    wire        w_drck;                         // BSCAN: TCK gated to Capture/Shift-DR
    wire        w_sel;                          // BSCAN: this instruction is current
    wire        w_shift;                        // BSCAN: Shift-DR
    wire        w_tdi;                          // BSCAN: TDI
    wire        w_update;                       // BSCAN: Update-DR
    reg [W-1:0] r_shift;                        // The shift register (DRCK domain)
    reg [2:0]   r_update_sync;                  // Update-DR & SEL, synchronized to i_clk

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    BSCAN_VIRTEX5 #(.JTAG_CHAIN(CHAIN)) u_bscan
    (   .CAPTURE ( w_capture ),
        .DRCK    ( w_drck    ),
        .RESET   (           ),
        .SEL     ( w_sel     ),
        .SHIFT   ( w_shift   ),
        .TDI     ( w_tdi     ),
        .UPDATE  ( w_update  ),
        .TDO     ( r_shift[0] ));

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge w_drck) begin
        if (w_capture)
            r_shift <= i_status;
        else if (w_shift)
            r_shift <= {w_tdi, r_shift[W-1:1]};
    end

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_update_sync <= 3'd0;
            o_cmd         <= 1'b0;
            o_cfg         <= CFG_RESET;
            o_op          <= 1'b0;
            o_op_data     <= {OW{1'b0}};
        end
        else begin
            r_update_sync <= {r_update_sync[1:0], w_update & w_sel};
            o_cmd         <= r_update_sync[1] & ~r_update_sync[2] &
                             ((r_shift[7:0] == 8'hA5) | (r_shift[7:0] == 8'hA6));
            if (r_update_sync[1] & ~r_update_sync[2] & (r_shift[7:0] == 8'hA6))
                o_cfg <= r_shift[CW+7:8];
            o_op <= r_update_sync[1] & ~r_update_sync[2] & (r_shift[7:0] == 8'hA7);
            if (r_update_sync[1] & ~r_update_sync[2] & (r_shift[7:0] == 8'hA7))
                o_op_data <= r_shift[OW+7:8];
        end
    end

endmodule : ml505_jtag_debug
`default_nettype wire
