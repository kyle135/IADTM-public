//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_decoder.sv
//  Module:      ricoh_5a22_decoder
//  Description:
//      Gate 2 combinational opcode decoder for the 65C816 core. All 256 opcodes
//      are defined (the 65C816 has no illegal encodings). Emits mnemonic ID,
//      addressing mode, operand-width select, operand byte counts, and the
//      cycle-shape flags a control FSM needs (memory read/write/RMW, branch,
//      jump, call, return, trap, push, pull, direct-page use). Decode only: no
//      execution behind it.
//
//      i_acc8 / i_idx8 are the *effective* 8-bit flags (E | P.M and E | P.X); they
//      only affect o_len for AM_IMM_M / AM_IMM_X immediates.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_decoder
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]   i_opcode,              // Instruction opcode
    input  wire          i_acc8,                // Effective accumulator width is 8 bits
    input  wire          i_idx8,                // Effective index width is 8 bits
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [6:0]   o_mnemonic,            // Mnemonic ID (MN_*)
    output logic [4:0]   o_addr_mode,           // Addressing mode (AM_*)
    output logic [2:0]   o_width_sel,           // Operand width select (W_*)
    output logic [1:0]   o_op_bytes,            // Operand bytes assuming 8-bit immediates
    output logic [2:0]   o_len,                 // Total instruction length in bytes (1-4)
    output logic         o_mem_read,            // Reads data operand through the EA
    output logic         o_mem_write,           // Writes data operand through the EA
    output logic         o_rmw,                 // Read-modify-write memory operand
    output logic         o_branch,              // Relative branch (BRA/BRL/Bcc)
    output logic         o_jump,                // JMP / JML
    output logic         o_call,                // JSR / JSL
    output logic         o_return,              // RTS / RTL / RTI
    output logic         o_trap,                // BRK / COP
    output logic         o_push,                // Data push (PHx / PEA / PEI / PER)
    output logic         o_pull,                // Data pull (PLx)
    output logic         o_uses_dp              // EA uses direct page (+1 cycle when D[7:0] != 0)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
`include "ricoh_5a22_defs.svh"

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [6:0] c_mn;                           // Decoded mnemonic
    logic [4:0] c_am;                           // Decoded addressing mode
    logic [2:0] c_width;                        // Decoded operand width select
    logic [1:0] c_op_bytes;                     // Decoded operand byte count
    logic       w_is_mem;                       // Mode accesses data memory
    logic       w_is_store;                     // STA/STX/STY/STZ
    logic       w_is_rmw_mn;                    // Shift/inc/dec/test-bit mnemonics
    logic       w_is_flow;                      // JMP/JML/JSR/JSL (pointer fetches are not data reads)
    logic       w_is_bm;                        // Block move

    //-----------------------------------------------------------------------------------
    // Combinational logic: opcode matrix
    //-----------------------------------------------------------------------------------
    always_comb begin : OPCODE_TABLE
        c_mn = MN_NOP;
        c_am = AM_IMP;
        case (i_opcode)
            8'h00: {c_mn, c_am} = {MN_BRK, AM_IMM_8};
            8'h01: {c_mn, c_am} = {MN_ORA, AM_DPIX};
            8'h02: {c_mn, c_am} = {MN_COP, AM_IMM_8};
            8'h03: {c_mn, c_am} = {MN_ORA, AM_SR};
            8'h04: {c_mn, c_am} = {MN_TSB, AM_DP};
            8'h05: {c_mn, c_am} = {MN_ORA, AM_DP};
            8'h06: {c_mn, c_am} = {MN_ASL, AM_DP};
            8'h07: {c_mn, c_am} = {MN_ORA, AM_DPIL};
            8'h08: {c_mn, c_am} = {MN_PHP, AM_STK};
            8'h09: {c_mn, c_am} = {MN_ORA, AM_IMM_M};
            8'h0A: {c_mn, c_am} = {MN_ASL, AM_ACC};
            8'h0B: {c_mn, c_am} = {MN_PHD, AM_STK};
            8'h0C: {c_mn, c_am} = {MN_TSB, AM_ABS};
            8'h0D: {c_mn, c_am} = {MN_ORA, AM_ABS};
            8'h0E: {c_mn, c_am} = {MN_ASL, AM_ABS};
            8'h0F: {c_mn, c_am} = {MN_ORA, AM_ABSL};

            8'h10: {c_mn, c_am} = {MN_BPL, AM_REL};
            8'h11: {c_mn, c_am} = {MN_ORA, AM_DPIY};
            8'h12: {c_mn, c_am} = {MN_ORA, AM_DPI};
            8'h13: {c_mn, c_am} = {MN_ORA, AM_SRIY};
            8'h14: {c_mn, c_am} = {MN_TRB, AM_DP};
            8'h15: {c_mn, c_am} = {MN_ORA, AM_DPX};
            8'h16: {c_mn, c_am} = {MN_ASL, AM_DPX};
            8'h17: {c_mn, c_am} = {MN_ORA, AM_DPILY};
            8'h18: {c_mn, c_am} = {MN_CLC, AM_IMP};
            8'h19: {c_mn, c_am} = {MN_ORA, AM_ABSY};
            8'h1A: {c_mn, c_am} = {MN_INC, AM_ACC};
            8'h1B: {c_mn, c_am} = {MN_TCS, AM_IMP};
            8'h1C: {c_mn, c_am} = {MN_TRB, AM_ABS};
            8'h1D: {c_mn, c_am} = {MN_ORA, AM_ABSX};
            8'h1E: {c_mn, c_am} = {MN_ASL, AM_ABSX};
            8'h1F: {c_mn, c_am} = {MN_ORA, AM_ABSLX};

            8'h20: {c_mn, c_am} = {MN_JSR, AM_ABS};
            8'h21: {c_mn, c_am} = {MN_AND, AM_DPIX};
            8'h22: {c_mn, c_am} = {MN_JSL, AM_ABSL};
            8'h23: {c_mn, c_am} = {MN_AND, AM_SR};
            8'h24: {c_mn, c_am} = {MN_BIT, AM_DP};
            8'h25: {c_mn, c_am} = {MN_AND, AM_DP};
            8'h26: {c_mn, c_am} = {MN_ROL, AM_DP};
            8'h27: {c_mn, c_am} = {MN_AND, AM_DPIL};
            8'h28: {c_mn, c_am} = {MN_PLP, AM_STK};
            8'h29: {c_mn, c_am} = {MN_AND, AM_IMM_M};
            8'h2A: {c_mn, c_am} = {MN_ROL, AM_ACC};
            8'h2B: {c_mn, c_am} = {MN_PLD, AM_STK};
            8'h2C: {c_mn, c_am} = {MN_BIT, AM_ABS};
            8'h2D: {c_mn, c_am} = {MN_AND, AM_ABS};
            8'h2E: {c_mn, c_am} = {MN_ROL, AM_ABS};
            8'h2F: {c_mn, c_am} = {MN_AND, AM_ABSL};

            8'h30: {c_mn, c_am} = {MN_BMI, AM_REL};
            8'h31: {c_mn, c_am} = {MN_AND, AM_DPIY};
            8'h32: {c_mn, c_am} = {MN_AND, AM_DPI};
            8'h33: {c_mn, c_am} = {MN_AND, AM_SRIY};
            8'h34: {c_mn, c_am} = {MN_BIT, AM_DPX};
            8'h35: {c_mn, c_am} = {MN_AND, AM_DPX};
            8'h36: {c_mn, c_am} = {MN_ROL, AM_DPX};
            8'h37: {c_mn, c_am} = {MN_AND, AM_DPILY};
            8'h38: {c_mn, c_am} = {MN_SEC, AM_IMP};
            8'h39: {c_mn, c_am} = {MN_AND, AM_ABSY};
            8'h3A: {c_mn, c_am} = {MN_DEC, AM_ACC};
            8'h3B: {c_mn, c_am} = {MN_TSC, AM_IMP};
            8'h3C: {c_mn, c_am} = {MN_BIT, AM_ABSX};
            8'h3D: {c_mn, c_am} = {MN_AND, AM_ABSX};
            8'h3E: {c_mn, c_am} = {MN_ROL, AM_ABSX};
            8'h3F: {c_mn, c_am} = {MN_AND, AM_ABSLX};

            8'h40: {c_mn, c_am} = {MN_RTI, AM_STK};
            8'h41: {c_mn, c_am} = {MN_EOR, AM_DPIX};
            8'h42: {c_mn, c_am} = {MN_WDM, AM_IMM_8};
            8'h43: {c_mn, c_am} = {MN_EOR, AM_SR};
            8'h44: {c_mn, c_am} = {MN_MVP, AM_BM};
            8'h45: {c_mn, c_am} = {MN_EOR, AM_DP};
            8'h46: {c_mn, c_am} = {MN_LSR, AM_DP};
            8'h47: {c_mn, c_am} = {MN_EOR, AM_DPIL};
            8'h48: {c_mn, c_am} = {MN_PHA, AM_STK};
            8'h49: {c_mn, c_am} = {MN_EOR, AM_IMM_M};
            8'h4A: {c_mn, c_am} = {MN_LSR, AM_ACC};
            8'h4B: {c_mn, c_am} = {MN_PHK, AM_STK};
            8'h4C: {c_mn, c_am} = {MN_JMP, AM_ABS};
            8'h4D: {c_mn, c_am} = {MN_EOR, AM_ABS};
            8'h4E: {c_mn, c_am} = {MN_LSR, AM_ABS};
            8'h4F: {c_mn, c_am} = {MN_EOR, AM_ABSL};

            8'h50: {c_mn, c_am} = {MN_BVC, AM_REL};
            8'h51: {c_mn, c_am} = {MN_EOR, AM_DPIY};
            8'h52: {c_mn, c_am} = {MN_EOR, AM_DPI};
            8'h53: {c_mn, c_am} = {MN_EOR, AM_SRIY};
            8'h54: {c_mn, c_am} = {MN_MVN, AM_BM};
            8'h55: {c_mn, c_am} = {MN_EOR, AM_DPX};
            8'h56: {c_mn, c_am} = {MN_LSR, AM_DPX};
            8'h57: {c_mn, c_am} = {MN_EOR, AM_DPILY};
            8'h58: {c_mn, c_am} = {MN_CLI, AM_IMP};
            8'h59: {c_mn, c_am} = {MN_EOR, AM_ABSY};
            8'h5A: {c_mn, c_am} = {MN_PHY, AM_STK};
            8'h5B: {c_mn, c_am} = {MN_TCD, AM_IMP};
            8'h5C: {c_mn, c_am} = {MN_JML, AM_ABSL};
            8'h5D: {c_mn, c_am} = {MN_EOR, AM_ABSX};
            8'h5E: {c_mn, c_am} = {MN_LSR, AM_ABSX};
            8'h5F: {c_mn, c_am} = {MN_EOR, AM_ABSLX};

            8'h60: {c_mn, c_am} = {MN_RTS, AM_STK};
            8'h61: {c_mn, c_am} = {MN_ADC, AM_DPIX};
            8'h62: {c_mn, c_am} = {MN_PER, AM_STK_RELL};
            8'h63: {c_mn, c_am} = {MN_ADC, AM_SR};
            8'h64: {c_mn, c_am} = {MN_STZ, AM_DP};
            8'h65: {c_mn, c_am} = {MN_ADC, AM_DP};
            8'h66: {c_mn, c_am} = {MN_ROR, AM_DP};
            8'h67: {c_mn, c_am} = {MN_ADC, AM_DPIL};
            8'h68: {c_mn, c_am} = {MN_PLA, AM_STK};
            8'h69: {c_mn, c_am} = {MN_ADC, AM_IMM_M};
            8'h6A: {c_mn, c_am} = {MN_ROR, AM_ACC};
            8'h6B: {c_mn, c_am} = {MN_RTL, AM_STK};
            8'h6C: {c_mn, c_am} = {MN_JMP, AM_ABSI};
            8'h6D: {c_mn, c_am} = {MN_ADC, AM_ABS};
            8'h6E: {c_mn, c_am} = {MN_ROR, AM_ABS};
            8'h6F: {c_mn, c_am} = {MN_ADC, AM_ABSL};

            8'h70: {c_mn, c_am} = {MN_BVS, AM_REL};
            8'h71: {c_mn, c_am} = {MN_ADC, AM_DPIY};
            8'h72: {c_mn, c_am} = {MN_ADC, AM_DPI};
            8'h73: {c_mn, c_am} = {MN_ADC, AM_SRIY};
            8'h74: {c_mn, c_am} = {MN_STZ, AM_DPX};
            8'h75: {c_mn, c_am} = {MN_ADC, AM_DPX};
            8'h76: {c_mn, c_am} = {MN_ROR, AM_DPX};
            8'h77: {c_mn, c_am} = {MN_ADC, AM_DPILY};
            8'h78: {c_mn, c_am} = {MN_SEI, AM_IMP};
            8'h79: {c_mn, c_am} = {MN_ADC, AM_ABSY};
            8'h7A: {c_mn, c_am} = {MN_PLY, AM_STK};
            8'h7B: {c_mn, c_am} = {MN_TDC, AM_IMP};
            8'h7C: {c_mn, c_am} = {MN_JMP, AM_ABSIX};
            8'h7D: {c_mn, c_am} = {MN_ADC, AM_ABSX};
            8'h7E: {c_mn, c_am} = {MN_ROR, AM_ABSX};
            8'h7F: {c_mn, c_am} = {MN_ADC, AM_ABSLX};

            8'h80: {c_mn, c_am} = {MN_BRA, AM_REL};
            8'h81: {c_mn, c_am} = {MN_STA, AM_DPIX};
            8'h82: {c_mn, c_am} = {MN_BRL, AM_RELL};
            8'h83: {c_mn, c_am} = {MN_STA, AM_SR};
            8'h84: {c_mn, c_am} = {MN_STY, AM_DP};
            8'h85: {c_mn, c_am} = {MN_STA, AM_DP};
            8'h86: {c_mn, c_am} = {MN_STX, AM_DP};
            8'h87: {c_mn, c_am} = {MN_STA, AM_DPIL};
            8'h88: {c_mn, c_am} = {MN_DEY, AM_IMP};
            8'h89: {c_mn, c_am} = {MN_BIT, AM_IMM_M};
            8'h8A: {c_mn, c_am} = {MN_TXA, AM_IMP};
            8'h8B: {c_mn, c_am} = {MN_PHB, AM_STK};
            8'h8C: {c_mn, c_am} = {MN_STY, AM_ABS};
            8'h8D: {c_mn, c_am} = {MN_STA, AM_ABS};
            8'h8E: {c_mn, c_am} = {MN_STX, AM_ABS};
            8'h8F: {c_mn, c_am} = {MN_STA, AM_ABSL};

            8'h90: {c_mn, c_am} = {MN_BCC, AM_REL};
            8'h91: {c_mn, c_am} = {MN_STA, AM_DPIY};
            8'h92: {c_mn, c_am} = {MN_STA, AM_DPI};
            8'h93: {c_mn, c_am} = {MN_STA, AM_SRIY};
            8'h94: {c_mn, c_am} = {MN_STY, AM_DPX};
            8'h95: {c_mn, c_am} = {MN_STA, AM_DPX};
            8'h96: {c_mn, c_am} = {MN_STX, AM_DPY};
            8'h97: {c_mn, c_am} = {MN_STA, AM_DPILY};
            8'h98: {c_mn, c_am} = {MN_TYA, AM_IMP};
            8'h99: {c_mn, c_am} = {MN_STA, AM_ABSY};
            8'h9A: {c_mn, c_am} = {MN_TXS, AM_IMP};
            8'h9B: {c_mn, c_am} = {MN_TXY, AM_IMP};
            8'h9C: {c_mn, c_am} = {MN_STZ, AM_ABS};
            8'h9D: {c_mn, c_am} = {MN_STA, AM_ABSX};
            8'h9E: {c_mn, c_am} = {MN_STZ, AM_ABSX};
            8'h9F: {c_mn, c_am} = {MN_STA, AM_ABSLX};

            8'hA0: {c_mn, c_am} = {MN_LDY, AM_IMM_X};
            8'hA1: {c_mn, c_am} = {MN_LDA, AM_DPIX};
            8'hA2: {c_mn, c_am} = {MN_LDX, AM_IMM_X};
            8'hA3: {c_mn, c_am} = {MN_LDA, AM_SR};
            8'hA4: {c_mn, c_am} = {MN_LDY, AM_DP};
            8'hA5: {c_mn, c_am} = {MN_LDA, AM_DP};
            8'hA6: {c_mn, c_am} = {MN_LDX, AM_DP};
            8'hA7: {c_mn, c_am} = {MN_LDA, AM_DPIL};
            8'hA8: {c_mn, c_am} = {MN_TAY, AM_IMP};
            8'hA9: {c_mn, c_am} = {MN_LDA, AM_IMM_M};
            8'hAA: {c_mn, c_am} = {MN_TAX, AM_IMP};
            8'hAB: {c_mn, c_am} = {MN_PLB, AM_STK};
            8'hAC: {c_mn, c_am} = {MN_LDY, AM_ABS};
            8'hAD: {c_mn, c_am} = {MN_LDA, AM_ABS};
            8'hAE: {c_mn, c_am} = {MN_LDX, AM_ABS};
            8'hAF: {c_mn, c_am} = {MN_LDA, AM_ABSL};

            8'hB0: {c_mn, c_am} = {MN_BCS, AM_REL};
            8'hB1: {c_mn, c_am} = {MN_LDA, AM_DPIY};
            8'hB2: {c_mn, c_am} = {MN_LDA, AM_DPI};
            8'hB3: {c_mn, c_am} = {MN_LDA, AM_SRIY};
            8'hB4: {c_mn, c_am} = {MN_LDY, AM_DPX};
            8'hB5: {c_mn, c_am} = {MN_LDA, AM_DPX};
            8'hB6: {c_mn, c_am} = {MN_LDX, AM_DPY};
            8'hB7: {c_mn, c_am} = {MN_LDA, AM_DPILY};
            8'hB8: {c_mn, c_am} = {MN_CLV, AM_IMP};
            8'hB9: {c_mn, c_am} = {MN_LDA, AM_ABSY};
            8'hBA: {c_mn, c_am} = {MN_TSX, AM_IMP};
            8'hBB: {c_mn, c_am} = {MN_TYX, AM_IMP};
            8'hBC: {c_mn, c_am} = {MN_LDY, AM_ABSX};
            8'hBD: {c_mn, c_am} = {MN_LDA, AM_ABSX};
            8'hBE: {c_mn, c_am} = {MN_LDX, AM_ABSY};
            8'hBF: {c_mn, c_am} = {MN_LDA, AM_ABSLX};

            8'hC0: {c_mn, c_am} = {MN_CPY, AM_IMM_X};
            8'hC1: {c_mn, c_am} = {MN_CMP, AM_DPIX};
            8'hC2: {c_mn, c_am} = {MN_REP, AM_IMM_8};
            8'hC3: {c_mn, c_am} = {MN_CMP, AM_SR};
            8'hC4: {c_mn, c_am} = {MN_CPY, AM_DP};
            8'hC5: {c_mn, c_am} = {MN_CMP, AM_DP};
            8'hC6: {c_mn, c_am} = {MN_DEC, AM_DP};
            8'hC7: {c_mn, c_am} = {MN_CMP, AM_DPIL};
            8'hC8: {c_mn, c_am} = {MN_INY, AM_IMP};
            8'hC9: {c_mn, c_am} = {MN_CMP, AM_IMM_M};
            8'hCA: {c_mn, c_am} = {MN_DEX, AM_IMP};
            8'hCB: {c_mn, c_am} = {MN_WAI, AM_IMP};
            8'hCC: {c_mn, c_am} = {MN_CPY, AM_ABS};
            8'hCD: {c_mn, c_am} = {MN_CMP, AM_ABS};
            8'hCE: {c_mn, c_am} = {MN_DEC, AM_ABS};
            8'hCF: {c_mn, c_am} = {MN_CMP, AM_ABSL};

            8'hD0: {c_mn, c_am} = {MN_BNE, AM_REL};
            8'hD1: {c_mn, c_am} = {MN_CMP, AM_DPIY};
            8'hD2: {c_mn, c_am} = {MN_CMP, AM_DPI};
            8'hD3: {c_mn, c_am} = {MN_CMP, AM_SRIY};
            8'hD4: {c_mn, c_am} = {MN_PEI, AM_STK_DPI};
            8'hD5: {c_mn, c_am} = {MN_CMP, AM_DPX};
            8'hD6: {c_mn, c_am} = {MN_DEC, AM_DPX};
            8'hD7: {c_mn, c_am} = {MN_CMP, AM_DPILY};
            8'hD8: {c_mn, c_am} = {MN_CLD, AM_IMP};
            8'hD9: {c_mn, c_am} = {MN_CMP, AM_ABSY};
            8'hDA: {c_mn, c_am} = {MN_PHX, AM_STK};
            8'hDB: {c_mn, c_am} = {MN_STP, AM_IMP};
            8'hDC: {c_mn, c_am} = {MN_JML, AM_ABSIL};
            8'hDD: {c_mn, c_am} = {MN_CMP, AM_ABSX};
            8'hDE: {c_mn, c_am} = {MN_DEC, AM_ABSX};
            8'hDF: {c_mn, c_am} = {MN_CMP, AM_ABSLX};

            8'hE0: {c_mn, c_am} = {MN_CPX, AM_IMM_X};
            8'hE1: {c_mn, c_am} = {MN_SBC, AM_DPIX};
            8'hE2: {c_mn, c_am} = {MN_SEP, AM_IMM_8};
            8'hE3: {c_mn, c_am} = {MN_SBC, AM_SR};
            8'hE4: {c_mn, c_am} = {MN_CPX, AM_DP};
            8'hE5: {c_mn, c_am} = {MN_SBC, AM_DP};
            8'hE6: {c_mn, c_am} = {MN_INC, AM_DP};
            8'hE7: {c_mn, c_am} = {MN_SBC, AM_DPIL};
            8'hE8: {c_mn, c_am} = {MN_INX, AM_IMP};
            8'hE9: {c_mn, c_am} = {MN_SBC, AM_IMM_M};
            8'hEA: {c_mn, c_am} = {MN_NOP, AM_IMP};
            8'hEB: {c_mn, c_am} = {MN_XBA, AM_IMP};
            8'hEC: {c_mn, c_am} = {MN_CPX, AM_ABS};
            8'hED: {c_mn, c_am} = {MN_SBC, AM_ABS};
            8'hEE: {c_mn, c_am} = {MN_INC, AM_ABS};
            8'hEF: {c_mn, c_am} = {MN_SBC, AM_ABSL};

            8'hF0: {c_mn, c_am} = {MN_BEQ, AM_REL};
            8'hF1: {c_mn, c_am} = {MN_SBC, AM_DPIY};
            8'hF2: {c_mn, c_am} = {MN_SBC, AM_DPI};
            8'hF3: {c_mn, c_am} = {MN_SBC, AM_SRIY};
            8'hF4: {c_mn, c_am} = {MN_PEA, AM_STK_ABS};
            8'hF5: {c_mn, c_am} = {MN_SBC, AM_DPX};
            8'hF6: {c_mn, c_am} = {MN_INC, AM_DPX};
            8'hF7: {c_mn, c_am} = {MN_SBC, AM_DPILY};
            8'hF8: {c_mn, c_am} = {MN_SED, AM_IMP};
            8'hF9: {c_mn, c_am} = {MN_SBC, AM_ABSY};
            8'hFA: {c_mn, c_am} = {MN_PLX, AM_STK};
            8'hFB: {c_mn, c_am} = {MN_XCE, AM_IMP};
            8'hFC: {c_mn, c_am} = {MN_JSR, AM_ABSIX};
            8'hFD: {c_mn, c_am} = {MN_SBC, AM_ABSX};
            8'hFE: {c_mn, c_am} = {MN_INC, AM_ABSX};
            8'hFF: {c_mn, c_am} = {MN_SBC, AM_ABSLX};
        endcase
    end : OPCODE_TABLE

    //-----------------------------------------------------------------------------------
    // Combinational logic: operand width
    //-----------------------------------------------------------------------------------
    always_comb begin : WIDTH_SELECT
        case (c_mn)
            MN_ADC, MN_AND, MN_ASL, MN_BIT, MN_CMP, MN_DEC, MN_EOR, MN_INC, MN_LDA,
            MN_LSR, MN_ORA, MN_PHA, MN_PLA, MN_ROL, MN_ROR, MN_SBC, MN_STA, MN_STZ,
            MN_TRB, MN_TSB, MN_TXA, MN_TYA:
                c_width = W_M;
            MN_CPX, MN_CPY, MN_DEX, MN_DEY, MN_INX, MN_INY, MN_LDX, MN_LDY, MN_PHX,
            MN_PHY, MN_PLX, MN_PLY, MN_STX, MN_STY, MN_TAX, MN_TAY, MN_TSX, MN_TXS,
            MN_TXY, MN_TYX:
                c_width = W_X;
            MN_PEA, MN_PEI, MN_PER, MN_PHD, MN_PLD, MN_TCD, MN_TCS, MN_TDC, MN_TSC:
                c_width = W_16;
            MN_PHB, MN_PHK, MN_PHP, MN_PLB, MN_PLP, MN_REP, MN_SEP, MN_XBA:
                c_width = W_8;
            default:
                c_width = W_NONE;
        endcase
    end : WIDTH_SELECT

    //-----------------------------------------------------------------------------------
    // Combinational logic: operand byte count
    //-----------------------------------------------------------------------------------
    always_comb begin : OPERAND_BYTES
        case (c_am)
            AM_IMP, AM_ACC, AM_STK:
                c_op_bytes = 2'd0;
            AM_IMM_M, AM_IMM_X, AM_IMM_8, AM_REL, AM_STK_DPI, AM_DP, AM_DPX, AM_DPY,
            AM_DPI, AM_DPIX, AM_DPIY, AM_DPIL, AM_DPILY, AM_SR, AM_SRIY:
                c_op_bytes = 2'd1;
            AM_RELL, AM_STK_ABS, AM_STK_RELL, AM_ABSI, AM_ABSIX, AM_ABSIL, AM_BM,
            AM_ABS, AM_ABSX, AM_ABSY:
                c_op_bytes = 2'd2;
            AM_ABSL, AM_ABSLX:
                c_op_bytes = 2'd3;
            default:
                c_op_bytes = 2'd0;
        endcase
    end : OPERAND_BYTES

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: cycle-shape flags
    //-----------------------------------------------------------------------------------
    assign w_is_mem    = c_am[4];
    assign w_is_bm     = (c_am == AM_BM);
    assign w_is_store  = (c_mn == MN_STA) || (c_mn == MN_STX) || (c_mn == MN_STY) || (c_mn == MN_STZ);
    assign w_is_rmw_mn = (c_mn == MN_ASL) || (c_mn == MN_DEC) || (c_mn == MN_INC) || (c_mn == MN_LSR)
                      || (c_mn == MN_ROL) || (c_mn == MN_ROR) || (c_mn == MN_TRB) || (c_mn == MN_TSB);
    assign w_is_flow   = (c_mn == MN_JMP) || (c_mn == MN_JML) || (c_mn == MN_JSR) || (c_mn == MN_JSL);

    assign o_mnemonic  = c_mn;
    assign o_addr_mode = c_am;
    assign o_width_sel = c_width;
    assign o_op_bytes  = c_op_bytes;

    assign o_len = 3'd1 + {1'b0, c_op_bytes}
                 + {2'b00, (c_am == AM_IMM_M) && !i_acc8}
                 + {2'b00, (c_am == AM_IMM_X) && !i_idx8};

    assign o_mem_read  = (w_is_mem && !w_is_flow && !w_is_store) || w_is_bm;
    assign o_mem_write = (w_is_mem && !w_is_flow && (w_is_store || w_is_rmw_mn)) || w_is_bm;
    assign o_rmw       = w_is_mem && w_is_rmw_mn;
    assign o_branch    = (c_mn == MN_BRA) || (c_mn == MN_BRL) || (c_mn == MN_BCC) || (c_mn == MN_BCS)
                      || (c_mn == MN_BEQ) || (c_mn == MN_BMI) || (c_mn == MN_BNE) || (c_mn == MN_BPL)
                      || (c_mn == MN_BVC) || (c_mn == MN_BVS);
    assign o_jump      = (c_mn == MN_JMP) || (c_mn == MN_JML);
    assign o_call      = (c_mn == MN_JSR) || (c_mn == MN_JSL);
    assign o_return    = (c_mn == MN_RTI) || (c_mn == MN_RTL) || (c_mn == MN_RTS);
    assign o_trap      = (c_mn == MN_BRK) || (c_mn == MN_COP);
    assign o_push      = (c_mn == MN_PEA) || (c_mn == MN_PEI) || (c_mn == MN_PER) || (c_mn == MN_PHA)
                      || (c_mn == MN_PHB) || (c_mn == MN_PHD) || (c_mn == MN_PHK) || (c_mn == MN_PHP)
                      || (c_mn == MN_PHX) || (c_mn == MN_PHY);
    assign o_pull      = (c_mn == MN_PLA) || (c_mn == MN_PLB) || (c_mn == MN_PLD) || (c_mn == MN_PLP)
                      || (c_mn == MN_PLX) || (c_mn == MN_PLY);
    assign o_uses_dp   = (c_am[4:3] == 2'b10) || (c_am == AM_STK_DPI);

endmodule : ricoh_5a22_decoder
`default_nettype wire
