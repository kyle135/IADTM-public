//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_decoder.sv
//  Module:      mos_6502_decoder
//  Description:
//      Complete 6502 opcode decoder covering all 256 instructions. Emits ALU
//      operation, addressing mode, instruction class, cycle requirements,
//      and all per-opcode decoded instruction flags.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_decoder
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8,                    // Opcode width in bits
    parameter bit     UNDOC = 1'b0              // 1: decode the NMOS unofficial opcodes (o_undoc)
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_opcode,              // Instruction opcode
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]   o_alu_op,              // ALU operation selector
    output logic [2:0]   o_addr_mode,           // Addressing mode (0-7)
    output logic [3:0]   o_instr_class,         // Instruction class (opcode family)
    output logic [2:0]   o_reg_dest,            // Destination register (A/X/Y/SP/P)
    output logic         o_is_write,            // Memory write cycle needed
    output logic         o_is_rmw,              // Read-modify-write cycle needed
    output logic         o_is_branch,           // Branch instruction
    output logic         o_is_jump,             // Jump/JSR instruction
    output logic         o_is_indirect_jump,    // JMP ($xxxx) instruction
    // Per-opcode decoded instruction flags
    output logic         o_is_pha,              // PHA push A to stack
    output logic         o_is_pla,              // PLA pull A from stack
    output logic         o_is_php,              // PHP push P to stack
    output logic         o_is_plp,              // PLP pull P from stack
    output logic         o_is_tax,              // TAX transfer A to X
    output logic         o_is_txa,              // TXA transfer X to A
    output logic         o_is_tay,              // TAY transfer A to Y
    output logic         o_is_tya,              // TYA transfer Y to A
    output logic         o_is_tsx,              // TSX transfer SP to X
    output logic         o_is_txs,              // TXS transfer X to SP
    output logic         o_is_inx,              // INX increment X
    output logic         o_is_iny,              // INY increment Y
    output logic         o_is_dex,              // DEX decrement X
    output logic         o_is_dey,              // DEY decrement Y
    output logic         o_is_jsr,              // JSR jump to subroutine
    output logic         o_is_rts,              // RTS return from subroutine
    output logic         o_is_brk,              // BRK software interrupt
    output logic         o_is_rti,              // RTI return from interrupt
    output logic         o_abs_x_mode,          // Absolute,X addressing
    output logic         o_abs_y_mode,          // Absolute,Y addressing
    output logic         o_izx_mode,            // Indexed Indirect (IZX) addressing
    output logic         o_izy_mode,            // Indirect Indexed (IZY) addressing
    output logic         o_is_clc,              // CLC clear carry
    output logic         o_is_sec,              // SEC set carry
    output logic         o_is_clv,              // CLV clear overflow
    output logic         o_is_cli,              // CLI clear interrupt disable
    output logic         o_is_sei,              // SEI set interrupt disable
    output logic         o_is_cld,              // CLD clear decimal
    output logic         o_is_sed,              // SED set decimal
    output logic         o_is_status_ctl,       // any flag control instruction
    output logic         o_is_sta,              // STA store accumulator
    output logic         o_is_stx,              // STX store X register
    output logic         o_is_sty,              // STY store Y register
    output logic [4:0]   o_undoc                // Unofficial opcode behaviour (0: none; UNDOC only)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Instruction classes
    localparam logic [3:0] CLS_LDA = 4'd0;     // Load A
    localparam logic [3:0] CLS_LDX = 4'd1;     // Load X
    localparam logic [3:0] CLS_LDY = 4'd2;     // Load Y
    localparam logic [3:0] CLS_STA = 4'd3;     // Store A
    localparam logic [3:0] CLS_STX = 4'd4;     // Store X
    localparam logic [3:0] CLS_STY = 4'd5;     // Store Y
    localparam logic [3:0] CLS_ADC = 4'd6;     // Add with Carry
    localparam logic [3:0] CLS_SBC = 4'd7;     // Subtract with Carry
    localparam logic [3:0] CLS_AND = 4'd8;     // Bitwise AND
    localparam logic [3:0] CLS_ORA = 4'd9;     // Bitwise OR
    localparam logic [3:0] CLS_EOR = 4'd10;    // Exclusive OR
    localparam logic [3:0] CLS_CMP = 4'd11;    // Compare
    localparam logic [3:0] CLS_BIT = 4'd12;    // Bit Test
    localparam logic [3:0] CLS_INC = 4'd13;    // Increment
    localparam logic [3:0] CLS_DEC = 4'd14;    // Decrement
    localparam logic [3:0] CLS_ASL = 4'd15;    // Arithmetic Shift Left

    // Addressing modes
    localparam logic [2:0] AM_IMP = 3'd0;      // Implied
    localparam logic [2:0] AM_IMM = 3'd1;      // Immediate
    localparam logic [2:0] AM_ZP  = 3'd2;      // Zero Page
    localparam logic [2:0] AM_ZPX = 3'd3;      // Zero Page, X
    localparam logic [2:0] AM_ZPY = 3'd4;      // Zero Page, Y
    localparam logic [2:0] AM_IZX = 3'd5;      // Indirect, X (Indexed Indirect)
    localparam logic [2:0] AM_IZY = 3'd6;      // Indirect, Y (Indirect Indexed)
    localparam logic [2:0] AM_ABS = 3'd7;      // Absolute

    // Register destination codes
    localparam logic [2:0] REG_A  = 3'd0;      // Accumulator
    localparam logic [2:0] REG_X  = 3'd1;      // X register
    localparam logic [2:0] REG_Y  = 3'd2;      // Y register
    localparam logic [2:0] REG_SP = 3'd3;      // Stack Pointer
    localparam logic [2:0] REG_P  = 3'd4;      // Processor Status
    localparam logic [2:0] REG_PC = 3'd5;      // Program Counter
    localparam logic [2:0] REG_NONE = 3'd7;    // No register

    // ALU operations
    localparam logic [3:0] ALU_A    = 4'h0;    // Pass A
    localparam logic [3:0] ALU_ADD  = 4'h1;    // Add
    localparam logic [3:0] ALU_SUB  = 4'h2;    // Subtract
    localparam logic [3:0] ALU_AND  = 4'h3;    // AND
    localparam logic [3:0] ALU_OR   = 4'h4;    // OR
    localparam logic [3:0] ALU_XOR  = 4'h5;    // XOR
    localparam logic [3:0] ALU_B    = 4'h6;    // Pass B
    localparam logic [3:0] ALU_CMP  = 4'h7;    // Compare
    localparam logic [3:0] ALU_ASL  = 4'h8;    // Shift Left
    localparam logic [3:0] ALU_LSR  = 4'h9;    // Shift Right
    localparam logic [3:0] ALU_ROL  = 4'hA;    // Rotate Left
    localparam logic [3:0] ALU_ROR  = 4'hB;    // Rotate Right
    localparam logic [3:0] ALU_INC  = 4'hC;    // Increment
    localparam logic [3:0] ALU_DEC  = 4'hD;    // Decrement
    localparam logic [3:0] ALU_BIT  = 4'hE;    // Bit Test
    localparam logic [3:0] ALU_NOP  = 4'hF;    // No Operation

    // Unofficial opcode behaviours (o_undoc). The other outputs describe the nearest
    // official instruction (an RMW shift/INC/DEC, an LDA-like load, an STA-like store);
    // mos_6502 applies the rest: the RMW combos' second operation in the write cycle,
    // LAX/LXA/LAS's extra register writes, the stored value of SAX/SHA/SHX/SHY/TAS, and
    // the result and flags of ANC/ALR/ARR/AXS/XAA/LXA/LAS.
    localparam logic [4:0] U_NONE = 5'd0;
    localparam logic [4:0] U_NOP  = 5'd1;      // NOP that reads its operand (no register or flag change)
    localparam logic [4:0] U_SLO  = 5'd2;      // ASL mem, then ORA
    localparam logic [4:0] U_RLA  = 5'd3;      // ROL mem, then AND
    localparam logic [4:0] U_SRE  = 5'd4;      // LSR mem, then EOR
    localparam logic [4:0] U_RRA  = 5'd5;      // ROR mem, then ADC
    localparam logic [4:0] U_DCP  = 5'd6;      // DEC mem, then CMP
    localparam logic [4:0] U_ISB  = 5'd7;      // INC mem, then SBC
    localparam logic [4:0] U_LAX  = 5'd8;      // load A and X
    localparam logic [4:0] U_SAX  = 5'd9;      // store A & X
    localparam logic [4:0] U_ANC  = 5'd10;     // A = A & #; C = N
    localparam logic [4:0] U_ALR  = 5'd11;     // A = (A & #) >> 1
    localparam logic [4:0] U_ARR  = 5'd12;     // A = (A & #) ror 1; C = b6, V = b6 ^ b5
    localparam logic [4:0] U_AXS  = 5'd13;     // X = (A & X) - #; C as CMP
    localparam logic [4:0] U_XAA  = 5'd14;     // A = (A | $EE) & X & # (unstable)
    localparam logic [4:0] U_LXA  = 5'd15;     // A = X = (A | $EE) & # (unstable)
    localparam logic [4:0] U_LAS  = 5'd16;     // A = X = S = mem & S
    localparam logic [4:0] U_SHA  = 5'd17;     // store A & X & (H + 1)
    localparam logic [4:0] U_SHX  = 5'd18;     // store X & (H + 1)
    localparam logic [4:0] U_SHY  = 5'd19;     // store Y & (H + 1)
    localparam logic [4:0] U_TAS  = 5'd20;     // S = A & X; store S & (H + 1)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : OPCODE_DECODE
        o_alu_op     = ALU_NOP;
        o_addr_mode  = AM_IMP;
        o_instr_class = 4'h0;
        o_reg_dest   = REG_NONE;
        o_is_write   = 1'b0;
        o_is_rmw     = 1'b0;
        o_is_branch  = 1'b0;
        o_is_jump    = 1'b0;
        o_is_indirect_jump = 1'b0;
        o_undoc      = U_NONE;

        case (i_opcode)
            // ===== LDA — Load Accumulator =====
            8'hA9: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end
            8'hA5: begin o_alu_op = ALU_B; o_addr_mode = AM_ZP;  o_instr_class = CLS_LDA; o_reg_dest = REG_A; end
            8'hB5: begin o_alu_op = ALU_B; o_addr_mode = AM_ZPX; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end
            8'hAD: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end
            8'hBD: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end // +X
            8'hB9: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end // +Y
            8'hA1: begin o_alu_op = ALU_B; o_addr_mode = AM_IZX; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end
            8'hB1: begin o_alu_op = ALU_B; o_addr_mode = AM_IZY; o_instr_class = CLS_LDA; o_reg_dest = REG_A; end

            // ===== LDX — Load X =====
            8'hA2: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_instr_class = CLS_LDX; o_reg_dest = REG_X; end
            8'hA6: begin o_alu_op = ALU_B; o_addr_mode = AM_ZP;  o_instr_class = CLS_LDX; o_reg_dest = REG_X; end
            8'hB6: begin o_alu_op = ALU_B; o_addr_mode = AM_ZPY; o_instr_class = CLS_LDX; o_reg_dest = REG_X; end
            8'hAE: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDX; o_reg_dest = REG_X; end
            8'hBE: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDX; o_reg_dest = REG_X; end // +Y

            // ===== LDY — Load Y =====
            8'hA0: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_instr_class = CLS_LDY; o_reg_dest = REG_Y; end
            8'hA4: begin o_alu_op = ALU_B; o_addr_mode = AM_ZP;  o_instr_class = CLS_LDY; o_reg_dest = REG_Y; end
            8'hB4: begin o_alu_op = ALU_B; o_addr_mode = AM_ZPX; o_instr_class = CLS_LDY; o_reg_dest = REG_Y; end
            8'hAC: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDY; o_reg_dest = REG_Y; end
            8'hBC: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDY; o_reg_dest = REG_Y; end // +X

            // ===== STA — Store Accumulator =====
            8'h85: begin o_addr_mode = AM_ZP;  o_instr_class = CLS_STA; o_is_write = 1'b1; end
            8'h95: begin o_addr_mode = AM_ZPX; o_instr_class = CLS_STA; o_is_write = 1'b1; end
            8'h8D: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; end
            8'h9D: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; end // +X
            8'h99: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; end // +Y
            8'h81: begin o_addr_mode = AM_IZX; o_instr_class = CLS_STA; o_is_write = 1'b1; end
            8'h91: begin o_addr_mode = AM_IZY; o_instr_class = CLS_STA; o_is_write = 1'b1; end

            // ===== STX — Store X =====
            8'h86: begin o_addr_mode = AM_ZP;  o_instr_class = CLS_STX; o_is_write = 1'b1; end
            8'h96: begin o_addr_mode = AM_ZPY; o_instr_class = CLS_STX; o_is_write = 1'b1; end
            8'h8E: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STX; o_is_write = 1'b1; end

            // ===== STY — Store Y =====
            8'h84: begin o_addr_mode = AM_ZP;  o_instr_class = CLS_STY; o_is_write = 1'b1; end
            8'h94: begin o_addr_mode = AM_ZPX; o_instr_class = CLS_STY; o_is_write = 1'b1; end
            8'h8C: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STY; o_is_write = 1'b1; end

            // ===== ADC — Add with Carry =====
            8'h69: begin o_alu_op = ALU_ADD; o_addr_mode = AM_IMM; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end
            8'h65: begin o_alu_op = ALU_ADD; o_addr_mode = AM_ZP;  o_instr_class = CLS_ADC; o_reg_dest = REG_A; end
            8'h75: begin o_alu_op = ALU_ADD; o_addr_mode = AM_ZPX; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end
            8'h6D: begin o_alu_op = ALU_ADD; o_addr_mode = AM_ABS; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end
            8'h7D: begin o_alu_op = ALU_ADD; o_addr_mode = AM_ABS; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end // +X
            8'h79: begin o_alu_op = ALU_ADD; o_addr_mode = AM_ABS; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end // +Y
            8'h61: begin o_alu_op = ALU_ADD; o_addr_mode = AM_IZX; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end
            8'h71: begin o_alu_op = ALU_ADD; o_addr_mode = AM_IZY; o_instr_class = CLS_ADC; o_reg_dest = REG_A; end

            // ===== SBC — Subtract with Carry =====
            8'hE9: begin o_alu_op = ALU_SUB; o_addr_mode = AM_IMM; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end
            8'hE5: begin o_alu_op = ALU_SUB; o_addr_mode = AM_ZP;  o_instr_class = CLS_SBC; o_reg_dest = REG_A; end
            8'hF5: begin o_alu_op = ALU_SUB; o_addr_mode = AM_ZPX; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end
            8'hED: begin o_alu_op = ALU_SUB; o_addr_mode = AM_ABS; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end
            8'hFD: begin o_alu_op = ALU_SUB; o_addr_mode = AM_ABS; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end // +X
            8'hF9: begin o_alu_op = ALU_SUB; o_addr_mode = AM_ABS; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end // +Y
            8'hE1: begin o_alu_op = ALU_SUB; o_addr_mode = AM_IZX; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end
            8'hF1: begin o_alu_op = ALU_SUB; o_addr_mode = AM_IZY; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end

            // ===== AND — Bitwise AND =====
            8'h29: begin o_alu_op = ALU_AND; o_addr_mode = AM_IMM; o_instr_class = CLS_AND; o_reg_dest = REG_A; end
            8'h25: begin o_alu_op = ALU_AND; o_addr_mode = AM_ZP;  o_instr_class = CLS_AND; o_reg_dest = REG_A; end
            8'h35: begin o_alu_op = ALU_AND; o_addr_mode = AM_ZPX; o_instr_class = CLS_AND; o_reg_dest = REG_A; end
            8'h2D: begin o_alu_op = ALU_AND; o_addr_mode = AM_ABS; o_instr_class = CLS_AND; o_reg_dest = REG_A; end
            8'h3D: begin o_alu_op = ALU_AND; o_addr_mode = AM_ABS; o_instr_class = CLS_AND; o_reg_dest = REG_A; end // +X
            8'h39: begin o_alu_op = ALU_AND; o_addr_mode = AM_ABS; o_instr_class = CLS_AND; o_reg_dest = REG_A; end // +Y
            8'h21: begin o_alu_op = ALU_AND; o_addr_mode = AM_IZX; o_instr_class = CLS_AND; o_reg_dest = REG_A; end
            8'h31: begin o_alu_op = ALU_AND; o_addr_mode = AM_IZY; o_instr_class = CLS_AND; o_reg_dest = REG_A; end

            // ===== ORA — Bitwise OR =====
            8'h09: begin o_alu_op = ALU_OR; o_addr_mode = AM_IMM; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end
            8'h05: begin o_alu_op = ALU_OR; o_addr_mode = AM_ZP;  o_instr_class = CLS_ORA; o_reg_dest = REG_A; end
            8'h15: begin o_alu_op = ALU_OR; o_addr_mode = AM_ZPX; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end
            8'h0D: begin o_alu_op = ALU_OR; o_addr_mode = AM_ABS; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end
            8'h1D: begin o_alu_op = ALU_OR; o_addr_mode = AM_ABS; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end // +X
            8'h19: begin o_alu_op = ALU_OR; o_addr_mode = AM_ABS; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end // +Y
            8'h01: begin o_alu_op = ALU_OR; o_addr_mode = AM_IZX; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end
            8'h11: begin o_alu_op = ALU_OR; o_addr_mode = AM_IZY; o_instr_class = CLS_ORA; o_reg_dest = REG_A; end

            // ===== EOR — Exclusive OR =====
            8'h49: begin o_alu_op = ALU_XOR; o_addr_mode = AM_IMM; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end
            8'h45: begin o_alu_op = ALU_XOR; o_addr_mode = AM_ZP;  o_instr_class = CLS_EOR; o_reg_dest = REG_A; end
            8'h55: begin o_alu_op = ALU_XOR; o_addr_mode = AM_ZPX; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end
            8'h4D: begin o_alu_op = ALU_XOR; o_addr_mode = AM_ABS; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end
            8'h5D: begin o_alu_op = ALU_XOR; o_addr_mode = AM_ABS; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end // +X
            8'h59: begin o_alu_op = ALU_XOR; o_addr_mode = AM_ABS; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end // +Y
            8'h41: begin o_alu_op = ALU_XOR; o_addr_mode = AM_IZX; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end
            8'h51: begin o_alu_op = ALU_XOR; o_addr_mode = AM_IZY; o_instr_class = CLS_EOR; o_reg_dest = REG_A; end

            // ===== CMP — Compare Accumulator =====
            8'hC9: begin o_alu_op = ALU_CMP; o_addr_mode = AM_IMM; o_instr_class = CLS_CMP; end
            8'hC5: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ZP;  o_instr_class = CLS_CMP; end
            8'hD5: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ZPX; o_instr_class = CLS_CMP; end
            8'hCD: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ABS; o_instr_class = CLS_CMP; end
            8'hDD: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ABS; o_instr_class = CLS_CMP; end // +X
            8'hD9: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ABS; o_instr_class = CLS_CMP; end // +Y
            8'hC1: begin o_alu_op = ALU_CMP; o_addr_mode = AM_IZX; o_instr_class = CLS_CMP; end
            8'hD1: begin o_alu_op = ALU_CMP; o_addr_mode = AM_IZY; o_instr_class = CLS_CMP; end

            // ===== CPX — Compare X Register =====
            8'hE0: begin o_alu_op = ALU_CMP; o_addr_mode = AM_IMM; o_instr_class = CLS_CMP; o_reg_dest = REG_X; end
            8'hE4: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ZP;  o_instr_class = CLS_CMP; o_reg_dest = REG_X; end
            8'hEC: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ABS; o_instr_class = CLS_CMP; o_reg_dest = REG_X; end

            // ===== CPY — Compare Y Register =====
            8'hC0: begin o_alu_op = ALU_CMP; o_addr_mode = AM_IMM; o_instr_class = CLS_CMP; o_reg_dest = REG_Y; end
            8'hC4: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ZP;  o_instr_class = CLS_CMP; o_reg_dest = REG_Y; end
            8'hCC: begin o_alu_op = ALU_CMP; o_addr_mode = AM_ABS; o_instr_class = CLS_CMP; o_reg_dest = REG_Y; end

            // ===== BIT — Bit Test =====
            8'h24: begin o_alu_op = ALU_BIT; o_addr_mode = AM_ZP;  o_instr_class = CLS_BIT; end
            8'h2C: begin o_alu_op = ALU_BIT; o_addr_mode = AM_ABS; o_instr_class = CLS_BIT; end

            // ===== ASL — Arithmetic Shift Left =====
            8'h0A: begin o_alu_op = ALU_ASL; o_addr_mode = AM_IMP; o_instr_class = CLS_ASL; o_reg_dest = REG_A; end
            8'h06: begin o_alu_op = ALU_ASL; o_addr_mode = AM_ZP;  o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h16: begin o_alu_op = ALU_ASL; o_addr_mode = AM_ZPX; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h0E: begin o_alu_op = ALU_ASL; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h1E: begin o_alu_op = ALU_ASL; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end

            // ===== LSR — Logical Shift Right =====
            8'h4A: begin o_alu_op = ALU_LSR; o_addr_mode = AM_IMP; o_instr_class = CLS_ASL; o_reg_dest = REG_A; end
            8'h46: begin o_alu_op = ALU_LSR; o_addr_mode = AM_ZP;  o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h56: begin o_alu_op = ALU_LSR; o_addr_mode = AM_ZPX; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h4E: begin o_alu_op = ALU_LSR; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h5E: begin o_alu_op = ALU_LSR; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end

            // ===== ROL — Rotate Left =====
            8'h2A: begin o_alu_op = ALU_ROL; o_addr_mode = AM_IMP; o_instr_class = CLS_ASL; o_reg_dest = REG_A; end
            8'h26: begin o_alu_op = ALU_ROL; o_addr_mode = AM_ZP;  o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h36: begin o_alu_op = ALU_ROL; o_addr_mode = AM_ZPX; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h2E: begin o_alu_op = ALU_ROL; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h3E: begin o_alu_op = ALU_ROL; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end

            // ===== ROR — Rotate Right =====
            8'h6A: begin o_alu_op = ALU_ROR; o_addr_mode = AM_IMP; o_instr_class = CLS_ASL; o_reg_dest = REG_A; end
            8'h66: begin o_alu_op = ALU_ROR; o_addr_mode = AM_ZP;  o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h76: begin o_alu_op = ALU_ROR; o_addr_mode = AM_ZPX; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h6E: begin o_alu_op = ALU_ROR; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end
            8'h7E: begin o_alu_op = ALU_ROR; o_addr_mode = AM_ABS; o_instr_class = CLS_ASL; o_is_rmw = 1'b1; end

            // ===== INC — Increment Memory =====
            8'hE6: begin o_alu_op = ALU_INC; o_addr_mode = AM_ZP;  o_instr_class = CLS_INC; o_is_rmw = 1'b1; end
            8'hF6: begin o_alu_op = ALU_INC; o_addr_mode = AM_ZPX; o_instr_class = CLS_INC; o_is_rmw = 1'b1; end
            8'hEE: begin o_alu_op = ALU_INC; o_addr_mode = AM_ABS; o_instr_class = CLS_INC; o_is_rmw = 1'b1; end
            8'hFE: begin o_alu_op = ALU_INC; o_addr_mode = AM_ABS; o_instr_class = CLS_INC; o_is_rmw = 1'b1; end

            // ===== DEC — Decrement Memory =====
            8'hC6: begin o_alu_op = ALU_DEC; o_addr_mode = AM_ZP;  o_instr_class = CLS_DEC; o_is_rmw = 1'b1; end
            8'hD6: begin o_alu_op = ALU_DEC; o_addr_mode = AM_ZPX; o_instr_class = CLS_DEC; o_is_rmw = 1'b1; end
            8'hCE: begin o_alu_op = ALU_DEC; o_addr_mode = AM_ABS; o_instr_class = CLS_DEC; o_is_rmw = 1'b1; end
            8'hDE: begin o_alu_op = ALU_DEC; o_addr_mode = AM_ABS; o_instr_class = CLS_DEC; o_is_rmw = 1'b1; end

            // ===== NOP — No Operation =====
            8'hEA: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end

            // ===== Processor Status Control =====
            8'h18: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // CLC
            8'h38: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // SEC
            8'h58: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // CLI
            8'h78: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // SEI
            8'hB8: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // CLV
            8'hD8: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // CLD
            8'hF8: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // SED

            // ===== Stack Push/Pull (P register) =====
            8'h08: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // PHP
            8'h28: begin o_alu_op = ALU_NOP; o_addr_mode = AM_IMP; end // PLP

            // ===== Register Transfers =====
            8'hAA: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_X; end // TAX
            8'h8A: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_A; end // TXA
            8'hA8: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_Y; end // TAY
            8'h98: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_A; end // TYA
            8'hBA: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_X; end // TSX
            8'h9A: begin o_alu_op = ALU_A;   o_addr_mode = AM_IMP; o_reg_dest = REG_SP; end // TXS

            // ===== Register Increment/Decrement =====
            8'hE8: begin o_alu_op = ALU_INC; o_addr_mode = AM_IMP; o_reg_dest = REG_X; end // INX
            8'hC8: begin o_alu_op = ALU_INC; o_addr_mode = AM_IMP; o_reg_dest = REG_Y; end // INY
            8'hCA: begin o_alu_op = ALU_DEC; o_addr_mode = AM_IMP; o_reg_dest = REG_X; end // DEX
            8'h88: begin o_alu_op = ALU_DEC; o_addr_mode = AM_IMP; o_reg_dest = REG_Y; end // DEY

            // ===== Branch Instructions =====
            8'h10: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BPL
            8'h30: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BMI
            8'h50: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BVC
            8'h70: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BVS
            8'h90: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BCC
            8'hB0: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BCS
            8'hD0: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BNE
            8'hF0: begin o_is_branch = 1'b1; o_addr_mode = AM_IMM; end // BEQ

            // ===== Jump Instructions =====
            8'h4C: begin o_is_jump = 1'b1; o_addr_mode = AM_ABS; end     // JMP absolute
            8'h6C: begin o_is_jump = 1'b1; o_is_indirect_jump = 1'b1; o_addr_mode = AM_ABS; end // JMP indirect

            // ===== Jump to Subroutine =====
            8'h20: begin o_is_jump = 1'b1; o_addr_mode = AM_ABS; end     // JSR

            default: begin
                o_alu_op = ALU_NOP;
                o_addr_mode = AM_IMP;
            end
        endcase

        // NMOS unofficial opcodes (none of them overlaps an official one). The 12 JAM
        // opcodes ($02, $12, ... $F2) stay 1-byte NOPs.
        if (UNDOC) begin
            case (i_opcode)
                8'h1A, 8'h3A, 8'h5A, 8'h7A, 8'hDA, 8'hFA:
                    begin o_addr_mode = AM_IMP; o_undoc = U_NOP; end
                8'h80, 8'h82, 8'h89, 8'hC2, 8'hE2:
                    begin o_addr_mode = AM_IMM; o_undoc = U_NOP; end
                8'h04, 8'h44, 8'h64:
                    begin o_addr_mode = AM_ZP;  o_undoc = U_NOP; end
                8'h14, 8'h34, 8'h54, 8'h74, 8'hD4, 8'hF4:
                    begin o_addr_mode = AM_ZPX; o_undoc = U_NOP; end
                8'h0C, 8'h1C, 8'h3C, 8'h5C, 8'h7C, 8'hDC, 8'hFC:   // abs, abs,X
                    begin o_addr_mode = AM_ABS; o_undoc = U_NOP; end
                8'hEB: begin o_alu_op = ALU_SUB; o_addr_mode = AM_IMM; o_instr_class = CLS_SBC; o_reg_dest = REG_A; end

                // RMW combos: x7 zp, x7+$10 zp,X, xF abs, xF+$10 abs,X, xB+$10 abs,Y,
                // x3 (zp,X), x3+$10 (zp),Y.
                8'h07, 8'h17, 8'h0F, 8'h1F, 8'h1B, 8'h03, 8'h13,
                8'h27, 8'h37, 8'h2F, 8'h3F, 8'h3B, 8'h23, 8'h33,
                8'h47, 8'h57, 8'h4F, 8'h5F, 8'h5B, 8'h43, 8'h53,
                8'h67, 8'h77, 8'h6F, 8'h7F, 8'h7B, 8'h63, 8'h73,
                8'hC7, 8'hD7, 8'hCF, 8'hDF, 8'hDB, 8'hC3, 8'hD3,
                8'hE7, 8'hF7, 8'hEF, 8'hFF, 8'hFB, 8'hE3, 8'hF3: begin
                    o_is_rmw = 1'b1;
                    case (i_opcode[7:5])
                        3'd0: begin o_alu_op = ALU_ASL; o_instr_class = CLS_ASL; o_undoc = U_SLO; end
                        3'd1: begin o_alu_op = ALU_ROL; o_instr_class = CLS_ASL; o_undoc = U_RLA; end
                        3'd2: begin o_alu_op = ALU_LSR; o_instr_class = CLS_ASL; o_undoc = U_SRE; end
                        3'd3: begin o_alu_op = ALU_ROR; o_instr_class = CLS_ASL; o_undoc = U_RRA; end
                        3'd6: begin o_alu_op = ALU_DEC; o_instr_class = CLS_DEC; o_undoc = U_DCP; end
                        default: begin o_alu_op = ALU_INC; o_instr_class = CLS_INC; o_undoc = U_ISB; end
                    endcase
                    case (i_opcode[4:0])
                        5'h07:   o_addr_mode = AM_ZP;
                        5'h17:   o_addr_mode = AM_ZPX;
                        5'h03:   o_addr_mode = AM_IZX;
                        5'h13:   o_addr_mode = AM_IZY;
                        default: o_addr_mode = AM_ABS;       // xF, x+$10 F, x+$10 B
                    endcase
                end

                8'hA7: begin o_alu_op = ALU_B; o_addr_mode = AM_ZP;  o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end
                8'hB7: begin o_alu_op = ALU_B; o_addr_mode = AM_ZPY; o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end
                8'hAF: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end
                8'hBF: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end // +Y
                8'hA3: begin o_alu_op = ALU_B; o_addr_mode = AM_IZX; o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end
                8'hB3: begin o_alu_op = ALU_B; o_addr_mode = AM_IZY; o_instr_class = CLS_LDA; o_reg_dest = REG_A; o_undoc = U_LAX; end

                8'h87: begin o_addr_mode = AM_ZP;  o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SAX; end
                8'h97: begin o_addr_mode = AM_ZPY; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SAX; end
                8'h8F: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SAX; end
                8'h83: begin o_addr_mode = AM_IZX; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SAX; end

                8'h0B, 8'h2B: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_A; o_undoc = U_ANC; end
                8'h4B: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_A; o_undoc = U_ALR; end
                8'h6B: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_A; o_undoc = U_ARR; end
                8'hCB: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_X; o_undoc = U_AXS; end
                8'h8B: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_A; o_undoc = U_XAA; end
                8'hAB: begin o_alu_op = ALU_B; o_addr_mode = AM_IMM; o_reg_dest = REG_A; o_undoc = U_LXA; end
                8'hBB: begin o_alu_op = ALU_B; o_addr_mode = AM_ABS; o_reg_dest = REG_A; o_undoc = U_LAS; end // +Y

                8'h93: begin o_addr_mode = AM_IZY; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SHA; end
                8'h9F: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SHA; end // +Y
                8'h9E: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SHX; end // +Y
                8'h9C: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_SHY; end // +X
                8'h9B: begin o_addr_mode = AM_ABS; o_instr_class = CLS_STA; o_is_write = 1'b1; o_undoc = U_TAS; end // +Y
                default: begin end
            endcase
        end
    end : OPCODE_DECODE

    //-----------------------------------------------------------------------------------
    // Per-opcode flag assigns
    //-----------------------------------------------------------------------------------
    assign o_is_pha        = (i_opcode == 8'h48);
    assign o_is_pla        = (i_opcode == 8'h68);
    assign o_is_php        = (i_opcode == 8'h08);
    assign o_is_plp        = (i_opcode == 8'h28);
    assign o_is_tax        = (i_opcode == 8'hAA);
    assign o_is_txa        = (i_opcode == 8'h8A);
    assign o_is_tay        = (i_opcode == 8'hA8);
    assign o_is_tya        = (i_opcode == 8'h98);
    assign o_is_tsx        = (i_opcode == 8'hBA);
    assign o_is_txs        = (i_opcode == 8'h9A);
    assign o_is_inx        = (i_opcode == 8'hE8);
    assign o_is_iny        = (i_opcode == 8'hC8);
    assign o_is_dex        = (i_opcode == 8'hCA);
    assign o_is_dey        = (i_opcode == 8'h88);
    assign o_is_jsr        = (i_opcode == 8'h20);
    assign o_is_rts        = (i_opcode == 8'h60);
    assign o_is_brk        = (i_opcode == 8'h00);
    assign o_is_rti        = (i_opcode == 8'h40);
    assign o_abs_x_mode    = (i_opcode == 8'h1D) || (i_opcode == 8'h1E) ||
                             (i_opcode == 8'h3D) || (i_opcode == 8'h3E) ||
                             (i_opcode == 8'h5D) || (i_opcode == 8'h5E) ||
                             (i_opcode == 8'h7D) || (i_opcode == 8'h7E) ||
                             (i_opcode == 8'h9D) ||
                             (i_opcode == 8'hBC) || (i_opcode == 8'hBD) ||
                             (i_opcode == 8'hDD) || (i_opcode == 8'hDE) ||
                             (i_opcode == 8'hFD) || (i_opcode == 8'hFE) ||
                             (UNDOC && ((i_opcode == 8'h1C) || (i_opcode == 8'h3C) || (i_opcode == 8'h5C) ||
                                        (i_opcode == 8'h7C) || (i_opcode == 8'hDC) || (i_opcode == 8'hFC) ||
                                        (i_opcode == 8'h1F) || (i_opcode == 8'h3F) || (i_opcode == 8'h5F) ||
                                        (i_opcode == 8'h7F) || (i_opcode == 8'hDF) || (i_opcode == 8'hFF) ||
                                        (i_opcode == 8'h9C)));
    assign o_abs_y_mode    = (i_opcode == 8'h19) || (i_opcode == 8'h39) || (i_opcode == 8'h59) ||
                             (i_opcode == 8'h79) || (i_opcode == 8'h99) || (i_opcode == 8'hB9) ||
                             (i_opcode == 8'hBE) || (i_opcode == 8'hD9) || (i_opcode == 8'hF9) ||
                             (UNDOC && ((i_opcode == 8'h1B) || (i_opcode == 8'h3B) || (i_opcode == 8'h5B) ||
                                        (i_opcode == 8'h7B) || (i_opcode == 8'hDB) || (i_opcode == 8'hFB) ||
                                        (i_opcode == 8'hBF) || (i_opcode == 8'hBB) || (i_opcode == 8'h9F) ||
                                        (i_opcode == 8'h9E) || (i_opcode == 8'h9B)));
    assign o_izx_mode      = (i_opcode == 8'h01) || (i_opcode == 8'h21) || (i_opcode == 8'h41) ||
                             (i_opcode == 8'h61) || (i_opcode == 8'h81) || (i_opcode == 8'hA1) ||
                             (i_opcode == 8'hC1) || (i_opcode == 8'hE1) ||
                             (UNDOC && ((i_opcode == 8'h03) || (i_opcode == 8'h23) || (i_opcode == 8'h43) ||
                                        (i_opcode == 8'h63) || (i_opcode == 8'hC3) || (i_opcode == 8'hE3) ||
                                        (i_opcode == 8'hA3) || (i_opcode == 8'h83)));
    assign o_izy_mode      = (i_opcode == 8'h11) || (i_opcode == 8'h31) || (i_opcode == 8'h51) ||
                             (i_opcode == 8'h71) || (i_opcode == 8'h91) || (i_opcode == 8'hB1) ||
                             (i_opcode == 8'hD1) || (i_opcode == 8'hF1) ||
                             (UNDOC && ((i_opcode == 8'h13) || (i_opcode == 8'h33) || (i_opcode == 8'h53) ||
                                        (i_opcode == 8'h73) || (i_opcode == 8'hD3) || (i_opcode == 8'hF3) ||
                                        (i_opcode == 8'hB3) || (i_opcode == 8'h93)));
    assign o_is_clc        = (i_opcode == 8'h18);
    assign o_is_sec        = (i_opcode == 8'h38);
    assign o_is_clv        = (i_opcode == 8'hB8);
    assign o_is_cli        = (i_opcode == 8'h58);
    assign o_is_sei        = (i_opcode == 8'h78);
    assign o_is_cld        = (i_opcode == 8'hD8);
    assign o_is_sed        = (i_opcode == 8'hF8);
    assign o_is_status_ctl = o_is_clc || o_is_sec || o_is_clv || o_is_cli ||
                             o_is_sei || o_is_cld || o_is_sed;

    // Store instruction detection
    assign o_is_sta = (o_instr_class == CLS_STA);
    assign o_is_stx = (o_instr_class == CLS_STX);
    assign o_is_sty = (o_instr_class == CLS_STY);

endmodule : mos_6502_decoder
`default_nettype wire
