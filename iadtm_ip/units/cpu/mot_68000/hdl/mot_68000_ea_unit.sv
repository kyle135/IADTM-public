//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_ea_unit.sv
//  Module:      mot_68000_ea_unit
//  Description:
//      Effective-address generator for the 68000's 14 addressing modes (single-EA
//      mode/register field from the decoder, plus the mode-111 sub-register field for
//      absolute/PC-relative/immediate). Purely combinational: it classifies the mode as
//      register-direct, memory-referencing, or immediate, computes the memory effective
//      address from the already-fetched register file / PC and up to two extension
//      words, and reports the pre-decrement/post-increment adjustment and the extension
//      word count the fetch sequencer must supply -- it does not perform the bus cycles
//      or apply the register adjustment itself (Gate 9's bus sequencer drives both).
//      The brief (word) index-extension format is the only one implemented. A 68000
//      ignores bits 10-8 of the extension word (the 68020's scale and full-format
//      bits), so they do not make it illegal (until 2026-12-10 they did, which the
//      SingleStepTests vectors caught); the three permanently reserved mode-111
//      sub-registers (101-111) are flagged illegal. The index register itself is sign-extended
//      from its low word or taken at full width per the brief extension word's
//      word/long bit (bit 11). Verified against 17 hand-computed directed cases
//      (one per addressing mode plus the illegal/reserved encodings) with an Icarus
//      Verilog testbench, not yet checked in -- no `hvl/` baseline lands until Gate 10.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_ea_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Register / address width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs — decoded fields                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  2:0] i_ea_mode,              // Single-EA mode field: opcode[5:3]
    input  wire  [  2:0] i_ea_reg,               // Single-EA register field: opcode[2:0]
    input  wire  [  1:0] i_size,                 // Operand size: 00=byte, 01=word, 10=long
    //------------------------------------------//---------------------------------------
    // Inputs — register file / PC              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_reg_d [0:7],          // D0-D7 (index register candidates)
    input  wire  [D-1:0] i_reg_a [0:6],          // A0-A6 (base / index register candidates)
    input  wire  [D-1:0] i_a7,                   // Banked A7 (USP or SSP per SR[S])
    input  wire  [D-1:0] i_pc,                   // PC of the first extension word used here
    //------------------------------------------//---------------------------------------
    // Inputs — extension words (already fetched)// Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 15:0] i_ext1,                 // First extension word
    input  wire  [ 15:0] i_ext2,                 // Second extension word (long absolute)
    //------------------------------------------//---------------------------------------
    // Outputs — operand location                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_is_dn_direct,        // Operand is Dn (i_ea_reg selects it)
    output logic          o_is_an_direct,        // Operand is An (i_ea_reg selects it)
    output logic          o_is_memory,           // Operand lives at o_ea in memory
    output logic          o_is_immediate,        // Operand is the extension-word literal
    //------------------------------------------//---------------------------------------
    // Outputs — memory effective address        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_ea,                  // Computed effective address
    //------------------------------------------//---------------------------------------
    // Outputs — autoincrement/decrement         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_predec,              // -(An): decrement An before the access
    output logic          o_postinc,             // (An)+: increment An after the access
    output logic [D-1:0] o_adjust,              // Signed byte count to add/subtract at An
    //------------------------------------------//---------------------------------------
    // Outputs — sequencing hints                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [  1:0] o_num_ext_words,        // Extension words this mode consumes (0-2)
    output logic          o_illegal              // i_ea_mode/i_ea_reg is not a valid EA
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [D-1:0] c_base;                        // Base register value (An or PC)
    logic [D-1:0] c_disp16;                      // Sign-extended 16-bit displacement
    logic [D-1:0] c_disp8;                       // Sign-extended 8-bit brief displacement
    logic [D-1:0] c_index_raw;                    // Selected index register, full width
    logic [D-1:0] c_index;                       // Index value after brief word/long extend
    logic         c_brief_bad;                   // Full-format or scaled brief extension word
    logic [D-1:0] c_byte_adj;                    // Byte-size adjust (2 for A7, else 1)
    logic [D-1:0] c_adjust;                      // (An)+/-(An) step for i_size

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_disp16    = {{(D-16){i_ext1[15]}}, i_ext1};
    assign c_disp8     = {{(D-8){i_ext1[7]}}, i_ext1[7:0]};
    assign c_brief_bad = 1'b0;                  // the 68000 ignores extension bits 10-8
    assign c_byte_adj  = (i_ea_reg == 3'b111) ? D'(2) : D'(1);
    // Kept outside EA_DECODE so that block never reads one of its own outputs (a
    // block that does can re-trigger itself forever in an event-driven simulator).
    assign c_adjust    = (i_size == 2'b00) ? c_byte_adj
                       : (i_size == 2'b01) ? D'(2) : D'(4);

    assign c_base     = (i_ea_reg == 3'b111) ? i_a7 : i_reg_a[i_ea_reg];
    assign c_index_raw = i_ext1[15]
                        ? ((i_ext1[14:12] == 3'b111) ? i_a7 : i_reg_a[i_ext1[14:12]])
                        : i_reg_d[i_ext1[14:12]];
    // Brief extension word bit 11: 0=sign-extend the index register's low word, 1=long
    assign c_index = i_ext1[11] ? c_index_raw : {{(D-16){c_index_raw[15]}}, c_index_raw[15:0]};

    // always @* rather than always_comb: with three EA-unit instances feeding
    // always_comb logic in mot_68000.sv, Icarus 11 re-triggers these blocks forever
    // within a single time step (a simulator scheduling fault -- there is no
    // combinational loop; Verilator and synthesis see identical logic either way).
    always @* begin : EA_DECODE
        o_is_dn_direct   = 1'b0;
        o_is_an_direct   = 1'b0;
        o_is_memory      = 1'b0;
        o_is_immediate   = 1'b0;
        o_ea             = '0;
        o_predec         = 1'b0;
        o_postinc        = 1'b0;
        o_adjust         = '0;
        o_num_ext_words  = 2'd0;
        o_illegal        = 1'b0;

        case (i_ea_mode)
            3'b000: o_is_dn_direct = 1'b1;                           // Dn

            3'b001: o_is_an_direct = 1'b1;                           // An

            3'b010: begin                                            // (An)
                o_is_memory = 1'b1;
                o_ea        = c_base;
            end

            3'b011: begin                                            // (An)+
                o_is_memory = 1'b1;
                o_ea        = c_base;
                o_postinc   = 1'b1;
                o_adjust    = c_adjust;
            end

            3'b100: begin                                            // -(An)
                o_is_memory = 1'b1;
                o_predec    = 1'b1;
                o_adjust    = c_adjust;
                o_ea        = c_base - c_adjust;
            end

            3'b101: begin                                            // (d16,An)
                o_is_memory     = 1'b1;
                o_ea            = c_base + c_disp16;
                o_num_ext_words = 2'd1;
            end

            3'b110: begin                                            // (d8,An,Xn)
                o_is_memory     = 1'b1;
                o_ea            = c_base + c_disp8 + c_index;
                o_num_ext_words = 2'd1;
                o_illegal       = c_brief_bad;
            end

            3'b111: begin
                case (i_ea_reg)
                    3'b000: begin                                     // (xxx).W
                        o_is_memory     = 1'b1;
                        o_ea            = c_disp16;
                        o_num_ext_words = 2'd1;
                    end

                    3'b001: begin                                     // (xxx).L
                        o_is_memory     = 1'b1;
                        o_ea            = D'({i_ext1, i_ext2});
                        o_num_ext_words = 2'd2;
                    end

                    3'b010: begin                                     // (d16,PC)
                        o_is_memory     = 1'b1;
                        o_ea            = i_pc + c_disp16;
                        o_num_ext_words = 2'd1;
                    end

                    3'b011: begin                                     // (d8,PC,Xn)
                        o_is_memory     = 1'b1;
                        o_ea            = i_pc + c_disp8 + c_index;
                        o_num_ext_words = 2'd1;
                        o_illegal       = c_brief_bad;
                    end

                    3'b100: begin                                     // #<data>
                        o_is_immediate  = 1'b1;
                        o_num_ext_words = (i_size == 2'b10) ? 2'd2 : 2'd1;
                    end

                    default: o_illegal = 1'b1;                        // 101-111: reserved
                endcase
            end

            default: o_illegal = 1'b1;
        endcase
    end : EA_DECODE

endmodule : mot_68000_ea_unit
`default_nettype wire
