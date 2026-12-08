//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_branch_resolver.sv
//  Module:      mos_6502_branch_resolver
//  Description:
//      Branch and jump target resolver for the MOS 6502. Computes branch offsets
//      and absolute/indirect jump targets, and routes them to the program counter
//      based on instruction class and condition evaluation.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_branch_resolver
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width
    parameter integer D = 8                     // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [A-1:0] i_pc,                  // Current program counter
    input  wire  [D-1:0] i_opcode,              // Opcode byte (for branch condition bits)
    input  wire  [D-1:0] i_op_lo,               // Operand low byte (branch offset)
    input  wire  [D-1:0] i_op_hi,               // Operand high byte
    input  wire  [D-1:0] i_ind_lo,              // Indirect target low byte
    input  wire  [D-1:0] i_ind_hi,              // Indirect target high byte
    input  wire  [3:0]   i_instr_class,         // Instruction class
    input  wire  [2:0]   i_addr_mode,           // Addressing mode
    input  wire  [D-1:0] i_p,                   // Processor status flags
    input  wire          i_is_jump,             // Jump instruction detected
    input  wire          i_is_indirect_jump,    // JMP ($xxxx) instruction
    input  wire          i_is_branch,           // Branch instruction detected
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_target_pc,           // Calculated target PC
    output logic         o_is_branch_taken,     // Branch is actually taken
    output logic         o_is_jump              // Jump instruction detected
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Instruction classes
    localparam logic [3:0] CLS_LDA = 4'd0;
    localparam logic [3:0] CLS_LDX = 4'd1;
    localparam logic [3:0] CLS_LDY = 4'd2;
    localparam logic [3:0] CLS_STA = 4'd3;
    localparam logic [3:0] CLS_STX = 4'd4;
    localparam logic [3:0] CLS_STY = 4'd5;
    localparam logic [3:0] CLS_ADC = 4'd6;
    localparam logic [3:0] CLS_SBC = 4'd7;
    localparam logic [3:0] CLS_AND = 4'd8;
    localparam logic [3:0] CLS_ORA = 4'd9;
    localparam logic [3:0] CLS_EOR = 4'd10;
    localparam logic [3:0] CLS_CMP = 4'd11;
    localparam logic [3:0] CLS_BIT = 4'd12;
    localparam logic [3:0] CLS_INC = 4'd13;
    localparam logic [3:0] CLS_DEC = 4'd14;
    localparam logic [3:0] CLS_ASL = 4'd15;

    // Addressing modes
    localparam logic [2:0] AM_IMP = 3'd0;
    localparam logic [2:0] AM_IMM = 3'd1;
    localparam logic [2:0] AM_ZP  = 3'd2;
    localparam logic [2:0] AM_ZPX = 3'd3;
    localparam logic [2:0] AM_ZPY = 3'd4;
    localparam logic [2:0] AM_IZX = 3'd5;
    localparam logic [2:0] AM_IZY = 3'd6;
    localparam logic [2:0] AM_ABS = 3'd7;

    // Flag bit positions
    localparam logic [2:0] FLAG_C = 3'd0;       // Carry
    localparam logic [2:0] FLAG_Z = 3'd1;       // Zero
    localparam logic [2:0] FLAG_I = 3'd2;       // Interrupt disable
    localparam logic [2:0] FLAG_D = 3'd3;       // Decimal mode
    localparam logic [2:0] FLAG_V = 3'd6;       // Overflow
    localparam logic [2:0] FLAG_N = 3'd7;       // Negative

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic         c_is_branch;
    logic         c_is_jump;
    logic [A-1:0] c_branch_target;
    logic [A-1:0] c_jump_target;
    logic         c_branch_n;                   // N flag branch
    logic         c_branch_v;                   // V flag branch
    logic         c_branch_c;                   // C flag branch
    logic         c_branch_z;                   // Z flag branch
    logic         w_unused;                     // Sink for unused inputs / opcode bits

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Sink unused inputs / opcode bits to silence UNUSED lint (no functional effect)
    assign w_unused = &{1'b0, i_opcode[4:0], i_instr_class, i_addr_mode};

    // Detect branch vs. jump vs. other instructions
    assign c_is_branch = i_is_branch;
    assign c_is_jump   = i_is_jump;

    // Branch target calculation: PC (at next instruction) + signed offset
    // Note: offset is in i_op_lo (second byte of branch instruction), sign-extended
    // The PC passed in is already incremented to the next instruction after the branch
    assign c_branch_target = {A{1'b0}} + i_pc + {{(A-D){i_op_lo[D-1]}}, i_op_lo};

    // Jump target: absolute address from operands or indirect target bytes
    assign c_jump_target = i_is_indirect_jump ? {i_ind_hi, i_ind_lo} : {i_op_hi, i_op_lo};

    // Evaluate branch conditions using continuous assignments only
    // 6502 branch instructions encode condition in opcode bits [7:6] and [5]
    // Opcodes: 10=BPL, 30=BMI, 50=BVC, 70=BVS, 90=BCC, B0=BCS, D0=BNE, F0=BEQ
    // Condition selected by bits [7:6] (flag choice) and bit [5] (polarity)
    // Extract individual flag values with polarity (bit 5 of opcode = invert)
    assign c_branch_n = i_opcode[5] ? i_p[FLAG_N] : ~i_p[FLAG_N];   // BPL/BMI
    assign c_branch_v = i_opcode[5] ? i_p[FLAG_V] : ~i_p[FLAG_V];   // BVC/BVS
    assign c_branch_c = i_opcode[5] ? i_p[FLAG_C] : ~i_p[FLAG_C];   // BCC/BCS
    assign c_branch_z = i_opcode[5] ? i_p[FLAG_Z] : ~i_p[FLAG_Z];   // BNE/BEQ

    // Mux the appropriate condition based on opcode bits [7:6]
    assign o_is_branch_taken = (i_opcode[7:6] == 2'b00) ? c_branch_n :
                               (i_opcode[7:6] == 2'b01) ? c_branch_v :
                               (i_opcode[7:6] == 2'b10) ? c_branch_c :
                               c_branch_z;

    // Output selection
    always_comb begin : OUTPUT_SELECTION
        o_target_pc = c_jump_target;
        o_is_jump   = c_is_jump;

        if (c_is_branch && o_is_branch_taken)
            o_target_pc = c_branch_target;
    end : OUTPUT_SELECTION

endmodule : mos_6502_branch_resolver
`default_nettype wire
