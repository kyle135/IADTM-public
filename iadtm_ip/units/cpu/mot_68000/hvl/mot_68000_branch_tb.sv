// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_branch_tb;
    logic [31:0] base_pc;
    logic [7:0] disp8;
    logic [15:0] disp16;
    logic is_dbcc;
    logic is_branch;
    logic [31:0] target;
    logic uses_ext;
    logic illegal;

    mot_68000_branch_unit dut (
        .i_base_pc       ( base_pc  ),
        .i_disp8         ( disp8    ),
        .i_ext_disp16    ( disp16   ),
        .i_is_dbcc       ( is_dbcc  ),
        .i_is_branch     ( is_branch ),
        .o_target        ( target   ),
        .o_uses_ext_word ( uses_ext ),
        .o_illegal       ( illegal  )
    );

    task automatic check_target(input logic [31:0] expected,
                                input logic expected_ext,
                                input logic expected_illegal,
                                input logic [127:0] name);
        #1;
        if (target !== expected || uses_ext !== expected_ext || illegal !== expected_illegal)
            $fatal(1, "%0s target=%h ext=%b illegal=%b expected=%h ext=%b illegal=%b", name,
                   target, uses_ext, illegal, expected, expected_ext, expected_illegal);
    endtask

    initial begin
        base_pc = 32'h00001000;
        disp8 = 8'h06;
        disp16 = 16'h0000;
        is_dbcc = 1'b0;
        is_branch = 1'b1;
        check_target(32'h00001006, 1'b0, 1'b0, "positive byte branch");

        disp8 = 8'hFA;
        check_target(32'h00000FFA, 1'b0, 1'b0, "negative byte branch");

        disp8 = 8'h00;
        disp16 = 16'h0010;
        check_target(32'h00001010, 1'b1, 1'b0, "positive word branch");

        disp16 = 16'hFFF0;
        check_target(32'h00000FF0, 1'b1, 1'b0, "negative word branch");

        is_dbcc = 1'b1;
        disp8 = 8'h7F;
        disp16 = 16'h0004;
        check_target(32'h00001004, 1'b1, 1'b0, "DBcc word branch");

        is_dbcc = 1'b0;
        disp8 = 8'hFF;                                  // -1 on the 68000 (the 68020's long form)
        check_target(32'h00000FFF, 1'b0, 1'b0, "0xFF byte branch is -1");

        is_branch = 1'b0;
        check_target(32'h00000FFF, 1'b0, 1'b0, "non-branch 0xFF byte");

        $display("[mot_68000_branch_tb] PASS: byte, word, DBcc, and 0xFF (-1) displacement targets");
        $finish;
    end
endmodule : mot_68000_branch_tb
`default_nettype wire
