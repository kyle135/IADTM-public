//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_jtag_debug.sv
//  Module:      gx75_jtag_debug
//  Description:
//      A W-bit debug register reached through an Altera virtual JTAG node
//      (sld_virtual_jtag, 1-bit virtual IR). It keeps the scan protocol of the
//      ML505's ml505_jtag_debug: Capture-DR loads i_status; the bits leave on
//      TDO bit 0 first, so quartus_stp `device_virtual_dr_shift -length W
//      -value_in_hex` returns i_status as one hex number. Bits shifted in during
//      that scan are kept: when Update-DR ends a scan whose first eight bits were
//      0xA5, o_cmd pulses for one i_clk cycle; for 0xA6, o_cfg takes the next CW
//      bits and o_cmd pulses too; for 0xA7, o_op_data takes the next OW bits and
//      o_op pulses instead.
//
//      Select the node with virtual IR 1 (`device_virtual_ir_shift -ir_value 1`)
//      before the DR scan.
//
//      i_status is meant to be static (results of finished measurements), so it
//      crosses from i_clk to TCK without synchronizers.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_jtag_debug
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer W = 256,                  // Register width in bits (>= 8 + CW, >= 8 + OW)
    parameter integer INDEX = 0,                // sld_virtual_jtag instance index
    parameter integer CW = 8,                   // o_cfg width in bits
    parameter [CW-1:0] CFG_RESET = {CW{1'b0}},  // o_cfg after reset
    parameter integer OW = 8                    // o_op_data width in bits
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
    wire        w_tck;                          // Virtual JTAG: TCK
    wire        w_tdi;                          // Virtual JTAG: TDI
    wire [0:0]  w_ir;                           // Virtual JTAG: virtual IR
    wire        w_cdr;                          // Virtual JTAG: Capture-DR
    wire        w_sdr;                          // Virtual JTAG: Shift-DR
    wire        w_udr;                          // Virtual JTAG: Update-DR
    reg [W-1:0] r_shift;                        // The shift register (TCK domain)
    reg         r_update_tgl = 1'b0;            // Toggles at each Update-DR (TCK domain)
    reg [2:0]   r_update_sync;                  // r_update_tgl, synchronized to i_clk
    wire        w_update;                       // One i_clk cycle after each Update-DR

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    sld_virtual_jtag
    #(  .sld_auto_instance_index ( "NO"  ),
        .sld_instance_index      ( INDEX ),
        .sld_ir_width            ( 1     ))
    u_vjtag
    (   .tck                ( w_tck      ),
        .tdi                ( w_tdi      ),
        .tdo                ( r_shift[0] ),
        .ir_in              ( w_ir       ),
        .ir_out             ( w_ir       ),
        .virtual_state_cdr  ( w_cdr      ),
        .virtual_state_sdr  ( w_sdr      ),
        .virtual_state_e1dr (            ),
        .virtual_state_pdr  (            ),
        .virtual_state_e2dr (            ),
        .virtual_state_udr  ( w_udr      ),
        .virtual_state_cir  (            ),
        .virtual_state_uir  (            ));

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge w_tck) begin
        if (w_cdr)
            r_shift <= i_status;
        else if (w_sdr)
            r_shift <= {w_tdi, r_shift[W-1:1]};
        if (w_udr)
            r_update_tgl <= ~r_update_tgl;
    end

    assign w_update = r_update_sync[2] ^ r_update_sync[1];

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_update_sync <= 3'd0;
            o_cmd         <= 1'b0;
            o_cfg         <= CFG_RESET;
            o_op          <= 1'b0;
            o_op_data     <= {OW{1'b0}};
        end
        else begin
            r_update_sync <= {r_update_sync[1:0], r_update_tgl};
            o_cmd         <= w_update & ((r_shift[7:0] == 8'hA5) | (r_shift[7:0] == 8'hA6));
            if (w_update & (r_shift[7:0] == 8'hA6))
                o_cfg <= r_shift[CW+7:8];
            o_op <= w_update & (r_shift[7:0] == 8'hA7);
            if (w_update & (r_shift[7:0] == 8'hA7))
                o_op_data <= r_shift[OW+7:8];
        end
    end

endmodule : gx75_jtag_debug
`default_nettype wire
