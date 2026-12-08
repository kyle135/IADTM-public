//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_operand_latch.sv
//  Module:      mos_6502_operand_latch
//  Description:
//      Operand and indirect address latches for the MOS 6502. Captures low/high
//      bytes of fetched operands, indirect pointer addresses, and RMW results
//      during the fetch and execute phases of instruction execution.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_operand_latch
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Control strobes                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_op_lo_load,          // Load operand low byte
    input  wire          i_op_hi_load,          // Load operand high byte
    input  wire          i_ind_lo_load,         // Load indirect low byte
    input  wire          i_ind_hi_load,         // Load indirect high byte
    //------------------------------------------//---------------------------------------
    // Bus data input                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_bus_rdata,           // Latched bus read data
    //------------------------------------------//---------------------------------------
    // RMW result (from ALU)                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_alu_y,               // ALU result (for RMW latch)
    input  wire  [4:0]   i_ctrl_state,          // Control FSM state
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_op_lo,               // Latched operand low byte
    output logic [D-1:0] o_op_hi,               // Latched operand high byte
    output logic [D-1:0] o_ind_lo,              // Latched indirect low byte
    output logic [D-1:0] o_ind_hi,              // Latched indirect high byte
    output logic [D-1:0] o_rmw_q                // Latched RMW ALU result
);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : OPERAND_LATCHES
        if (!i_rst_n) begin
            o_op_lo  <= '0;
            o_op_hi  <= '0;
            o_ind_lo <= '0;
            o_ind_hi <= '0;
            o_rmw_q  <= '0;
        end else begin
            if (i_op_lo_load)  o_op_lo  <= i_bus_rdata;
            if (i_op_hi_load)  o_op_hi  <= i_bus_rdata;
            if (i_ind_lo_load) o_ind_lo <= i_bus_rdata;
            if (i_ind_hi_load) o_ind_hi <= i_bus_rdata;
            // Latch ALU result at end of RMW execute (state 23) for writeback
            if (i_ctrl_state == 5'd23) o_rmw_q <= i_alu_y;
        end
    end : OPERAND_LATCHES

endmodule : mos_6502_operand_latch
`default_nettype wire
