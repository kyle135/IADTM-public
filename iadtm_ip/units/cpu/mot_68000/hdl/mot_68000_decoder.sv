//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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
//      MOVE/MOVEA (lines 1-3), MOVEQ (line 7), and Bcc/BSR/BRA (line 6, the entire
//      line -- condition 0000 is BRA and 0001 is BSR, with 0010-1111 covering the
//      remaining 14 true conditional branches; there is no illegal encoding in this
//      line). The two permanently unassigned lines (Line A, Line F) are flagged
//      illegal. Every other line is left undecoded here and picked up incrementally as
//      Gates 4-7 implement the instructions that live there.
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
    // MOVE / MOVEA (lines 1-3)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_is_move,              // MOVE (destination is Dn or memory)
    output logic         o_is_movea,             // MOVEA (destination is An; no CCR update)
    output logic [  1:0] o_move_size,            // 00=byte, 01=word, 10=long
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

    assign o_is_movea   = c_move_group && c_movea_dst && !c_move_byte;
    assign o_is_move    = c_move_group && !c_movea_dst;

    assign o_is_moveq    = (o_line == 4'b0111) && (i_opcode[8] == 1'b0);
    assign o_moveq_data  = i_opcode[7:0];

    // Bcc/BSR/BRA (line 6): the full line, condition-code-selected. Condition 0000 is
    // the unconditional BRA and 0001 is BSR; every other condition (0010-1111) is a
    // true 2-way conditional branch. The 8-bit displacement in the operation word
    // (o_disp8) is $00 when a 16-bit extension-word displacement follows -- fetching
    // that word is the control unit's job (Gate 9), not this decoder's.
    assign o_is_bra      = (o_line == 4'b0110) && (o_cond == 4'h0);
    assign o_is_bsr      = (o_line == 4'b0110) && (o_cond == 4'h1);
    assign o_is_bcc      = (o_line == 4'b0110) && (o_cond >= 4'h2);

    // Illegal: the two permanently-unassigned lines, plus the two undefined encodings
    // already resolvable at this gate (MOVE.B with an address-register destination has
    // no byte-sized An target, and MOVEQ's line 7 requires opcode[8]=0). Every other
    // still-undecoded line is left unclassified here rather than folded into "illegal";
    // it grows to cover more of the map as later gates decode those instructions.
    assign o_illegal = (o_line == 4'hA) || (o_line == 4'hF)
                      || (c_move_group && c_movea_dst && c_move_byte)
                      || (o_line == 4'b0111 && i_opcode[8] == 1'b1);

endmodule : mot_68000_decoder
`default_nettype wire
