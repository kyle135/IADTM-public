//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_address_unit.sv
//  Module:      mos_6502_address_unit
//  Description:
//      Effective address generator for the MOS 6502 skeleton. Supports a small
//      subset of addressing modes sufficient for smoke-test execution.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_address_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address width in bits
    parameter integer D = 8                     // Data width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic [A-1:0] i_pc,                  // Program counter value
    input  logic [D-1:0] i_a,                   // Accumulator register
    input  logic [D-1:0] i_x,                   // X index register
    input  logic [D-1:0] i_y,                   // Y index register
    input  logic [D-1:0] i_sp,                  // Stack pointer register
    input  logic [2:0]   i_addr_mode,           // Address mode selector
    input  logic [D-1:0] i_op_lo,               // Low operand byte
    input  logic [D-1:0] i_op_hi,               // High operand byte
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_addr                 // Effective address
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : ADDRESS_DECODE
        o_addr = i_pc;

        case (i_addr_mode)
            3'd0: o_addr = i_pc;                                     // Implied
            3'd1: o_addr = i_pc;                                     // Immediate (operand comes from PC stream)
            3'd2: o_addr = {8'h00, i_op_lo};                         // Zero-page
            3'd3: o_addr = {8'h00, (i_op_lo + i_x)};                 // Zero-page, X
            3'd4: o_addr = {8'h00, (i_op_lo + i_y)};                 // Zero-page, Y
            3'd5: o_addr = {8'h00, (i_op_lo + i_x)};                 // (Indirect, X) pointer location
            3'd6: o_addr = {8'h00, i_op_lo};                         // (Indirect), Y pointer base location
            3'd7: o_addr = {i_op_hi, i_op_lo};                       // Absolute
            default: o_addr = i_pc;
        endcase
    end : ADDRESS_DECODE

endmodule : mos_6502_address_unit
`default_nettype wire
