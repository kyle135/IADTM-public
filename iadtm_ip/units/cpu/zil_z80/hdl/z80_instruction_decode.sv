//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_instruction_decode.sv
//  Module:      z80_instruction_decode
//  Description:
//      Phase-1 instruction decode for the Z80 scaffold. This module classifies
//      a starter opcode subset and returns execution class, operand fetch needs,
//      and decode-next-state control.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_instruction_decode (
    input  wire [7:0] i_opcode,
    input  wire [7:0] i_prefix,
    output logic [7:0] o_exec,       // Execution class
    output logic [2:0] o_dst_sel,
    output logic [2:0] o_src_sel,
    output logic [1:0] o_op_bytes,
    output logic [4:0] o_next_state,
    output logic [1:0] o_rrpair_sel  // 16-bit register pair selector
);

    logic w_is_prefix_opcode;

    // After CB or ED the byte is an opcode whatever its value (CB CB is SET 1,E).
    assign w_is_prefix_opcode = ((i_opcode == 8'hDD) || (i_opcode == 8'hFD) ||
                                 (i_opcode == 8'hED) || (i_opcode == 8'hCB)) &&
                                (i_prefix != 8'hCB) && (i_prefix != 8'hED);

    always @* begin
        o_exec = X_NOP;
        o_op_bytes = 2'd0;
        o_dst_sel = i_opcode[5:3];
        o_src_sel = i_opcode[2:0];
        o_next_state = S_EXEC;
        o_rrpair_sel = i_opcode[5:4];  // Default for 16-bit ops

        // Prefix bytes chain until non-prefix opcode arrives.
        if (w_is_prefix_opcode) begin
            o_next_state = S_PREFIX;
        end else if (i_opcode == 8'h00) begin
            o_exec = X_NOP;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h76) begin
            o_exec = X_HALT;
        end else if (i_opcode == 8'h2A) begin
            o_exec = X_LD_HL_MEM_NN;
            o_rrpair_sel = RRPAIR_HL;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode[7:6] == 2'b01) && (i_opcode != 8'h76) &&
                     (i_opcode[5:3] != 3'd6) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_LD_R_R;
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h3E) || (i_opcode == 8'h06) || (i_opcode == 8'h0E) ||
                     (i_opcode == 8'h16) || (i_opcode == 8'h1E) || (i_opcode == 8'h26) ||
                     (i_opcode == 8'h2E)) begin
            o_exec = X_LD_R_IMM8;
            o_op_bytes = 2'd1;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode >= 8'h80) && (i_opcode <= 8'h87) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_ADD_A_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h86) begin
            o_exec = X_ADD_A_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'h90) && (i_opcode <= 8'h97) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_SUB_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h96) begin
            o_exec = X_SUB_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'hA0) && (i_opcode <= 8'hA7) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_AND_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hA6) begin
            o_exec = X_AND_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'hA8) && (i_opcode <= 8'hAF) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_XOR_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hAE) begin
            o_exec = X_XOR_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'hB0) &&             // OR R (B0-B7, excluding B6) - Logical OR with Accumulator and Register
                     (i_opcode <= 8'hB7) && 
                     (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_OR_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hB6) begin           // OR (HL) (B6) - Logical OR with Accumulator and Memory at Address in HL
            o_exec = X_OR_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'hB8) &&             // CP R (B8-BF, excluding BE) - Compare Register with Accumulator
                     (i_opcode <= 8'hBF) &&             // and CP (HL) (BE) - Compare Memory at Address in HL with Accumulator
                     (i_opcode[2:0] != 3'd6)) begin     // CP R (B8-BF, excluding BE) - Compare Register with Accumulator
            o_exec = X_CP_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hBE) begin
            o_exec = X_CP_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode == 8'h04) ||             // INC, B (04) - Increment Register B
                     (i_opcode == 8'h0C) ||             // INC C (0C) - Increment Register C
                     (i_opcode == 8'h14) ||             // INC D (14) - Increment Register D
                     (i_opcode == 8'h1C) ||             // INC E (1C) - Increment Register E
                     (i_opcode == 8'h24) ||             // INC H (24) - Increment Register H
                     (i_opcode == 8'h2C) ||             // INC L (2C) - Increment Register L
                     (i_opcode == 8'h3C)) begin         // INC A (3C) - Increment Register A
            o_exec = X_INC_R;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h34) begin           // INC (HL) (34) - Increment Memory at Address in HL
            o_exec = X_INC_MEM_HL;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode == 8'h05) ||             // DEC, B (05) - Decrement Register B
                     (i_opcode == 8'h0D) ||             // DEC C (0D) - Decrement Register C
                     (i_opcode == 8'h15) ||             // DEC D (15) - Decrement Register D
                     (i_opcode == 8'h1D) ||             // DEC E (1D) - Decrement Register E
                     (i_opcode == 8'h25) ||             // DEC H (25) - Decrement Register H
                     (i_opcode == 8'h2D) ||             // DEC L (2D) - Decrement Register L
                     (i_opcode == 8'h3D)) begin         // DEC A (3D) - Decrement Register A
            o_exec = X_DEC_R;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h35) begin
            o_exec = X_DEC_MEM_HL;
            o_next_state = S_MEM_RD;
        end else if (i_opcode == 8'hC3) begin       // JP (C3) - Jump Unconditional
            o_exec = X_JP;                          // 
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hE9) begin       // JP (E9) - Jump to address in HL
            o_exec = X_JP_HL;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h18) begin       // JR (18) - Jump Relative
            o_exec = X_JR;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h10) begin       // DJNZ (10) - Decrement B and Jump if Not Zero
            o_exec = X_DJNZ;
            o_op_bytes = 2'd1;
            o_src_sel = REG_B;
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode == 8'h20) ||         // JR NZ (20) - Jump Non-Zero
                     (i_opcode == 8'h28) ||         // JR Z (28) - Jump Zero
                     (i_opcode == 8'h30) ||         // JR NC (30) - Jump No Carry
                     (i_opcode == 8'h38)) begin     // JR C (38) - Jump Carry
            o_exec = X_JR_CC;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode == 8'hC2) ||         // JP NZ (C2) - Jump Non-Zero
                     (i_opcode == 8'hCA) ||         // JP Z (CA) - Jump Zero
                     (i_opcode == 8'hD2) ||         // JP NC (D2) - Jump No Carry
                     (i_opcode == 8'hDA) ||         // JP C (DA) - Jump Carry
                     (i_opcode == 8'hE2) ||         // JP PO (E2) - Jump Parity Odd
                     (i_opcode == 8'hEA) ||         // JP PE (EA) - Jump Parity Even
                     (i_opcode == 8'hF2) ||         // JP P (F2) - Jump Positive
                     (i_opcode == 8'hFA)) begin     // JP M (FA) - Jump Minus
            o_exec = X_JP_CC;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hC6) begin       // ADD A, n (C6) - Add Immediate to Accumulator
            o_exec = X_ADD_A_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hD3) begin       // OUT (n), A (D3) - Output accumulator to immediate port
            o_exec = X_OUT;
            o_src_sel = REG_A;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hD6) begin       // SUB A, n (D6) - Subtract Immediate from Accumulator
            o_exec = X_SUB_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hE6) begin       // AND A, n (E6) - AND Immediate with Accumulator
            o_exec = X_AND_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hEE) begin       // XOR A, n (EE) - XOR Immediate with Accumulator
            o_exec = X_XOR_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hF6) begin       // OR A, n (F6) - OR Immediate with Accumulator
            o_exec = X_OR_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hFE) begin
            o_exec = X_CP_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h36) begin
            o_exec = X_LD_MEM_HL_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h3A) begin
            o_exec = X_LD_A_MEM_NN;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h32) begin
            o_exec = X_LD_MEM_NN_A;
            o_src_sel = REG_A;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'h22) begin
            // LD (nn), HL - reuse X_LD_MEM_NN_A exec class, distinguished by rrpair=HL
            o_exec = X_LD_MEM_NN_A;
            o_rrpair_sel = RRPAIR_HL;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if ((i_opcode == 8'h46) || (i_opcode == 8'h4E) ||
                     (i_opcode == 8'h56) || (i_opcode == 8'h5E) ||
                     (i_opcode == 8'h66) || (i_opcode == 8'h6E) ||
                     (i_opcode == 8'h7E)) begin
            o_exec = X_LD_R_MEM_HL;
            o_dst_sel = i_opcode[5:3];
            o_next_state = S_MEM_RD;
        end else if (((i_opcode >= 8'h70) && (i_opcode <= 8'h75)) || (i_opcode == 8'h77)) begin
            o_exec = X_LD_MEM_HL_A;
            o_src_sel = i_opcode[2:0];
            o_next_state = S_MEM_WR;
        
        // 16-bit register operations
        end else if ((i_opcode == 8'h03) || (i_opcode == 8'h13) ||  // INC BC (03), INC DE (13)
                     (i_opcode == 8'h23) || (i_opcode == 8'h33)) begin // INC HL (23), INC SP (33)
            o_exec = X_INC_RR;
            o_rrpair_sel = i_opcode[5:4];
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h0B) || (i_opcode == 8'h1B) ||  // DEC BC (0B), DEC DE (1B)
                     (i_opcode == 8'h2B) || (i_opcode == 8'h3B)) begin // DEC HL (2B), DEC SP (3B)
            o_exec = X_DEC_RR;
            o_rrpair_sel = i_opcode[5:4];
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h01) || (i_opcode == 8'h11) ||  // LD BC,nn (01), LD DE,nn (11)
                     (i_opcode == 8'h21) || (i_opcode == 8'h31)) begin // LD HL,nn (21), LD SP,nn (31)
            o_exec = X_LD_RR_IMM16;
            o_rrpair_sel = i_opcode[5:4];
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hF9) begin                        // LD SP,HL (F9)
            o_exec = X_LD_SP_HL;
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'h09) || (i_opcode == 8'h19) ||  // ADD HL,BC (09), ADD HL,DE (19)
                     (i_opcode == 8'h29) || (i_opcode == 8'h39)) begin // ADD HL,HL (29), ADD HL,SP (39)
            o_exec = X_ADD_HL_RR;
            o_rrpair_sel = i_opcode[5:4];
            o_next_state = S_EXEC;
        
        // Stack operations
        end else if ((i_opcode == 8'hC5) || (i_opcode == 8'hD5) ||  // PUSH BC (C5), PUSH DE (D5)
                     (i_opcode == 8'hE5) || (i_opcode == 8'hF5)) begin // PUSH HL (E5), PUSH AF (F5)
            o_exec = X_PUSH_RR;
            o_rrpair_sel = i_opcode[5:4];
            o_next_state = S_EXEC;
        end else if ((i_opcode == 8'hC1) || (i_opcode == 8'hD1) ||  // POP BC (C1), POP DE (D1)
                     (i_opcode == 8'hE1) || (i_opcode == 8'hF1)) begin // POP HL (E1), POP AF (F1)
            o_exec = X_POP_RR;
            o_rrpair_sel = i_opcode[5:4];
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hCD) begin                        // CALL nn (CD)
            o_exec = X_CALL;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hC9) begin                        // RET (C9)
            o_exec = X_RET;
            o_next_state = S_EXEC;
        
        // Shift/Rotate operations (no prefix)
        end else if (i_opcode == 8'h07) begin                        // RLCA (07)
            o_exec = X_RLCA;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h0F) begin                        // RRCA (0F)
            o_exec = X_RRCA;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h17) begin                        // RLA (17)
            o_exec = X_RLA;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h1F) begin                        // RRA (1F)
            o_exec = X_RRA;
            o_next_state = S_EXEC;
        
        // Register exchange
        end else if (i_opcode == 8'hEB) begin                        // EX DE,HL (EB)
            o_exec = X_EX_DE_HL;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hD9) begin                        // EXX (D9)
            o_exec = X_EXX;
            o_next_state = S_EXEC;

        // Interrupt enable / disable
        end else if (i_opcode == 8'hFB) begin                        // EI (FB)
            o_exec = X_EI;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hF3) begin                        // DI (F3)
            o_exec = X_DI;
            o_next_state = S_EXEC;

        // ADC and SBC
        end else if (i_opcode[7:3] == 5'b10001) begin                // ADC A,r / ADC A,(HL)
            o_exec = X_ADC_R;
            o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;
        end else if (i_opcode[7:3] == 5'b10011) begin                // SBC A,r / SBC A,(HL)
            o_exec = X_SBC_R;
            o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;
        end else if (i_opcode == 8'hCE) begin                        // ADC A,n
            o_exec = X_ADC_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;
        end else if (i_opcode == 8'hDE) begin                        // SBC A,n
            o_exec = X_SBC_IMM8;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;

        // Accumulator through BC or DE
        end else if ((i_opcode == 8'h0A) || (i_opcode == 8'h1A)) begin // LD A,(BC) / LD A,(DE)
            o_exec = X_LD_A_MEM_RR;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode == 8'h02) || (i_opcode == 8'h12)) begin // LD (BC),A / LD (DE),A
            o_exec = X_LD_MEM_RR_A;
            o_src_sel = REG_A;
            o_next_state = S_MEM_WR;

        // Accumulator and flag operations
        end else if (i_opcode == 8'h27) begin                        // DAA
            o_exec = X_DAA;
        end else if (i_opcode == 8'h2F) begin                        // CPL
            o_exec = X_CPL;
        end else if (i_opcode == 8'h37) begin                        // SCF
            o_exec = X_SCF;
        end else if (i_opcode == 8'h3F) begin                        // CCF
            o_exec = X_CCF;

        // Exchanges through the shadow set and the stack
        end else if (i_opcode == 8'h08) begin                        // EX AF,AF'
            o_exec = X_EX_AF;
        end else if (i_opcode == 8'hE3) begin                        // EX (SP),HL
            o_exec = X_EX_SP_HL;

        // Conditional return and call
        end else if ((i_opcode[7:6] == 2'b11) && (i_opcode[2:0] == 3'b000)) begin // RET cc
            o_exec = X_RET_CC;
        end else if ((i_opcode[7:6] == 2'b11) && (i_opcode[2:0] == 3'b100)) begin // CALL cc,nn
            o_exec = X_CALL_CC;
            o_op_bytes = 2'd2;
            o_next_state = S_OP_FETCH1;

        // IN A,(n): A drives A8-A15, as OUT (n),A does
        end else if (i_opcode == 8'hDB) begin
            o_exec = X_IN;
            o_src_sel = REG_A;
            o_op_bytes = 2'd1;
            o_next_state = S_OP_FETCH1;

        // RST (restart) instructions
        end else if ((i_opcode == 8'hC7) || (i_opcode == 8'hCF) ||  // RST 00h (C7), RST 08h (CF)
                     (i_opcode == 8'hD7) || (i_opcode == 8'hDF) ||  // RST 10h (D7), RST 18h (DF)
                     (i_opcode == 8'hE7) || (i_opcode == 8'hEF) ||  // RST 20h (E7), RST 28h (EF)
                     (i_opcode == 8'hF7) || (i_opcode == 8'hFF)) begin // RST 30h (F7), RST 38h (FF)
            o_exec = X_RST;
            o_op_bytes = 2'd0;  // Address encoded in opcode
            o_next_state = S_EXEC;
        end

        // For Phase-1, prefixed families default to NOP-equivalent behavior.
        if ((i_prefix == 8'hCB) || (i_prefix == 8'hED) || (i_prefix == 8'hDD) || (i_prefix == 8'hFD)) begin
            if (i_prefix == 8'hCB && !w_is_prefix_opcode) begin
                // CB-prefix: extended shift/rotate/bit operations
                // opcode[7:6] = operation type, opcode[5:3] = bit/shift amount, opcode[2:0] = register
                o_dst_sel = i_opcode[2:0];  // Register select
                case (i_opcode[7:6])
                    2'b00: begin
                        // Rotate/shift operations
                        case (i_opcode[5:3])
                            3'b000: o_exec = X_RLC_R;   // RLC R (CB 00-07)
                            3'b001: o_exec = X_RRC_R;   // RRC R (CB 08-0F)
                            3'b010: o_exec = X_RL_R;    // RL R (CB 10-17)
                            3'b011: o_exec = X_RR_R;    // RR R (CB 18-1F)
                            3'b100: o_exec = X_SLA_R;   // SLA R (CB 20-27)
                            3'b101: o_exec = X_SRA_R;   // SRA R (CB 28-2F)
                            3'b110: o_exec = X_SLL_R;   // SLL R (CB 30-37), undocumented
                            3'b111: o_exec = X_SRL_R;   // SRL R (CB 38-3F)
                        endcase
                        o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;  // S_MEM_RD if (HL)
                    end
                    2'b01: begin
                        // BIT b, R (CB 40-7F)
                        o_exec = X_BIT;
                        o_src_sel = i_opcode[5:3];  // Bit position
                        o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;
                    end
                    2'b10: begin
                        // RES b, R (CB 80-BF)
                        o_exec = X_RES;
                        o_src_sel = i_opcode[5:3];  // Bit position
                        o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;
                    end
                    2'b11: begin
                        // SET b, R (CB C0-FF)
                        o_exec = X_SET;
                        o_src_sel = i_opcode[5:3];  // Bit position
                        o_next_state = (i_opcode[2:0] == 3'd6) ? S_MEM_RD : S_EXEC;
                    end
                endcase

            end else if (i_prefix == 8'hED && !w_is_prefix_opcode) begin
                // -----------------------------------------------------------------------
                // ED prefix: extended instruction set
                // -----------------------------------------------------------------------
                case (i_opcode)
                    // 8-bit special loads
                    8'h47: begin o_exec = X_LD_I_A;  o_next_state = S_EXEC; end  // LD I,A
                    8'h4F: begin o_exec = X_LD_R_A;  o_next_state = S_EXEC; end  // LD R,A
                    8'h57: begin o_exec = X_LD_A_I;  o_next_state = S_EXEC; end  // LD A,I
                    8'h5F: begin o_exec = X_LD_A_R;  o_next_state = S_EXEC; end  // LD A,R
                    // NEG
                    8'h44: begin o_exec = X_NEG;     o_next_state = S_EXEC; end  // NEG
                    // Return from interrupt / NMI
                    8'h45: begin o_exec = X_RETN;    o_next_state = S_EXEC; end  // RETN (ED 45)
                    8'h4D: begin o_exec = X_RETI;    o_next_state = S_EXEC; end  // RETI (ED 4D)
                    // Interrupt mode
                    8'h46: begin o_exec = X_IM; o_src_sel = 3'd0; o_next_state = S_EXEC; end  // IM 0
                    8'h56: begin o_exec = X_IM; o_src_sel = 3'd1; o_next_state = S_EXEC; end  // IM 1
                    8'h5E: begin o_exec = X_IM; o_src_sel = 3'd2; o_next_state = S_EXEC; end  // IM 2
                    // ADC HL,rr (ED 4A/5A/6A/7A)
                    8'h4A: begin o_exec = X_ADC_HL_RR; o_rrpair_sel = RRPAIR_BC; o_next_state = S_EXEC; end
                    8'h5A: begin o_exec = X_ADC_HL_RR; o_rrpair_sel = RRPAIR_DE; o_next_state = S_EXEC; end
                    8'h6A: begin o_exec = X_ADC_HL_RR; o_rrpair_sel = RRPAIR_HL; o_next_state = S_EXEC; end
                    8'h7A: begin o_exec = X_ADC_HL_RR; o_rrpair_sel = RRPAIR_SP; o_next_state = S_EXEC; end
                    // SBC HL,rr (ED 42/52/62/72)
                    8'h42: begin o_exec = X_SBC_HL_RR; o_rrpair_sel = RRPAIR_BC; o_next_state = S_EXEC; end
                    8'h52: begin o_exec = X_SBC_HL_RR; o_rrpair_sel = RRPAIR_DE; o_next_state = S_EXEC; end
                    8'h62: begin o_exec = X_SBC_HL_RR; o_rrpair_sel = RRPAIR_HL; o_next_state = S_EXEC; end
                    8'h72: begin o_exec = X_SBC_HL_RR; o_rrpair_sel = RRPAIR_SP; o_next_state = S_EXEC; end
                    // LD (nn),rr (ED 43/53/63/73)
                    8'h43: begin o_exec = X_LD_MEM_NN_RR; o_rrpair_sel = RRPAIR_BC; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h53: begin o_exec = X_LD_MEM_NN_RR; o_rrpair_sel = RRPAIR_DE; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h63: begin o_exec = X_LD_MEM_NN_RR; o_rrpair_sel = RRPAIR_HL; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h73: begin o_exec = X_LD_MEM_NN_RR; o_rrpair_sel = RRPAIR_SP; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    // LD rr,(nn) (ED 4B/5B/6B/7B)
                    8'h4B: begin o_exec = X_LD_RR_MEM_NN; o_rrpair_sel = RRPAIR_BC; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h5B: begin o_exec = X_LD_RR_MEM_NN; o_rrpair_sel = RRPAIR_DE; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h6B: begin o_exec = X_LD_RR_MEM_NN; o_rrpair_sel = RRPAIR_HL; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    8'h7B: begin o_exec = X_LD_RR_MEM_NN; o_rrpair_sel = RRPAIR_SP; o_op_bytes = 2'd2; o_next_state = S_OP_FETCH1; end
                    // Block ops
                    8'hA0: begin o_exec = X_LDI;  o_next_state = S_EXEC; end  // LDI
                    8'hA8: begin o_exec = X_LDD;  o_next_state = S_EXEC; end  // LDD
                    8'hB0: begin o_exec = X_LDIR; o_next_state = S_EXEC; end  // LDIR
                    8'hB8: begin o_exec = X_LDDR; o_next_state = S_EXEC; end  // LDDR
                    // Rotate digit
                    8'h6F: begin o_exec = X_RLD;  o_next_state = S_MEM_RD; end  // RLD
                    8'h67: begin o_exec = X_RRD;  o_next_state = S_MEM_RD; end  // RRD
                    // Block search
                    8'hA1: begin o_exec = X_CPI;  o_next_state = S_EXEC; end  // CPI
                    8'hA9: begin o_exec = X_CPD;  o_next_state = S_EXEC; end  // CPD
                    8'hB1: begin o_exec = X_CPIR; o_next_state = S_EXEC; end  // CPIR
                    8'hB9: begin o_exec = X_CPDR; o_next_state = S_EXEC; end  // CPDR
                    // Block input
                    8'hA2: begin o_exec = X_INI;  o_next_state = S_EXEC; end  // INI
                    8'hAA: begin o_exec = X_IND;  o_next_state = S_EXEC; end  // IND
                    8'hB2: begin o_exec = X_INIR; o_next_state = S_EXEC; end  // INIR
                    8'hBA: begin o_exec = X_INDR; o_next_state = S_EXEC; end  // INDR
                    // Block output
                    8'hA3: begin o_exec = X_OUTI; o_next_state = S_EXEC; end  // OUTI
                    8'hAB: begin o_exec = X_OUTD; o_next_state = S_EXEC; end  // OUTD
                    8'hB3: begin o_exec = X_OTIR; o_next_state = S_EXEC; end  // OTIR
                    8'hBB: begin o_exec = X_OTDR; o_next_state = S_EXEC; end  // OTDR
                    // IN r,(C)  (ED 40/48/50/58/60/68/78)
                    8'h40: begin o_exec = X_IN_R_C; o_dst_sel = REG_B; o_next_state = S_EXEC; end
                    8'h48: begin o_exec = X_IN_R_C; o_dst_sel = REG_C; o_next_state = S_EXEC; end
                    8'h50: begin o_exec = X_IN_R_C; o_dst_sel = REG_D; o_next_state = S_EXEC; end
                    8'h58: begin o_exec = X_IN_R_C; o_dst_sel = REG_E; o_next_state = S_EXEC; end
                    8'h60: begin o_exec = X_IN_R_C; o_dst_sel = REG_H; o_next_state = S_EXEC; end
                    8'h68: begin o_exec = X_IN_R_C; o_dst_sel = REG_L; o_next_state = S_EXEC; end
                    8'h78: begin o_exec = X_IN_R_C; o_dst_sel = REG_A; o_next_state = S_EXEC; end
                    // OUT (C),r (ED 41/49/51/59/61/69/79)
                    8'h41: begin o_exec = X_OUT_C_R; o_src_sel = REG_B; o_next_state = S_EXEC; end
                    8'h49: begin o_exec = X_OUT_C_R; o_src_sel = REG_C; o_next_state = S_EXEC; end
                    8'h51: begin o_exec = X_OUT_C_R; o_src_sel = REG_D; o_next_state = S_EXEC; end
                    8'h59: begin o_exec = X_OUT_C_R; o_src_sel = REG_E; o_next_state = S_EXEC; end
                    8'h61: begin o_exec = X_OUT_C_R; o_src_sel = REG_H; o_next_state = S_EXEC; end
                    8'h69: begin o_exec = X_OUT_C_R; o_src_sel = REG_L; o_next_state = S_EXEC; end
                    8'h79: begin o_exec = X_OUT_C_R; o_src_sel = REG_A; o_next_state = S_EXEC; end
                    default: begin o_exec = X_NOP; o_next_state = S_EXEC; end
                endcase

            end else if ((i_prefix == 8'hDD || i_prefix == 8'hFD) && !w_is_prefix_opcode) begin
                // -----------------------------------------------------------------------
                // DD prefix = IX, FD prefix = IY variants
                // -----------------------------------------------------------------------
                case (i_opcode)
                    // LD IX/IY, nn  (DD/FD 21)
                    8'h21: begin
                        o_exec       = (i_prefix == 8'hDD) ? X_LD_IX_IMM16 : X_LD_IY_IMM16;
                        o_op_bytes   = 2'd2;
                        o_next_state = S_OP_FETCH1;
                    end
                    // LD (nn),IX/IY  (DD/FD 22)
                    8'h22: begin
                        o_exec       = (i_prefix == 8'hDD) ? X_LD_MEM_NN_IX : X_LD_MEM_NN_IY;
                        o_op_bytes   = 2'd2;
                        o_next_state = S_OP_FETCH1;
                    end
                    // INC IX/IY  (DD/FD 23)
                    8'h23: begin
                        o_exec       = (i_prefix == 8'hDD) ? X_INC_IX : X_INC_IY;
                        o_next_state = S_EXEC;
                    end
                    // LD IX/IY,(nn)  (DD/FD 2A)
                    8'h2A: begin
                        o_exec       = (i_prefix == 8'hDD) ? X_LD_IX_MEM_NN : X_LD_IY_MEM_NN;
                        o_op_bytes   = 2'd2;
                        o_next_state = S_OP_FETCH1;
                    end
                    // DEC IX/IY  (DD/FD 2B)
                    8'h2B: begin
                        o_exec       = (i_prefix == 8'hDD) ? X_DEC_IX : X_DEC_IY;
                        o_next_state = S_EXEC;
                    end
                    // INC (IX/IY+d)  (DD/FD 34)
                    8'h34: begin
                        o_exec       = X_INC_IDX_D;
                        o_op_bytes   = 2'd1;    // displacement byte
                        o_next_state = S_OP_FETCH1;
                    end
                    // DEC (IX/IY+d)  (DD/FD 35)
                    8'h35: begin
                        o_exec       = X_DEC_IDX_D;
                        o_op_bytes   = 2'd1;
                        o_next_state = S_OP_FETCH1;
                    end
                    // LD (IX/IY+d),n  (DD/FD 36)
                    8'h36: begin
                        o_exec       = X_LD_IDX_D_IMM8;
                        o_op_bytes   = 2'd2;    // displacement + immediate
                        o_next_state = S_OP_FETCH1;
                    end
                    // ADD IX/IY,rr  (DD/FD 09/19/29/39)
                    8'h09: begin o_exec = (i_prefix==8'hDD)?X_ADD_IX_RR:X_ADD_IY_RR; o_rrpair_sel=RRPAIR_BC; o_next_state=S_EXEC; end
                    8'h19: begin o_exec = (i_prefix==8'hDD)?X_ADD_IX_RR:X_ADD_IY_RR; o_rrpair_sel=RRPAIR_DE; o_next_state=S_EXEC; end
                    8'h29: begin o_exec = (i_prefix==8'hDD)?X_ADD_IX_RR:X_ADD_IY_RR; o_rrpair_sel=RRPAIR_HL; o_next_state=S_EXEC; end
                    8'h39: begin o_exec = (i_prefix==8'hDD)?X_ADD_IX_RR:X_ADD_IY_RR; o_rrpair_sel=RRPAIR_SP; o_next_state=S_EXEC; end
                    // LD r,(IX/IY+d)  (DD/FD 46/4E/56/5E/66/6E/7E)
                    8'h46, 8'h4E, 8'h56, 8'h5E, 8'h66, 8'h6E, 8'h7E: begin
                        o_exec       = X_LD_R_IDX_D;
                        o_dst_sel    = i_opcode[5:3];
                        o_op_bytes   = 2'd1;
                        o_next_state = S_OP_FETCH1;
                    end
                    // LD (IX/IY+d),r  (DD/FD 70-77, excluding 76 = HALT)
                    8'h70, 8'h71, 8'h72, 8'h73, 8'h74, 8'h75, 8'h77: begin
                        o_exec       = X_LD_IDX_D_R;
                        o_src_sel    = i_opcode[2:0];
                        o_op_bytes   = 2'd1;
                        o_next_state = S_OP_FETCH1;
                    end
                    // PUSH/POP IX/IY  (DD/FD E5/E1)
                    8'hE5: begin o_exec = (i_prefix==8'hDD)?X_PUSH_IX:X_PUSH_IY; o_next_state=S_EXEC; end
                    8'hE1: begin o_exec = (i_prefix==8'hDD)?X_POP_IX: X_POP_IY;  o_next_state=S_EXEC; end
                    // EX (SP),IX/IY  (DD/FD E3)
                    8'hE3: begin o_exec = (i_prefix==8'hDD)?X_EX_SP_IX:X_EX_SP_IY; o_next_state=S_EXEC; end
                    // JP (IX/IY)  (DD/FD E9)
                    8'hE9: begin o_exec = (i_prefix==8'hDD)?X_JP_IX:X_JP_IY; o_next_state=S_EXEC; end
                    // LD SP,IX/IY  (DD/FD F9)
                    8'hF9: begin o_exec = (i_prefix==8'hDD)?X_LD_SP_IX:X_LD_SP_IY; o_next_state=S_EXEC; end
                    // ALU A,(IX/IY+d)  (DD/FD 86/8E/96/9E/A6/AE/B6/BE)
                    8'h86: begin o_exec = X_ADD_A_IDX_D; o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'h8E: begin o_exec = X_ADC_A_IDX_D; o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'h96: begin o_exec = X_SUB_IDX_D;   o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'h9E: begin o_exec = X_SBC_A_IDX_D; o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'hA6: begin o_exec = X_AND_IDX_D;   o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'hAE: begin o_exec = X_XOR_IDX_D;   o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'hB6: begin o_exec = X_OR_IDX_D;    o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    8'hBE: begin o_exec = X_CP_IDX_D;    o_op_bytes = 2'd1; o_next_state = S_OP_FETCH1; end
                    // Any other opcode runs as unprefixed. In register-only forms H and L
                    // then mean IXH/IXL or IYH/IYL (z80.sv w_hl_idx).
                    default: begin end
                endcase

            end else if (!w_is_prefix_opcode &&
                (o_exec == X_NOP) &&
                (i_opcode != 8'h00) &&
                (i_opcode != 8'h76)) begin
                // Other prefixes default to NOP
                o_exec = X_NOP;
                o_next_state = S_EXEC;
            end
        end
    end

endmodule : z80_instruction_decode
`default_nettype wire
