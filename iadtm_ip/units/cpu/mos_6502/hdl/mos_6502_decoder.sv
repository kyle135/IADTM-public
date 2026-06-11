//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_decoder.sv
//  Module:      mos_6502_decoder
//  Description:
//      Minimal opcode decoder for the MOS 6502 skeleton. Emits ALU operation,
//      address mode, and coarse control qualifiers for branch, jump, and store.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_decoder
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Opcode width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic [D-1:0] i_opcode,              // Instruction opcode
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]   o_alu_op,              // Selected ALU operation
    output logic [2:0]   o_addr_mode,           // Addressing mode enum value
    output logic         o_is_branch,           // Branch-class instruction
    output logic         o_is_jump,             // Jump-class instruction
    output logic         o_is_store             // Store-class instruction
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : OPCODE_DECODE
        o_alu_op    = 4'h0;
        o_addr_mode = 3'h0;
        o_is_branch = 1'b0;
        o_is_jump   = 1'b0;
        o_is_store  = 1'b0;

        case (i_opcode)
            8'hA9: begin
                o_alu_op    = 4'h6;
                o_addr_mode = 3'd6;
            end
            8'hEA: begin
                o_alu_op    = 4'h0;
                o_addr_mode = 3'd0;
            end
            8'h4C,
            8'h6C: begin
                o_is_jump = 1'b1;
            end
            8'h8D: begin
                o_is_store  = 1'b1;
                o_addr_mode = 3'd7;
            end
            8'h85: begin
                o_is_store  = 1'b1;
                o_addr_mode = 3'd1;
            end
            8'h95,
            8'h9D,
            8'h99,
            8'h81,
            8'h91: begin
                o_is_store = 1'b1;
            end
            8'h10,
            8'h30,
            8'h50,
            8'h70,
            8'h90,
            8'hB0,
            8'hD0,
            8'hF0: begin
                o_is_branch = 1'b1;
            end
            default: begin
            end
        endcase
    end : OPCODE_DECODE

endmodule : mos_6502_decoder
`default_nettype wire
