//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_branch_unit.sv
//  Module:      mot_68000_branch_unit
//  Description:
//      Combinational branch-target generator for Bcc/BRA/BSR and DBcc. Bcc/BRA/BSR use
//      the operation word's low byte (o_disp8) as an 8-bit signed displacement unless
//      that byte is exactly 0, in which case a 16-bit extension word supplies the
//      displacement instead (the 68000 has no 32-bit branch-displacement form -- that is
//      68020-only, selected there by a 0xFF byte, which this core does not implement).
//      DBcc has no byte-displacement form at all; it always consumes a 16-bit extension
//      word. Both add their signed displacement to i_base_pc, which the caller must set
//      to the address of the word immediately after the operation word (i.e. where the
//      displacement extension word would live, whether or not this mode actually reads
//      one) -- not the address of the opcode itself. Purely combinational: it performs
//      no register-file, PC-write, or bus access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_branch_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Address width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_base_pc,              // Address of the word after the opcode
    input  wire  [  7:0] i_disp8,                // Bcc/BRA/BSR low-byte displacement
    input  wire  [ 15:0] i_ext_disp16,           // 16-bit displacement extension word
    input  wire          i_is_branch,            // 1=Bcc/BRA/BSR; excludes unrelated opcodes
    input  wire          i_is_dbcc,              // 1=DBcc (always word-only displacement)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_target,               // i_base_pc + sign-extended displacement
    output logic          o_uses_ext_word,        // 1 if i_ext_disp16 is the one consumed
    output logic          o_illegal               // 68020-only long displacement encoding
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic         c_word_form;                    // 1 selects the 16-bit displacement
    logic         c_long_form;                    // 1 selects unsupported 68020 long form
    logic [D-1:0] c_disp8_ext;                     // Sign-extended 8-bit displacement
    logic [D-1:0] c_disp16_ext;                    // Sign-extended 16-bit displacement

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_word_form  = i_is_dbcc || (i_disp8 == 8'h00);
    assign c_long_form  = i_is_branch && !i_is_dbcc && (i_disp8 == 8'hFF);
    assign c_disp8_ext  = {{(D-8){i_disp8[7]}}, i_disp8};
    assign c_disp16_ext = {{(D-16){i_ext_disp16[15]}}, i_ext_disp16};

    assign o_uses_ext_word = c_word_form;
    assign o_illegal = c_long_form;
    assign o_target = c_long_form ? i_base_pc
                    : i_base_pc + (c_word_form ? c_disp16_ext : c_disp8_ext);

endmodule : mot_68000_branch_unit
`default_nettype wire
