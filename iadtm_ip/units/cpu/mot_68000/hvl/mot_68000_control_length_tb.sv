// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_control_length_tb;
    logic [15:0] opcode;
    logic is_bra;
    logic is_bsr;
    logic is_bcc;
    logic is_dbcc;
    logic is_jmp;
    logic is_jsr;
    logic is_lea;
    logic is_static_bitop;
    logic is_chk;
    logic is_imm_sr;
    logic branch_illegal;
    logic [1:0] ea_ext_words;
    logic [1:0] ext_words;
    logic [2:0] instruction_words;
    logic illegal;

    mot_68000_control_length_unit dut (
        .i_opcode ( opcode ),
        .i_is_bra ( is_bra ),
        .i_is_bsr ( is_bsr ),
        .i_is_bcc ( is_bcc ),
        .i_is_dbcc ( is_dbcc ),
        .i_is_jmp ( is_jmp ),
        .i_is_jsr ( is_jsr ),
        .i_is_lea ( is_lea ),
        .i_is_static_bitop ( is_static_bitop ),
        .i_is_chk ( is_chk ),
        .i_is_imm_sr ( is_imm_sr ),
        .i_is_ea_alu ( 1'b0 ),
        .i_is_ea_imm ( 1'b0 ),
        .i_ea_size ( 2'b01 ),
        .i_is_dyn_bitop ( 1'b0 ),
        .i_is_shift_mem ( 1'b0 ),
        .i_is_ea_word ( 1'b0 ),
        .i_is_ea_byte ( 1'b0 ),
        .i_is_pea ( 1'b0 ),
        .i_is_link ( 1'b0 ),
        .i_is_movem ( 1'b0 ),
        .i_is_movep ( 1'b0 ),
        .i_branch_illegal ( branch_illegal ),
        .i_ea_ext_words ( ea_ext_words ),
        .o_ext_words ( ext_words ),
        .o_instruction_words ( instruction_words ),
        .o_illegal ( illegal )
    );

    task automatic check(input logic [1:0] expected_ext,
                         input logic [2:0] expected_words,
                         input logic expected_illegal,
                         input logic [127:0] name);
        #1;
        if (ext_words !== expected_ext || instruction_words !== expected_words ||
            illegal !== expected_illegal)
            $fatal(1, "%0s ext=%b words=%b illegal=%b expected ext=%b words=%b illegal=%b",
                   name, ext_words, instruction_words, illegal, expected_ext,
                   expected_words, expected_illegal);
    endtask

    initial begin
        opcode = 16'h6006;
        is_bra = 1'b1;
        is_bsr = 1'b0;
        is_bcc = 1'b0;
        is_dbcc = 1'b0;
        is_jmp = 1'b0;
        is_jsr = 1'b0;
        is_lea = 1'b0;
        is_static_bitop = 1'b0;
        is_chk = 1'b0;
        is_imm_sr = 1'b0;
        ea_ext_words = 2'd0;
        branch_illegal = 1'b0;
        check(2'd0, 3'd1, 1'b0, "byte branch");

        opcode = 16'h6000;
        check(2'd1, 3'd2, 1'b0, "word branch");

        is_bra = 1'b0;
        is_dbcc = 1'b1;
        opcode = 16'h51C8;
        check(2'd1, 3'd2, 1'b0, "DBcc");

        is_dbcc = 1'b0;
        is_jsr = 1'b1;
        ea_ext_words = 2'd2;
        check(2'd2, 3'd3, 1'b0, "JSR absolute long");

        is_jsr = 1'b0;
        is_jmp = 1'b1;
        ea_ext_words = 2'd0;
        check(2'd0, 3'd1, 1'b0, "JMP register indirect");

        ea_ext_words = 2'd3;
        check(2'd3, 3'd0, 1'b1, "invalid EA extension count");

        // A non-branch/JMP/JSR opcode is left alone by default -- most of the opcode
        // map reuses these same bit positions for immediate data, a register pair, or
        // a condition code, none of which is a real EA.
        is_jmp = 1'b0;
        ea_ext_words = 2'd2;
        check(2'd0, 3'd1, 1'b0, "unrelated opcode ignores stale EA count");

        // LEA is the one non-JMP/JSR instruction whose single-EA field genuinely
        // selects a memory addressing mode, so it alone also consults the EA count.
        is_lea = 1'b1;
        ea_ext_words = 2'd0;
        check(2'd0, 3'd1, 1'b0, "LEA register-direct");

        ea_ext_words = 2'd1;
        check(2'd1, 3'd2, 1'b0, "LEA memory-referencing");

        // The static bit-number form of BTST/BCHG/BCLR/BSET needs one extension word
        // regardless of the EA (destination is always Dn, which needs none itself).
        is_lea = 1'b0;
        ea_ext_words = 2'd0;
        is_static_bitop = 1'b1;
        check(2'd1, 3'd2, 1'b0, "static bit-op");

        // ANDI/ORI/EORI to SR: one immediate word, whatever the (fixed) EA bits say.
        is_static_bitop = 1'b0;
        is_imm_sr = 1'b1;
        opcode = 16'h027C;
        ea_ext_words = 2'd2;
        check(2'd1, 3'd2, 1'b0, "ANDI to SR");

        // CHK follows its source EA, except that #<data> is a single word (the EA
        // count arrives sized long).
        is_imm_sr = 1'b0;
        is_chk = 1'b1;
        opcode = 16'h41BC;                // CHK #<data>,D0
        ea_ext_words = 2'd2;
        check(2'd1, 3'd2, 1'b0, "CHK immediate");
        opcode = 16'h41B9;                // CHK (xxx).L,D0
        check(2'd2, 3'd3, 1'b0, "CHK absolute long");
        opcode = 16'h41A8;                // CHK (d16,A0),D0
        ea_ext_words = 2'd1;
        check(2'd1, 3'd2, 1'b0, "CHK (d16,An)");
        opcode = 16'h4190;                // CHK (A0),D0
        ea_ext_words = 2'd0;
        check(2'd0, 3'd1, 1'b0, "CHK (An)");

        is_chk = 1'b0;
        ea_ext_words = 2'd0;
        branch_illegal = 1'b1;
        check(2'd0, 3'd0, 1'b1, "unsupported long branch");

        $display("[mot_68000_control_length_tb] PASS: Gate 7 control instruction lengths, CHK and SR-immediate lengths");
        $finish;
    end
endmodule : mot_68000_control_length_tb
`default_nettype wire
