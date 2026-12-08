//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_address_unit.sv
//  Module:      mos_6502_address_unit
//  Description:
//      Effective address generator for the MOS 6502. Computes the base
//      effective address from the control addressing mode, and also produces
//      the indexed final address (abs+X, abs+Y, IZX, IZY) used during execute
//      and writeback phases.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_address_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address width in bits
    parameter integer D = 8                     // Data width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs — base address mode                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [A-1:0] i_pc,                  // Program counter value
    input  wire  [D-1:0] i_a,                   // Accumulator register
    input  wire  [D-1:0] i_x,                   // X index register
    input  wire  [D-1:0] i_y,                   // Y index register
    input  wire  [D-1:0] i_sp,                  // Stack pointer register
    input  wire  [2:0]   i_addr_mode,           // Control-unit address mode selector
    input  wire  [D-1:0] i_op_lo,               // Low operand byte
    input  wire  [D-1:0] i_op_hi,               // High operand byte
    //------------------------------------------//---------------------------------------
    // Inputs — indexed final address            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]   i_ctrl_state,          // Control FSM state
    input  wire  [2:0]   i_dec_addr_mode,       // Decoder address mode (for ABS check)
    input  wire          i_abs_x_mode,          // Absolute,X opcode
    input  wire          i_abs_y_mode,          // Absolute,Y opcode
    input  wire          i_izx_mode,            // Indexed-indirect (IZX) opcode
    input  wire          i_izy_mode,            // Indirect-indexed (IZY) opcode
    input  wire  [D-1:0] i_ind_lo,              // Latched indirect pointer low byte
    input  wire  [D-1:0] i_ind_hi,              // Latched indirect pointer high byte
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_addr,                // Base effective address
    output logic [A-1:0] o_eff_addr_preliminary,// Indexed address before carry correction
    output logic [A-1:0] o_eff_addr_final,      // Indexed / indirect final address
    output logic         o_page_cross           // Indexed address crosses a page
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic       w_use_indexed_eff;       // High during execute/read/writeback phases
    logic [A:0] w_indexed_sum;           // Indexed sum including carry
    logic w_unused;                      // Sink for unused input ports

    //-----------------------------------------------------------------------------------
    // Sink unused input ports to silence UNUSED lint (no functional effect)
    //-----------------------------------------------------------------------------------
    assign w_unused = &{1'b0, i_a, i_sp};

    //-----------------------------------------------------------------------------------
    // Base effective address
    //-----------------------------------------------------------------------------------
    always_comb begin : ADDRESS_DECODE
        o_addr = i_pc;

        case (i_addr_mode)
            3'd0: o_addr = i_pc;                                     // Implied
            3'd1: o_addr = i_pc;                                     // Immediate
            3'd2: o_addr = {8'h00, i_op_lo};                         // Zero-page
            3'd3: o_addr = {8'h00, (i_op_lo + i_x)};                 // Zero-page, X
            3'd4: o_addr = {8'h00, (i_op_lo + i_y)};                 // Zero-page, Y
            3'd5: o_addr = {8'h00, (i_op_lo + i_x)};                 // (Indirect, X)
            3'd6: o_addr = {8'h00, i_op_lo};                         // (Indirect), Y
            3'd7: o_addr = {i_op_hi, i_op_lo};                       // Absolute
            default: o_addr = i_pc;
        endcase
    end : ADDRESS_DECODE

    //-----------------------------------------------------------------------------------
    // Indexed final address
    // Only applied during execute/read/writeback states; operand-fetch states
    // must keep using the PC-driven base address.
    //-----------------------------------------------------------------------------------
    assign w_use_indexed_eff = (i_ctrl_state == 5'd5)  || (i_ctrl_state == 5'd6)  ||
                               (i_ctrl_state == 5'd23) || (i_ctrl_state == 5'd24) ||
                               (i_ctrl_state == 5'd30);

    always_comb begin : INDEXED_ADDRESS
        w_indexed_sum = {1'b0, o_addr};
        o_eff_addr_preliminary = o_addr;

        if (i_izy_mode) begin
            w_indexed_sum = {1'b0, i_ind_hi, i_ind_lo} + (A+1)'(i_y);
            o_eff_addr_preliminary = {i_ind_hi, w_indexed_sum[7:0]};
        end else if ((i_dec_addr_mode == 3'd7) && i_abs_x_mode) begin
            w_indexed_sum = {1'b0, i_op_hi, i_op_lo} + (A+1)'(i_x);
            o_eff_addr_preliminary = {i_op_hi, w_indexed_sum[7:0]};
        end else if ((i_dec_addr_mode == 3'd7) && i_abs_y_mode) begin
            w_indexed_sum = {1'b0, i_op_hi, i_op_lo} + (A+1)'(i_y);
            o_eff_addr_preliminary = {i_op_hi, w_indexed_sum[7:0]};
        end else if (i_izx_mode) begin
            w_indexed_sum = {1'b0, i_ind_hi, i_ind_lo};
            o_eff_addr_preliminary = {i_ind_hi, i_ind_lo};
        end

        o_eff_addr_final = w_use_indexed_eff ? w_indexed_sum[A-1:0] : o_addr;
        if (!w_use_indexed_eff)
            o_eff_addr_preliminary = o_addr;
        o_page_cross = w_use_indexed_eff &&
                   (o_eff_addr_preliminary[A-1:8] != o_eff_addr_final[A-1:8]) &&
                   (i_izy_mode || i_abs_x_mode || i_abs_y_mode);
    end : INDEXED_ADDRESS

endmodule : mos_6502_address_unit
`default_nettype wire
