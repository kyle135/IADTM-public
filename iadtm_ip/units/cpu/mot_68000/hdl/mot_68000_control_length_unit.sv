//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_control_length_unit.sv
//  Module:      mot_68000_control_length_unit
//  Description:
//      Extension-word and total-length decoder for Gate 7 program-control instructions.
//      Branches use the opcode low byte: a zero byte selects one word of displacement;
//      DBcc always consumes one displacement word. JMP/JSR use the Gate 3 EA extension
//      count. The outputs are combinational and intended to drive the fetch sequencer's
//      decode-to-extension handshake.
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
    input  wire        i_branch_illegal,
    input  wire [1:0]  i_ea_ext_words,
    output logic [1:0] o_ext_words,
    output logic [2:0] o_instruction_words,
    output logic        o_illegal
);

    always_comb begin
        o_ext_words = 2'd0;
        o_illegal = i_branch_illegal;
        if (i_is_dbcc) begin
            o_ext_words = 2'd1;
        end else if (i_is_bra || i_is_bsr || i_is_bcc) begin
            o_ext_words = (i_opcode[7:0] == 8'h00) ? 2'd1 : 2'd0;
        end else if (i_is_jmp || i_is_jsr) begin
            o_ext_words = i_ea_ext_words;
            o_illegal = (i_ea_ext_words == 2'd3);
        end
        o_instruction_words = o_illegal ? 3'd0 : {1'b0, o_ext_words} + 3'd1;
    end
endmodule : mot_68000_control_length_unit
`default_nettype wire
