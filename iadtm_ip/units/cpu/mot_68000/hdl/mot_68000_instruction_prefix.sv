//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_instruction_prefix.sv
//  Module:      mot_68000_instruction_prefix
//  Description:
//      Atomic commit register for a bus-fetched 68000 instruction prefix. Opcode and up
//      to four extension words are captured together only when the fetch controller
//      asserts i_valid. The associated instruction length and next PC are captured in
//      the same event so execution cannot observe mixed words or advance the PC early.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_instruction_prefix
(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ce,
    input  wire        i_valid,
    input  wire        i_err,
    input  wire [15:0] i_opcode,
    input  wire [15:0] i_ext1,
    input  wire [15:0] i_ext2,
    input  wire [15:0] i_ext3,
    input  wire [15:0] i_ext4,
    input  wire [ 2:0] i_instruction_words,
    input  wire [31:0] i_next_pc,
    output logic        o_valid,
    output logic        o_err,
    output logic [15:0] o_opcode,
    output logic [15:0] o_ext1,
    output logic [15:0] o_ext2,
    output logic [15:0] o_ext3,
    output logic [15:0] o_ext4,
    output logic [ 2:0] o_instruction_words,
    output logic [31:0] o_next_pc
);

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_valid <= 1'b0;
            o_err <= 1'b0;
            o_opcode <= 16'd0;
            o_ext1 <= 16'd0;
            o_ext2 <= 16'd0;
            o_ext3 <= 16'd0;
            o_ext4 <= 16'd0;
            o_instruction_words <= 3'd0;
            o_next_pc <= 32'd0;
        end else if (i_ce) begin
            o_valid <= 1'b0;
            o_err <= 1'b0;
            if (i_err) begin
                o_err <= 1'b1;
            end else if (i_valid) begin
                o_valid <= 1'b1;
                o_opcode <= i_opcode;
                o_ext1 <= i_ext1;
                o_ext2 <= i_ext2;
                o_ext3 <= i_ext3;
                o_ext4 <= i_ext4;
                o_instruction_words <= i_instruction_words;
                o_next_pc <= i_next_pc;
            end
        end
    end
endmodule : mot_68000_instruction_prefix
`default_nettype wire
