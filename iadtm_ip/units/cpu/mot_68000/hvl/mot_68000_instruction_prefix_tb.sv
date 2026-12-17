// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_instruction_prefix_tb;
    logic clk;
    logic rst_n;
    logic valid;
    logic error;
    logic [15:0] opcode;
    logic [15:0] ext1;
    logic [15:0] ext2;
    logic [2:0] instruction_words;
    logic [31:0] next_pc;
    logic committed_valid;
    logic committed_error;
    logic [15:0] committed_opcode;
    logic [15:0] committed_ext1;
    logic [15:0] committed_ext2;
    logic [2:0] committed_words;
    logic [31:0] committed_next_pc;

    mot_68000_instruction_prefix dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( 1'b1 ), .i_valid ( valid ), .i_err ( error ),
        .i_opcode ( opcode ), .i_ext1 ( ext1 ), .i_ext2 ( ext2 ),
        .i_instruction_words ( instruction_words ), .i_next_pc ( next_pc ),
        .o_valid ( committed_valid ), .o_err ( committed_error ),
        .o_opcode ( committed_opcode ), .o_ext1 ( committed_ext1 ),
        .o_ext2 ( committed_ext2 ), .o_instruction_words ( committed_words ),
        .o_next_pc ( committed_next_pc )
    );

    initial begin clk = 1'b0; forever #5 clk = ~clk; end

    initial begin
        rst_n = 1'b0; valid = 1'b0; error = 1'b0;
        opcode = 16'h4EB9; ext1 = 16'h0000; ext2 = 16'h0120;
        instruction_words = 3'd3; next_pc = 32'h00000106;
        @(posedge clk); #1; rst_n = 1'b1;
        valid = 1'b1; @(posedge clk); #1; valid = 1'b0;
        if (!committed_valid || committed_error || committed_opcode !== 16'h4EB9 ||
            committed_ext1 !== 16'h0000 || committed_ext2 !== 16'h0120 ||
            committed_words !== 3'd3 || committed_next_pc !== 32'h00000106)
            $fatal(1, "atomic prefix commit mismatch");
        @(posedge clk); #1;
        if (committed_valid || committed_error) $fatal(1, "commit pulse was not one cycle");
        error = 1'b1; @(posedge clk); #1; error = 1'b0;
        if (committed_valid || !committed_error || committed_opcode !== 16'h4EB9)
            $fatal(1, "error did not suppress validity or preserve prefix");
        $display("[mot_68000_instruction_prefix_tb] PASS: atomic prefix commit and error suppression");
        $finish;
    end
endmodule : mot_68000_instruction_prefix_tb
`default_nettype wire
