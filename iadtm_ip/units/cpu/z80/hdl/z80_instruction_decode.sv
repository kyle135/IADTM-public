//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
    output logic [4:0] o_exec,
    output logic [2:0] o_dst_sel,
    output logic [2:0] o_src_sel,
    output logic [1:0] o_op_bytes,
    output logic [3:0] o_next_state
);

    logic w_is_prefix_opcode;

    assign w_is_prefix_opcode = (i_opcode == 8'hDD) || (i_opcode == 8'hFD) ||
                                (i_opcode == 8'hED) || (i_opcode == 8'hCB);

    always @* begin
        o_exec = X_NOP;
        o_op_bytes = 2'd0;
        o_dst_sel = i_opcode[5:3];
        o_src_sel = i_opcode[2:0];
        o_next_state = S_EXEC;

        // Prefix bytes chain until non-prefix opcode arrives.
        if (w_is_prefix_opcode) begin
            o_next_state = S_PREFIX;
        end else if (i_opcode == 8'h00) begin
            o_exec = X_NOP;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'h76) begin
            o_exec = X_HALT;
            o_next_state = S_EXEC;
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
        end else if ((i_opcode >= 8'hB0) && (i_opcode <= 8'hB7) && (i_opcode[2:0] != 3'd6)) begin
            o_exec = X_OR_R;
            o_next_state = S_EXEC;
        end else if (i_opcode == 8'hB6) begin
            o_exec = X_OR_R;
            o_src_sel = 3'd6;
            o_next_state = S_MEM_RD;
        end else if ((i_opcode >= 8'hB8) && (i_opcode <= 8'hBF) && (i_opcode[2:0] != 3'd6)) begin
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
        end

        // For Phase-1, prefixed families default to NOP-equivalent behavior.
        if ((i_prefix == 8'hCB) || (i_prefix == 8'hED) || (i_prefix == 8'hDD) || (i_prefix == 8'hFD)) begin
            if (!w_is_prefix_opcode &&
                (o_exec == X_NOP) &&
                (i_opcode != 8'h00) &&
                (i_opcode != 8'h76)) begin
                o_exec = X_NOP;
                o_next_state = S_EXEC;
            end
        end
    end

endmodule : z80_instruction_decode
`default_nettype wire
