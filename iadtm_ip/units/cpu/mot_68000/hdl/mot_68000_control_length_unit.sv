//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_control_length_unit.sv
//  Module:      mot_68000_control_length_unit
//  Description:
//      Extension-word and total-length decoder driving the fetch sequencer's
//      decode-to-extension handshake. Branches use the opcode low byte: a zero byte
//      selects one word of displacement; DBcc always consumes one displacement word.
//      JMP/JSR/LEA/CHK are the only instructions whose single-EA field (opcode[5:3:0])
//      is both genuinely an EA and executed, so they alone consult the Gate 3 EA
//      extension count. CHK is word-sized, so its #<data> source is one word (the
//      count supplied here is sized long, which would be two); every other opcode's matching bit
//      positions mean something else entirely (immediate data, a register pair, a
//      condition code, ...) and must not be read as an EA. The static (non-dynamic)
//      bit-number form of BTST/BCHG/BCLR/BSET needs one more word that has nothing to
//      do with the EA (its destination is always Dn, needing none itself). ANDI/ORI/
//      EORI to SR carry their 16-bit immediate in one extension word. MOVE/MOVEA
//      have two EAs: the source's extension words (a #<data> source is one word for
//      .B/.W and two for .L) followed by the destination's, up to four in all.
//      The ALU family (ADD/SUB/AND/OR/EOR/CMP, ADDA/SUBA/CMPA, ADDQ/SUBQ, NEG/NEGX/
//      NOT/CLR/TST) takes its EA's extension words, and the #<data>,<ea> immediates
//      (ADDI/SUBI/ANDI/ORI/EORI/CMPI) their data words (one, two for .L) first. ANDI/
//      ORI/EORI to CCR carry one data word. Bit operations take their EA's extension
//      words (a byte EA), after the bit-number word for the static form; the memory
//      shift/rotate form takes its (word) EA's, MOVE to/from SR/CCR theirs (word;
//      #<data> is one word), and Scc/TAS theirs (byte). PEA takes its EA's words,
//      LINK one displacement word, and MOVEM the register mask then its EA's words. Anything not covered by one of these cases
//      takes no extension words.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_control_length_unit
(
    input  wire [15:0] i_opcode,
    input  wire        i_is_bra,
    input  wire        i_is_bsr,
    input  wire        i_is_bcc,
    input  wire        i_is_dbcc,
    input  wire        i_is_jmp,
    input  wire        i_is_jsr,
    input  wire        i_is_lea,
    input  wire        i_is_static_bitop,
    input  wire        i_is_chk,
    input  wire        i_is_imm_sr,           // ANDI/ORI/EORI #data,SR/CCR, STOP #data: one word
    input  wire        i_is_ea_alu,           // ALU family with an EA in opcode[5:0]
    input  wire        i_is_ea_imm,           // #<data>,<ea> immediate instruction
    input  wire [1:0]  i_ea_size,             // Their operand size
    input  wire        i_is_dyn_bitop,        // BTST/BCHG/BCLR/BSET Dn,<ea>
    input  wire        i_is_shift_mem,        // ASx/LSx/ROx/ROXx <ea> (memory form)
    input  wire        i_is_ea_word,          // MOVE to/from SR/CCR, MUL/DIV: a word EA
    input  wire        i_is_ea_byte,          // Scc, TAS: a byte EA
    input  wire        i_is_pea,              // PEA <ea>
    input  wire        i_is_link,             // LINK An,#d16
    input  wire        i_is_movem,            // MOVEM (size opcode[6])
    input  wire        i_is_movep,            // MOVEP (d16,Ay) <-> Dx
    input  wire        i_is_move,             // MOVE or MOVEA
    input  wire [1:0]  i_move_size,           // 00=byte, 01=word, 10=long
    input  wire [2:0]  i_move_dst_mode,       // MOVE destination EA mode (opcode[8:6])
    input  wire [2:0]  i_move_dst_reg,        // MOVE destination EA register (opcode[11:9])
    input  wire        i_branch_illegal,
    input  wire [1:0]  i_ea_ext_words,
    output logic [2:0] o_ext_words,
    output logic [2:0] o_instruction_words,
    output logic        o_illegal
);

    // Extension words an EA takes: (d16,An)/(d8,An,Xn)/(xxx).W/(d16,PC)/(d8,PC,Xn)
    // one, (xxx).L two, #<data> one (.B/.W) or two (.L), everything else none.
    function automatic logic [2:0] ea_ext(input logic [2:0] mode, input logic [2:0] reg_f,
                                          input logic [1:0] size);
        // One result and no early return: sv2v turns returns into jump flags,
        // and XST then inferred latches for this function (BUG-080).
        logic [2:0] n;
        n = 3'd0;
        if (mode == 3'b101 || mode == 3'b110) begin
            n = 3'd1;
        end else if (mode == 3'b111) begin
            case (reg_f)
                3'b000, 3'b010, 3'b011: n = 3'd1;
                3'b001:                 n = 3'd2;
                3'b100:                 n = (size == 2'b10) ? 3'd2 : 3'd1;
                default:                n = 3'd0;
            endcase
        end
        return n;
    endfunction

    always_comb begin
        o_ext_words = 3'd0;
        o_illegal = i_branch_illegal;
        if (i_is_dbcc) begin
            o_ext_words = 3'd1;
        end else if (i_is_bra || i_is_bsr || i_is_bcc) begin
            o_ext_words = (i_opcode[7:0] == 8'h00) ? 3'd1 : 3'd0;
        end else if (i_is_move) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], i_move_size) +
                          ea_ext(i_move_dst_mode, i_move_dst_reg, i_move_size);
        end else if (i_is_jmp || i_is_jsr || i_is_lea) begin
            o_ext_words = {1'b0, i_ea_ext_words};
            if (i_is_jmp || i_is_jsr) o_illegal = (i_ea_ext_words == 2'd3);
        end else if (i_is_chk) begin
            o_ext_words = (i_opcode[5:0] == 6'b111_100) ? 3'd1 : {1'b0, i_ea_ext_words};
        end else if (i_is_static_bitop) begin
            o_ext_words = 3'd1 + ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b00);
        end else if (i_is_dyn_bitop) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b00);
        end else if (i_is_shift_mem) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b01);
        end else if (i_is_pea) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b10);
        end else if (i_is_link || i_is_movep) begin
            o_ext_words = 3'd1;
        end else if (i_is_movem) begin
            o_ext_words = 3'd1 + ea_ext(i_opcode[5:3], i_opcode[2:0], i_opcode[6] ? 2'b10 : 2'b01);
        end else if (i_is_ea_word) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b01);
        end else if (i_is_ea_byte) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], 2'b00);
        end else if (i_is_imm_sr) begin
            o_ext_words = 3'd1;
        end else if (i_is_ea_imm) begin
            o_ext_words = ((i_ea_size == 2'b10) ? 3'd2 : 3'd1) +
                          ea_ext(i_opcode[5:3], i_opcode[2:0], i_ea_size);
        end else if (i_is_ea_alu) begin
            o_ext_words = ea_ext(i_opcode[5:3], i_opcode[2:0], i_ea_size);
        end
        o_instruction_words = o_illegal ? 3'd0 : o_ext_words + 3'd1;
    end
    // Unread: the opcode's upper byte (the i_is_* flags already decode it).
    logic w_unused;
    assign w_unused = &{1'b0, i_opcode[15:8]};

endmodule : mot_68000_control_length_unit
`default_nettype wire
