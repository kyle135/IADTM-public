//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_decoder.sv
//  Module:      mot_68000_decoder
//  Description:
//      Combinational decode front end for the 68000's 16-bit operation word. Extracts
//      the generic field positions shared by most of the opcode map (instruction line,
//      the single-effective-address mode/register pair, the [11:9] register/opmode
//      field, and the [11:8] condition-code field), and fully resolves the instruction
//      families whose bit patterns are unambiguous without any other gate in place:
//      MOVE/MOVEA (lines 1-3), MOVEQ (line 7), Bcc/BSR/BRA (line 6, the entire line --
//      condition 0000 is BRA and 0001 is BSR, with 0010-1111 covering the remaining 14
//      true conditional branches; there is no illegal encoding in this line), and line 0
//      (Bit Manipulation/MOVEP/Immediate: ORI/ANDI/EORI with their CCR/SR forms,
//      SUBI/ADDI/CMPI, the static and dynamic BTST/BCHG/BCLR/BSET forms, and MOVEP),
//      and line 5 (ADDQ/SUBQ/Scc/DBcc: the size=11 encoding that would otherwise be
//      ADDQ/SUBQ's reserved fourth size is entirely reused for Scc/DBcc instead, so
//      the line has no illegal gap), line 8 (OR/DIVU/DIVS/SBCD: OR's write-back
//      opmodes redundantly permit a Dn or An destination that duplicates the ea->Dn
//      form or can never be legal, so those two register-direct slots are claimed by
//      SBCD at the byte opmode and left illegal at word/long -- the 68020-only
//      PACK/UNPK that would otherwise live there), line 9 (SUB/SUBA/SUBX: the
//      same redundant Dn/An-direct write-back slot exists for SUB at every size, but
//      here SUBX claims all three, so the line has no illegal gap), line D
//      (ADD/ADDA/ADDX, structurally identical to line 9), and line C (AND/MUL/
//      ABCD/EXG: AND's write-back opmodes carry the same redundant Dn/An-direct
//      slot as OR/SUB/ADD, but here it is split between ABCD (byte) and three
//      distinct EXG register-pair forms spread across the word and long opmodes,
//      leaving exactly one encoding genuinely unclaimed and illegal), and line B
//      (CMP/CMPA/EOR/CMPM: EOR has no ea->Dn form, so a Dn-direct destination is
//      never redundant for it -- only the An-direct slot is unavailable to EOR,
//      and CMPM claims exactly that one, leaving no illegal gap), and line E
//      (ASx/LSx/ROXx/ROx: the size=11 encoding, which would otherwise be a fourth,
//      reserved register-shift size, is instead a completely separate single-bit
//      memory-shift form; within that form, the one bit that would otherwise select
//      a fifth/sixth shift-count encoding scheme is a 68020-only bit-field-instruction
//      flag, illegal on the 68000), and line 4 (Miscellaneous), which closes out this
//      gate entirely -- the single-operand NEGX/CLR/NEG/NOT/TST family and its
//      reserved-size-11 MOVE-from/to-SR/CCR companions; NBCD/SWAP/PEA/EXT/EXTB and
//      MOVEM sharing the reg9=4/6 opmode space with an EA-based split exactly like
//      line C's ABCD/EXG; CHK.W and LEA sharing the opcode[8]=1 opmode=110/111 space
//      across every reg9 value, with EXTB carving one EA value out of what would
//      otherwise be "LEA A4,A4"; and the reg9=7 TRAP/LINK/UNLK/MOVE-USP/RESET/NOP/
//      STOP/RTE/RTS/TRAPV/RTR/JSR/JMP cluster, decoded by the low byte. The 68020+-
//      only CHK.L, MOVE-from-CCR, BKPT, RTD, and MOVEC encodings are flagged
//      illegal, since none of them exist on the base MC68000 this core targets.
//      The two permanently unassigned lines (Line A, Line F) are flagged illegal.
//
//  Date:        2026-08-29
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_decoder
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 15:0] i_opcode,               // Operation word to decode
    //------------------------------------------//---------------------------------------
    // Generic field positions                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [  3:0] o_line,                 // Instruction line: opcode[15:12]
    output logic [  2:0] o_ea_mode,              // Single-EA mode field: opcode[5:3]
    output logic [  2:0] o_ea_reg,               // Single-EA register field: opcode[2:0]
    output logic [  2:0] o_reg9,                 // Register/opmode field: opcode[11:9]
    output logic [  2:0] o_opmode,               // Opmode/dest-mode field: opcode[8:6]
    output logic [  3:0] o_cond,                 // Condition-code field: opcode[11:8]
    output logic [  7:0] o_disp8,                // Low byte: opcode[7:0]
    //------------------------------------------//---------------------------------------
    // Bcc / BSR / BRA (line 6)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_bra,               // BRA (o_cond == 4'h0)
    output logic         o_is_bsr,               // BSR (o_cond == 4'h1)
    output logic         o_is_bcc,               // Bcc, true condition (o_cond >= 4'h2)
    //------------------------------------------//---------------------------------------
    // ADDQ / SUBQ / Scc / DBcc (line 5)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_addq,              // ADDQ #data,<ea> (data: o_reg9, size: o_opmode[1:0])
    output logic         o_is_subq,              // SUBQ #data,<ea> (data: o_reg9, size: o_opmode[1:0])
    output logic         o_is_scc,               // Scc <ea> (condition: o_cond)
    output logic         o_is_dbcc,              // DBcc Dn,<disp> (condition: o_cond, Dn: o_ea_reg)
    //------------------------------------------//---------------------------------------
    // OR / DIVU / DIVS / SBCD (line 8)          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_or,                // OR (direction: o_opmode[2], size: o_opmode[1:0])
    output logic         o_is_divu,              // DIVU.W <ea>,Dn
    output logic         o_is_divs,              // DIVS.W <ea>,Dn
    output logic         o_is_sbcd,              // SBCD Dy,Dx / SBCD -(Ay),-(Ax) (R/M: o_ea_mode[0])
    //------------------------------------------//---------------------------------------
    // SUB / SUBA / SUBX (line 9)                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_sub,               // SUB (direction: o_opmode[2], size: o_opmode[1:0])
    output logic         o_is_suba,              // SUBA <ea>,An (size: o_opmode[2], 0=word 1=long)
    output logic         o_is_subx,              // SUBX Dy,Dx / -(Ay),-(Ax) (size: o_opmode[1:0], R/M: o_ea_mode[0])
    //------------------------------------------//---------------------------------------
    // ADD / ADDA / ADDX (line D)                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_add,               // ADD (direction: o_opmode[2], size: o_opmode[1:0])
    output logic         o_is_adda,              // ADDA <ea>,An (size: o_opmode[2], 0=word 1=long)
    output logic         o_is_addx,              // ADDX Dy,Dx / -(Ay),-(Ax) (size: o_opmode[1:0], R/M: o_ea_mode[0])
    //------------------------------------------//---------------------------------------
    // AND / MULU / MULS / ABCD / EXG (line C)   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_and,               // AND (direction: o_opmode[2], size: o_opmode[1:0])
    output logic         o_is_mulu,              // MULU.W <ea>,Dn
    output logic         o_is_muls,              // MULS.W <ea>,Dn
    output logic         o_is_abcd,              // ABCD Dy,Dx / -(Ay),-(Ax) (R/M: o_ea_mode[0])
    output logic         o_is_exg_dd,            // EXG Dx,Dy (o_reg9=Dx, o_ea_reg=Dy)
    output logic         o_is_exg_aa,            // EXG Ax,Ay (o_reg9=Ax, o_ea_reg=Ay)
    output logic         o_is_exg_da,            // EXG Dx,Ay (o_reg9=Dx, o_ea_reg=Ay)
    //------------------------------------------//---------------------------------------
    // CMP / CMPA / EOR / CMPM (line B)          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_cmp,               // CMP <ea>,Dn (size: o_opmode[1:0])
    output logic         o_is_cmpa,              // CMPA <ea>,An (size: o_opmode[2], 0=word 1=long)
    output logic         o_is_eor,               // EOR Dn,<ea> (size: o_opmode[1:0])
    output logic         o_is_cmpm,              // CMPM (Ay)+,(Ax)+ (size: o_opmode[1:0])
    //------------------------------------------//---------------------------------------
    // ASx / LSx / ROXx / ROx (line E)           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_as,                // ASL/ASR (direction: o_opmode[2], 0=R 1=L)
    output logic         o_is_ls,                // LSL/LSR (direction: o_opmode[2], 0=R 1=L)
    output logic         o_is_rox,               // ROXL/ROXR (direction: o_opmode[2], 0=R 1=L)
    output logic         o_is_ro,                // ROL/ROR (direction: o_opmode[2], 0=R 1=L)
    output logic         o_shift_mem,            // 1=memory form (operand: o_ea_mode/
                                                  // o_ea_reg, always word, shift by 1)
                                                  // 0=register form (register: o_ea_reg,
                                                  // size: o_opmode[1:0], count/register
                                                  // select: o_shift_ir, count-or-Dn:
                                                  // o_reg9)
    output logic         o_shift_ir,             // Register form only: 0=immediate count
                                                  // (o_reg9, 1-8, 0 means 8), 1=count in
                                                  // data register o_reg9
    //------------------------------------------//---------------------------------------
    // Bit Manipulation / MOVEP / Immediate (line 0) // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_ori,               // ORI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_ori_ccr,           // ORI #data,CCR
    output logic         o_is_ori_sr,            // ORI #data,SR
    output logic         o_is_andi,              // ANDI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_andi_ccr,          // ANDI #data,CCR
    output logic         o_is_andi_sr,           // ANDI #data,SR
    output logic         o_is_subi,              // SUBI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_addi,              // ADDI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_eori,              // EORI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_eori_ccr,          // EORI #data,CCR
    output logic         o_is_eori_sr,           // EORI #data,SR
    output logic         o_is_cmpi,              // CMPI #data,<ea> (size: o_opmode[1:0])
    output logic         o_is_btst,              // BTST {Dn|#data},<ea>
    output logic         o_is_bchg,              // BCHG {Dn|#data},<ea>
    output logic         o_is_bclr,              // BCLR {Dn|#data},<ea>
    output logic         o_is_bset,              // BSET {Dn|#data},<ea>
    output logic         o_bit_dynamic,          // 1=bit# in o_reg9 (Dn); 0=bit# is an
                                                  // extension word (not yet fetched)
    output logic         o_is_movep,             // MOVEP Dx,(d16,Ay) / MOVEP (d16,Ay),Dx
                                                  // (direction/size: o_opmode[1:0])
    //------------------------------------------//---------------------------------------
    // Miscellaneous (line 4)                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_negx,              // NEGX <ea> (size: o_opmode[1:0])
    output logic         o_is_clr,               // CLR <ea> (size: o_opmode[1:0])
    output logic         o_is_neg,               // NEG <ea> (size: o_opmode[1:0])
    output logic         o_is_not,               // NOT <ea> (size: o_opmode[1:0])
    output logic         o_is_move_from_sr,      // MOVE SR,<ea>
    output logic         o_is_move_to_ccr,       // MOVE <ea>,CCR
    output logic         o_is_move_to_sr,        // MOVE <ea>,SR (privileged)
    output logic         o_is_tst,               // TST <ea> (size: o_opmode[1:0])
    output logic         o_is_tas,               // TAS <ea>
    output logic         o_is_illegal_instr,     // ILLEGAL ($4AFC): the defined trap
                                                  // opcode, distinct from o_illegal
    output logic         o_is_nbcd,              // NBCD <ea>
    output logic         o_is_swap,              // SWAP Dn (o_ea_reg=Dn)
    output logic         o_is_pea,               // PEA <ea>
    output logic         o_is_ext,               // EXT.W/EXT.L Dn (size: o_opmode[0],
                                                  // 0=W 1=L; o_ea_reg=Dn)
    output logic         o_is_extb,              // EXTB.L Dn (o_ea_reg=Dn)
    output logic         o_is_movem,             // MOVEM <list>,<ea> / MOVEM <ea>,<list>
                                                  // (direction: o_reg9[1], 0=reg-to-mem
                                                  // 1=mem-to-reg; size: o_opmode[0],
                                                  // 0=word 1=long; register-list mask is
                                                  // an extension word, not decoded here)
    output logic         o_is_chk,               // CHK <ea>,Dn (word; o_reg9=Dn)
    output logic         o_is_lea,               // LEA <ea>,An (o_reg9=An)
    output logic         o_is_trap,              // TRAP #vector (vector: o_disp8[3:0])
    output logic         o_is_link,              // LINK An,#disp (o_ea_reg=An; word
                                                  // displacement is an extension word)
    output logic         o_is_unlk,              // UNLK An (o_ea_reg=An)
    output logic         o_is_move_usp,          // MOVE An,USP / MOVE USP,An (direction:
                                                  // o_ea_mode[0]; o_ea_reg=An)
    output logic         o_is_reset,             // RESET
    output logic         o_is_nop,               // NOP
    output logic         o_is_stop,              // STOP #data
    output logic         o_is_rte,               // RTE (privileged)
    output logic         o_is_rts,               // RTS
    output logic         o_is_trapv,             // TRAPV
    output logic         o_is_rtr,               // RTR
    output logic         o_is_jsr,               // JSR <ea>
    output logic         o_is_jmp,               // JMP <ea>
    //------------------------------------------//---------------------------------------
    // MOVE / MOVEA (lines 1-3)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_move,              // MOVE (destination is Dn or memory)
    output logic         o_is_movea,             // MOVEA (destination is An; no CCR update)
    output logic [  1:0] o_move_size,            // 00=byte, 01=word, 10=long
    output logic [  2:0] o_move_dest_mode,       // MOVE destination EA mode (bits[8:6])
    output logic [  2:0] o_move_dest_reg,        // MOVE destination EA register (bits[11:9])
    //------------------------------------------//---------------------------------------
    // MOVEQ (line 7)                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_moveq,             // MOVEQ #data,Dn
    output logic [  7:0] o_moveq_data,           // Sign-extended-at-execute 8-bit data
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_illegal               // Opcode is architecturally undefined
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic       c_move_group;                   // Line is 1, 2, or 3 (a MOVE size)
    logic       c_movea_dst;                     // Destination-mode field selects An
    logic       c_move_byte;                     // MOVE size is byte (An dest is illegal)

    logic       c_line8;                        // Line is 8 (OR/DIVU/DIVS/SBCD)
    logic       c_or_carveout_ea;                // EA reads Dn-direct or An-direct: the
                                                  // two OR write-back destinations that
                                                  // are always redundant/illegal for OR
                                                  // itself, claimed by SBCD (byte) or
                                                  // left illegal (word/long, 68020 PACK/
                                                  // UNPK)

    logic       c_line9;                        // Line is 9 (SUB/SUBA/SUBX)
    logic       c_sub_carveout_ea;               // EA reads Dn-direct or An-direct: the
                                                  // write-back destination that's always
                                                  // redundant/illegal for SUB itself,
                                                  // fully claimed by SUBX at every size

    logic       c_lineD;                        // Line is D (ADD/ADDA/ADDX)
    logic       c_add_carveout_ea;               // EA reads Dn-direct or An-direct: the
                                                  // write-back destination that's always
                                                  // redundant/illegal for ADD itself,
                                                  // fully claimed by ADDX at every size

    logic       c_lineC;                        // Line is C (AND/MULU/MULS/ABCD/EXG)
    logic       c_and_carveout_ea;               // EA reads Dn-direct or An-direct: the
                                                  // write-back destination that's always
                                                  // redundant/illegal for AND itself,
                                                  // split between ABCD (byte opmode) and
                                                  // two of EXG's three forms (word/long
                                                  // opmodes), with one combination left
                                                  // genuinely unclaimed and illegal

    logic       c_lineB;                        // Line is B (CMP/CMPA/EOR/CMPM)
    logic       c_cmpm_ea;                       // EA reads An-direct: the one EOR
                                                  // write-back destination that's never
                                                  // legal (An can't be an EOR target),
                                                  // claimed by CMPM at every size

    logic       c_lineE;                        // Line is E (ASx/LSx/ROXx/ROx)
    logic       c_shift_mem_form;                // opcode[7:6]=11 and opcode[11]=0: the
                                                  // single-bit memory-operand form
    logic       c_bitfield;                      // opcode[7:6]=11 and opcode[11]=1: the
                                                  // 68020-only bit-field instructions
                                                  // (BFTST/BFEXTU/BFCHG/BFEXTS/BFCLR/
                                                  // BFFFO/BFSET/BFINS), illegal here
    logic [1:0] c_shift_op;                       // Which operation: 00=AS,01=LS,10=ROX,
                                                  // 11=RO -- lives at opcode[10:9] in the
                                                  // memory form, opcode[4:3] in the
                                                  // register form

    logic       c_line4;                        // Line is 4 (Miscellaneous)
    logic       c_reg9_100;                      // reg9=100: NBCD/SWAP/PEA/BKPT/EXT/
                                                  // EXTB/MOVEM(reg->mem)/CHK/LEA family
    logic       c_reg9_110;                      // reg9=110: MOVEM(mem->reg)/CHK/LEA
                                                  // family (plus a fully unclaimed
                                                  // 68020-only sub-slot)
    logic       c_reg9_111;                      // reg9=111: the TRAP..JMP cluster when
                                                  // opcode[8]=0, else the generic CHK/LEA
                                                  // family like every other reg9 value
    logic       c_misc_size11;                   // opcode[7:6]=11 within the single-op
                                                  // family: the reserved fourth size,
                                                  // reused for the MOVE-from/to-SR/CCR
                                                  // companions (and TAS, for reg9=101)
    logic       c_tas_illegal_ea;                // The one EA value TAS can never target
                                                  // (mode=111,reg=100, the literal
                                                  // immediate-mode encoding), repurposed
                                                  // as the explicit ILLEGAL opcode $4AFC
    logic       c_ext_ea;                        // EA mode field forced to Dn-direct: EXT
                                                  // and EXTB always operate on a data
                                                  // register, never a memory operand

    logic       c_line0;                        // Line is 0 (Bit Manip/MOVEP/Immediate)
    logic       c_bit8;                          // opcode[8]: 0=immediate op, 1=bit/MOVEP
    logic [1:0] c_size;                          // opcode[7:6]: generic byte/word/long size
    logic       c_ccrsr_ea;                      // EA field reads as the CCR/SR literal
                                                  // destination (mode=111, reg=100)
    logic       c_movep_ea;                      // EA mode field forced to An-indirect
                                                  // plus displacement (mode=001): MOVEP

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_line     = i_opcode[15:12];
    assign o_ea_mode  = i_opcode[ 5:3];
    assign o_ea_reg   = i_opcode[ 2:0];
    assign o_reg9     = i_opcode[11:9];
    assign o_opmode   = i_opcode[ 8:6];
    assign o_cond     = i_opcode[11:8];
    assign o_disp8    = i_opcode[ 7:0];

    assign c_move_group = (o_line == 4'b0001) || (o_line == 4'b0010) || (o_line == 4'b0011);
    assign o_move_size  = (o_line == 4'b0001) ? 2'b00                // byte
                         : (o_line == 4'b0011) ? 2'b01                // word
                         : (o_line == 4'b0010) ? 2'b10                // long
                         : 2'b11;                                     // n/a (not a MOVE line)
    assign c_movea_dst  = (o_opmode == 3'b001);                       // dest field selects An
    assign c_move_byte  = (o_move_size == 2'b00);

    // For MOVE/MOVEA, the destination EA mode and register are encoded in the upper half
    // of the opcode: bits[8:6] = destination mode, bits[11:9] = destination register.
    assign o_move_dest_mode = o_opmode;                               // bits[8:6]
    assign o_move_dest_reg  = o_reg9;                                 // bits[11:9]

    assign o_is_movea   = c_move_group && c_movea_dst && !c_move_byte;
    assign o_is_move    = c_move_group && !c_movea_dst;

    assign o_is_moveq    = (o_line == 4'b0111) && (i_opcode[8] == 1'b0);
    assign o_moveq_data  = i_opcode[7:0];

    // Bit Manipulation/MOVEP/Immediate (line 0). opcode[8] splits the line in two:
    // 0 = an immediate operation selected by o_reg9 (000=ORI,001=ANDI,010=SUBI,
    //     011=ADDI,100=static BTST/BCHG/BCLR/BSET,101=EORI,110=CMPI,111=unassigned on
    //     the 68000 -- reserved for 68020 MOVES/CAS2, illegal here); size=11 is
    //     likewise reserved on the 68000 (68020 CAS) for every immediate op except the
    //     static bit ops, which use the same two bits to select BTST/BCHG/BCLR/BSET
    //     instead of a size. ORI/ANDI/EORI additionally special-case the literal
    //     EA encoding (mode=111,reg=100): byte-size there is the CCR form, word-size
    //     is the SR form.
    // 1 = MOVEP when the EA mode field reads as An-indirect-plus-displacement
    //     (mode=001, the one EA mode never legal as a bit-op destination), else a
    //     dynamic BTST/BCHG/BCLR/BSET with the bit number in the o_reg9 data register.
    assign c_line0    = (o_line == 4'b0000);
    assign c_bit8     = i_opcode[8];
    assign c_size     = i_opcode[7:6];
    assign c_ccrsr_ea = (o_ea_mode == 3'b111) && (o_ea_reg == 3'b100);
    assign c_movep_ea = (o_ea_mode == 3'b001);

    assign o_is_ori_ccr = c_line0 && !c_bit8 && (o_reg9 == 3'b000) && (c_size == 2'b00) && c_ccrsr_ea;
    assign o_is_ori_sr  = c_line0 && !c_bit8 && (o_reg9 == 3'b000) && (c_size == 2'b01) && c_ccrsr_ea;
    assign o_is_ori     = c_line0 && !c_bit8 && (o_reg9 == 3'b000) && (c_size != 2'b11)
                          && !o_is_ori_ccr && !o_is_ori_sr;

    assign o_is_andi_ccr = c_line0 && !c_bit8 && (o_reg9 == 3'b001) && (c_size == 2'b00) && c_ccrsr_ea;
    assign o_is_andi_sr  = c_line0 && !c_bit8 && (o_reg9 == 3'b001) && (c_size == 2'b01) && c_ccrsr_ea;
    assign o_is_andi     = c_line0 && !c_bit8 && (o_reg9 == 3'b001) && (c_size != 2'b11)
                           && !o_is_andi_ccr && !o_is_andi_sr;

    assign o_is_subi = c_line0 && !c_bit8 && (o_reg9 == 3'b010) && (c_size != 2'b11);
    assign o_is_addi = c_line0 && !c_bit8 && (o_reg9 == 3'b011) && (c_size != 2'b11);

    assign o_is_eori_ccr = c_line0 && !c_bit8 && (o_reg9 == 3'b101) && (c_size == 2'b00) && c_ccrsr_ea;
    assign o_is_eori_sr  = c_line0 && !c_bit8 && (o_reg9 == 3'b101) && (c_size == 2'b01) && c_ccrsr_ea;
    assign o_is_eori     = c_line0 && !c_bit8 && (o_reg9 == 3'b101) && (c_size != 2'b11)
                           && !o_is_eori_ccr && !o_is_eori_sr;

    assign o_is_cmpi = c_line0 && !c_bit8 && (o_reg9 == 3'b110) && (c_size != 2'b11);

    assign o_bit_dynamic = c_bit8 && !c_movep_ea;
    assign o_is_btst = c_line0 && ((!c_bit8 && (o_reg9 == 3'b100)) || o_bit_dynamic) && (c_size == 2'b00);
    assign o_is_bchg = c_line0 && ((!c_bit8 && (o_reg9 == 3'b100)) || o_bit_dynamic) && (c_size == 2'b01);
    assign o_is_bclr = c_line0 && ((!c_bit8 && (o_reg9 == 3'b100)) || o_bit_dynamic) && (c_size == 2'b10);
    assign o_is_bset = c_line0 && ((!c_bit8 && (o_reg9 == 3'b100)) || o_bit_dynamic) && (c_size == 2'b11);

    assign o_is_movep = c_line0 && c_bit8 && c_movep_ea;

    // ADDQ/SUBQ/Scc/DBcc (line 5). o_opmode[1:0] (opcode[7:6]) splits the line: the
    // reserved value 11 is entirely claimed by Scc/DBcc (condition-coded, via o_cond),
    // never by ADDQ/SUBQ (whose own size field can only be byte/word/long), so there
    // is no illegal gap. Within the size=11 branch, the one EA mode that can never be
    // a legal Scc destination (mode=001, address-register direct) is repurposed as
    // DBcc, with o_ea_reg giving the loop-counter Dn.
    assign o_is_addq = (o_line == 4'b0101) && (o_opmode[1:0] != 2'b11) && !o_opmode[2];
    assign o_is_subq = (o_line == 4'b0101) && (o_opmode[1:0] != 2'b11) &&  o_opmode[2];
    assign o_is_dbcc = (o_line == 4'b0101) && (o_opmode[1:0] == 2'b11) && (o_ea_mode == 3'b001);
    assign o_is_scc  = (o_line == 4'b0101) && (o_opmode[1:0] == 2'b11) && (o_ea_mode != 3'b001);

    // OR/DIVU/DIVS/SBCD (line 8). o_opmode's MSB (opcode[8]) is the OR direction
    // (0=<ea>+Dn->Dn, 1=Dn+<ea>-><ea>); the low two bits are the OR size (00/01/10)
    // except at opmode=011 (DIVU.W) and opmode=111 (DIVS.W), which use that opmode
    // space instead since OR has no address-register form to put there. Within the
    // write-back opmodes (100/101/110), a Dn- or An-direct EA is always redundant or
    // illegal for OR itself (the ea->Dn form already covers Dn,Dn; An can never be a
    // byte/word/long OR destination) -- SBCD claims that slot at the byte opmode
    // (100), and it is simply illegal at word/long (101/110), where the 68020 puts
    // PACK/UNPK instead.
    assign c_line8          = (o_line == 4'b1000);
    assign c_or_carveout_ea = (o_ea_mode == 3'b000) || (o_ea_mode == 3'b001);

    assign o_is_divu = c_line8 && (o_opmode == 3'b011);
    assign o_is_divs = c_line8 && (o_opmode == 3'b111);
    assign o_is_sbcd = c_line8 && (o_opmode == 3'b100) && c_or_carveout_ea;
    assign o_is_or   = c_line8 && (o_opmode != 3'b011) && (o_opmode != 3'b111)
                       && !(o_opmode[2] && c_or_carveout_ea);

    // SUB/SUBA/SUBX (line 9). Structurally identical to line 8's OR/DIVU/DIVS/SBCD
    // split, except SUB has an address-register form (SUBA, opmode 011/word and
    // 111/long -- the same two opmode values OR spent on DIVU/DIVS) and SUBX claims
    // the Dn/An-direct write-back slot at all three sizes (byte/word/long), so unlike
    // line 8 there is no leftover illegal encoding here.
    assign c_line9           = (o_line == 4'b1001);
    assign c_sub_carveout_ea = (o_ea_mode == 3'b000) || (o_ea_mode == 3'b001);

    assign o_is_suba = c_line9 && (o_opmode[1:0] == 2'b11);
    assign o_is_subx = c_line9 && o_opmode[2] && (o_opmode[1:0] != 2'b11) && c_sub_carveout_ea;
    assign o_is_sub  = c_line9 && (o_opmode[1:0] != 2'b11)
                       && !(o_opmode[2] && c_sub_carveout_ea);

    // ADD/ADDA/ADDX (line D). Structurally identical to line 9's SUB/SUBA/SUBX split.
    assign c_lineD           = (o_line == 4'b1101);
    assign c_add_carveout_ea = (o_ea_mode == 3'b000) || (o_ea_mode == 3'b001);

    assign o_is_adda = c_lineD && (o_opmode[1:0] == 2'b11);
    assign o_is_addx = c_lineD && o_opmode[2] && (o_opmode[1:0] != 2'b11) && c_add_carveout_ea;
    assign o_is_add  = c_lineD && (o_opmode[1:0] != 2'b11)
                       && !(o_opmode[2] && c_add_carveout_ea);

    // AND/MULU/MULS/ABCD/EXG (line C). Shares line 8/9/D's write-back-opmode
    // structure (byte/word/long at opmode 100/101/110, a Dn/An-direct EA always being
    // redundant or illegal for AND itself), and MULU/MULS claim the same opmode=011/
    // 111 slots that OR spent on DIVU/DIVS. Unlike line 8, though, all three
    // write-back opmodes have a claimant: ABCD takes the byte opmode (100) exactly as
    // SBCD does on line 8; EXG takes two of the three forms at the word opmode (101,
    // Dx,Dy at ea_mode=000 and Ax,Ay at ea_mode=001) and one at the long opmode (110,
    // Dx,Ay at ea_mode=001) -- leaving opmode=110 with ea_mode=000 ("AND.L Dn,Dn",
    // already redundant with the ea->Dn form and not claimed by any EXG form) as the
    // one genuinely illegal encoding in this line.
    assign c_lineC          = (o_line == 4'b1100);
    assign c_and_carveout_ea = (o_ea_mode == 3'b000) || (o_ea_mode == 3'b001);

    assign o_is_mulu   = c_lineC && (o_opmode == 3'b011);
    assign o_is_muls   = c_lineC && (o_opmode == 3'b111);
    assign o_is_abcd   = c_lineC && (o_opmode == 3'b100) && c_and_carveout_ea;
    assign o_is_exg_dd = c_lineC && (o_opmode == 3'b101) && (o_ea_mode == 3'b000);
    assign o_is_exg_aa = c_lineC && (o_opmode == 3'b101) && (o_ea_mode == 3'b001);
    assign o_is_exg_da = c_lineC && (o_opmode == 3'b110) && (o_ea_mode == 3'b001);
    assign o_is_and    = c_lineC && (o_opmode != 3'b011) && (o_opmode != 3'b111)
                         && !(o_opmode[2] && c_and_carveout_ea);

    // CMP/CMPA/EOR/CMPM (line B). Same opmode shape as lines 8/9/C/D, but EOR (unlike
    // OR/SUB/ADD/AND) has no ea->Dn form at all, so a Dn-direct write-back destination
    // ("EOR Dn,Dn") is never redundant -- only the An-direct destination is
    // structurally unavailable (An can't be an EOR target), and CMPM claims exactly
    // that one slot at every size, leaving no illegal gap in this line.
    assign c_lineB   = (o_line == 4'b1011);
    assign c_cmpm_ea = (o_ea_mode == 3'b001);

    assign o_is_cmpa = c_lineB && (o_opmode[1:0] == 2'b11);
    assign o_is_cmpm = c_lineB && o_opmode[2] && (o_opmode[1:0] != 2'b11) && c_cmpm_ea;
    assign o_is_eor  = c_lineB && o_opmode[2] && (o_opmode[1:0] != 2'b11) && !c_cmpm_ea;
    assign o_is_cmp  = c_lineB && !o_opmode[2] && (o_opmode[1:0] != 2'b11);

    // ASx/LSx/ROXx/ROx (line E). opcode[7:6] (o_opmode[1:0]) splits the line exactly
    // as it does on line 5: value 11 is entirely claimed by an unrelated alternate
    // form (there, Scc/DBcc; here, the single-bit memory-shift form) rather than
    // being a fourth register-shift size, so there is no size-11 gap. Within that
    // memory-shift space, opcode[11] (o_reg9[2]) further splits it: 0 is the real
    // 68000 memory-shift/rotate instructions (word-only, always by one bit, operating
    // on any memory-alterable EA), and 1 is the 68020-only bit-field instruction
    // family, illegal on this 68000-only core. The four operations (AS/LS/ROX/RO)
    // share the same two-bit selector value in both forms, just at different bit
    // positions, since the memory form has no size field to make room for it at the
    // register form's location.
    assign c_lineE          = (o_line == 4'b1110);
    assign c_shift_mem_form = (o_opmode[1:0] == 2'b11) && !o_reg9[2];
    assign c_bitfield       = (o_opmode[1:0] == 2'b11) &&  o_reg9[2];
    assign c_shift_op       = c_shift_mem_form ? o_reg9[1:0] : o_ea_mode[1:0];

    assign o_shift_mem = c_shift_mem_form;
    assign o_shift_ir  = i_opcode[5];

    assign o_is_as  = c_lineE && !c_bitfield && (c_shift_op == 2'b00);
    assign o_is_ls  = c_lineE && !c_bitfield && (c_shift_op == 2'b01);
    assign o_is_rox = c_lineE && !c_bitfield && (c_shift_op == 2'b10);
    assign o_is_ro  = c_lineE && !c_bitfield && (c_shift_op == 2'b11);

    // Miscellaneous (line 4). opcode[8] (o_opmode[2]) is the primary split.
    //
    // opcode[8]=0: reg9 selects among four sub-families.
    //   reg9 in {000,001,010,011,101}: NEGX/CLR/NEG/NOT/TST (size 00/01/10), each with
    //     a companion at the reserved size=11: NEGX->MOVE-from-SR, CLR->MOVE-from-CCR
    //     (68010+, illegal here), NEG->MOVE-to-CCR, NOT->MOVE-to-SR, TST->TAS (with the
    //     one EA value TAS can never target -- mode=111,reg=100 -- repurposed as the
    //     explicit ILLEGAL instruction, $4AFC).
    //   reg9=100: NBCD (opmode=000), SWAP/PEA (opmode=001, split by EA exactly like
    //     line C's ABCD/EXG carve-outs: ea=Dn-direct is SWAP, ea=An-direct is the
    //     68010+ BKPT (illegal here), anything else is PEA), and EXT/MOVEM (opmode=010
    //     word / 011 long, split by EA: Dn-direct is EXT, anything else is MOVEM
    //     register-to-memory).
    //   reg9=110: EXT/MOVEM's opmode values (010/011) are MOVEM memory-to-register
    //     unconditionally (there is no EXT form here); opmode 000/001 are unclaimed
    //     68020-only encodings, illegal on this 68000-only core.
    //   reg9=111: the TRAP/LINK/UNLK/MOVE-USP/RESET/NOP/STOP/RTE/RTS/TRAPV/RTR/JSR/JMP
    //     cluster, decoded entirely from the low byte (o_disp8).
    //
    // opcode[8]=1: for every reg9 value (0-7), opmode=110 is CHK.W (Dn=reg9) and
    //   opmode=111 is LEA (An=reg9) -- except reg9=100 with a Dn-direct EA, which would
    //   otherwise be the nonsensical "LEA A4,A4" and is EXTB.L instead (mirroring how
    //   line C's EXG carves register-pair forms out of AND's otherwise-redundant
    //   Dn/An-direct write-back slots). opmode=100 is CHK.L (68020+, illegal) and
    //   opmode=101 is unclaimed, illegal.
    assign c_line4    = (o_line == 4'b0100);
    assign c_reg9_100 = (o_reg9 == 3'b100);
    assign c_reg9_110 = (o_reg9 == 3'b110);
    assign c_reg9_111 = (o_reg9 == 3'b111);
    assign c_misc_size11    = (o_opmode[1:0] == 2'b11);
    assign c_tas_illegal_ea = (o_ea_mode == 3'b111) && (o_ea_reg == 3'b100);
    assign c_ext_ea         = (o_ea_mode == 3'b000);

    assign o_is_negx          = c_line4 && !o_opmode[2] && (o_reg9 == 3'b000) && !c_misc_size11;
    assign o_is_move_from_sr  = c_line4 && !o_opmode[2] && (o_reg9 == 3'b000) &&  c_misc_size11;
    assign o_is_clr           = c_line4 && !o_opmode[2] && (o_reg9 == 3'b001) && !c_misc_size11;
    assign o_is_neg           = c_line4 && !o_opmode[2] && (o_reg9 == 3'b010) && !c_misc_size11;
    assign o_is_move_to_ccr   = c_line4 && !o_opmode[2] && (o_reg9 == 3'b010) &&  c_misc_size11;
    assign o_is_not           = c_line4 && !o_opmode[2] && (o_reg9 == 3'b011) && !c_misc_size11;
    assign o_is_move_to_sr    = c_line4 && !o_opmode[2] && (o_reg9 == 3'b011) &&  c_misc_size11;
    assign o_is_tst           = c_line4 && !o_opmode[2] && (o_reg9 == 3'b101) && !c_misc_size11;
    assign o_is_tas           = c_line4 && !o_opmode[2] && (o_reg9 == 3'b101) &&  c_misc_size11
                               && !c_tas_illegal_ea;
    assign o_is_illegal_instr = c_line4 && !o_opmode[2] && (o_reg9 == 3'b101) &&  c_misc_size11
                               && c_tas_illegal_ea;

    assign o_is_nbcd = c_line4 && !o_opmode[2] && c_reg9_100 && (o_opmode == 3'b000);
    assign o_is_swap = c_line4 && !o_opmode[2] && c_reg9_100 && (o_opmode == 3'b001)
                      && (o_ea_mode == 3'b000);
    assign o_is_pea  = c_line4 && !o_opmode[2] && c_reg9_100 && (o_opmode == 3'b001)
                      && (o_ea_mode != 3'b000) && (o_ea_mode != 3'b001);

    assign o_is_ext   = c_line4 && !o_opmode[2] && c_reg9_100
                       && (o_opmode == 3'b010 || o_opmode == 3'b011) && c_ext_ea;
    assign o_is_movem = c_line4 && !o_opmode[2] && (c_reg9_100 || c_reg9_110)
                       && (o_opmode == 3'b010 || o_opmode == 3'b011)
                       && !(c_reg9_100 && c_ext_ea);

    assign o_is_trap      = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:4] == 4'h4);
    assign o_is_link      = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:3] == 5'b01010);
    assign o_is_unlk      = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:3] == 5'b01011);
    assign o_is_move_usp  = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:4] == 4'h6);
    assign o_is_reset     = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h70);
    assign o_is_nop       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h71);
    assign o_is_stop      = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h72);
    assign o_is_rte       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h73);
    assign o_is_rts       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h75);
    assign o_is_trapv     = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h76);
    assign o_is_rtr       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8 == 8'h77);
    assign o_is_jsr       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:6] == 2'b10);
    assign o_is_jmp       = c_line4 && !o_opmode[2] && c_reg9_111 && (o_disp8[7:6] == 2'b11);

    assign o_is_extb = c_line4 && o_opmode[2] && (o_opmode == 3'b111) && c_reg9_100 && c_ext_ea;
    assign o_is_lea  = c_line4 && o_opmode[2] && (o_opmode == 3'b111)
                      && !(c_reg9_100 && c_ext_ea);
    assign o_is_chk  = c_line4 && o_opmode[2] && (o_opmode == 3'b110);

    // Bcc/BSR/BRA (line 6): the full line, condition-code-selected. Condition 0000 is
    // the unconditional BRA and 0001 is BSR; every other condition (0010-1111) is a
    // true 2-way conditional branch. The 8-bit displacement in the operation word
    // (o_disp8) is $00 when a 16-bit extension-word displacement follows -- fetching
    // that word is the control unit's job (Gate 9), not this decoder's.
    assign o_is_bra      = (o_line == 4'b0110) && (o_cond == 4'h0);
    assign o_is_bsr      = (o_line == 4'b0110) && (o_cond == 4'h1);
    assign o_is_bcc      = (o_line == 4'b0110) && (o_cond >= 4'h2);

    // Illegal: the two permanently-unassigned lines, plus the undefined encodings
    // already resolvable at this gate: MOVE.B with an address-register destination has
    // no byte-sized An target; MOVEQ's line 7 requires opcode[8]=0; line 0's reg9=111
    // is unassigned on the 68000 (68020 MOVES/CAS2 live there); every immediate op
    // other than the static bit ops reserves size=11 (68020 CAS); line 8's word/long
    // write-back opmodes (101/110) with a Dn- or An-direct EA are unassigned on the
    // 68000 (68020 PACK/UNPK live there; the analogous byte opmode is SBCD, not
    // illegal); line C's long write-back opmode (110) with a Dn-direct EA is
    // unclaimed by AND (redundant with the ea->Dn form) and by EXG (which only takes
    // ea_mode=001 there, for Dx,Ay); line E's bit-field-instruction encoding
    // (opcode[7:6]=11 with opcode[11]=1) is a 68020-only extension, illegal on this
    // 68000-only core; and line 4's several 68010+/68020+-only or genuinely unclaimed
    // slots: MOVE-from-CCR (reg9=001, size=11), BKPT (reg9=100, opmode=001,
    // ea_mode=001), the unclaimed reg9=110 opmode=000/001 pair, the entirely unclaimed
    // low byte $00-$3F plus RTD ($74) and MOVEC ($7A-$7B) and the remaining unclaimed
    // low-byte values within the reg9=111 cluster, and CHK.L plus the unclaimed
    // opmode=101 (opcode[8]=1, for every reg9 value). Every other still-undecoded
    // line is left unclassified here rather than folded into "illegal"; it grows to
    // cover more of the map as later gates decode those instructions.
    assign o_illegal = (o_line == 4'hA) || (o_line == 4'hF)
                      || (c_move_group && c_movea_dst && c_move_byte)
                      || (o_line == 4'b0111 && i_opcode[8] == 1'b1)
                      || (c_line0 && !c_bit8 && (o_reg9 == 3'b111))
                      || (c_line0 && !c_bit8 && (o_reg9 != 3'b100) && (c_size == 2'b11))
                      || (c_line8 && (o_opmode == 3'b101 || o_opmode == 3'b110) && c_or_carveout_ea)
                      || (c_lineC && (o_opmode == 3'b110) && (o_ea_mode == 3'b000))
                      || (c_lineE && c_bitfield)
                      || (c_line4 && !o_opmode[2] && (o_reg9 == 3'b001) && c_misc_size11)
                      || (c_line4 && !o_opmode[2] && c_reg9_100 && (o_opmode == 3'b001)
                          && (o_ea_mode == 3'b001))
                      || (c_line4 && !o_opmode[2] && c_reg9_110 && (o_opmode == 3'b000 || o_opmode == 3'b001))
                      || (c_line4 && !o_opmode[2] && c_reg9_111
                          && ((o_disp8[7:6] == 2'b00) || o_disp8 == 8'h74
                              || (o_disp8 >= 8'h78 && o_disp8 <= 8'h7F)))
                      || (c_line4 && o_opmode[2] && (o_opmode == 3'b100 || o_opmode == 3'b101));

endmodule : mot_68000_decoder
`default_nettype wire
