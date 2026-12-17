// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_decode_tb;
    logic [7:0] opcode;
    logic [2:0] bytes;
    logic [3:0] cycles;
    logic valid;
    logic is_cmos;
    logic is_huc;
    logic [3:0] alu_op;
    logic [2:0] addr_mode;
    logic [3:0] instr_class;
    logic [2:0] reg_dest;
    logic is_write, is_rmw, is_branch, is_jump, is_indirect_jump;
    integer fails;
    integer index;

    huc_6280_decoder dut (
        .i_opcode(opcode), .o_alu_op(alu_op), .o_addr_mode(addr_mode),
        .o_instr_class(instr_class), .o_reg_dest(reg_dest),
        .o_is_write(is_write), .o_is_rmw(is_rmw), .o_is_branch(is_branch),
        .o_is_jump(is_jump), .o_is_indirect_jump(is_indirect_jump),
        .o_bytes(bytes), .o_min_cycles(cycles), .o_valid(valid),
        .o_is_cmos(is_cmos), .o_is_huc(is_huc)
    );

    task automatic check_decode(input [7:0] op, input [2:0] expected_bytes,
                                input expected_cmos, input expected_huc);
        opcode = op;
        #1;
        if (!valid || bytes != expected_bytes || is_cmos != expected_cmos || is_huc != expected_huc) begin
            fails = fails + 1;
            $display("FAIL opcode=%02h valid=%b bytes=%0d cmos=%b huc=%b", opcode, valid, bytes, is_cmos, is_huc);
        end
    endtask

    initial begin
        fails = 0;
        for (index = 0; index < 256; index = index + 1) begin
            opcode = index[7:0];
            #1;
            if ($isunknown({alu_op, addr_mode, instr_class, reg_dest, is_write,
                            is_rmw, is_branch, is_jump, is_indirect_jump,
                            bytes, cycles, valid, is_cmos, is_huc})) begin
                fails = fails + 1;
                $display("FAIL unknown decode at opcode=%02h", opcode);
            end
        end

        check_decode(8'hA9, 3'd2, 1'b0, 1'b0); // LDA #imm
        check_decode(8'h80, 3'd2, 1'b1, 1'b0); // BRA
        check_decode(8'h9C, 3'd3, 1'b1, 1'b0); // STZ abs
        check_decode(8'h07, 3'd2, 1'b1, 1'b0); // RMB0
        check_decode(8'h0F, 3'd3, 1'b1, 1'b0); // BBR0
        check_decode(8'h54, 3'd1, 1'b0, 1'b1); // CSL
        check_decode(8'hD4, 3'd1, 1'b0, 1'b1); // CSH
        check_decode(8'h53, 3'd2, 1'b0, 1'b1); // TAM
        check_decode(8'h43, 3'd2, 1'b0, 1'b1); // TMA
        check_decode(8'h83, 3'd3, 1'b0, 1'b1); // TST #,zp
        check_decode(8'h93, 3'd4, 1'b0, 1'b1); // TST #,abs
        check_decode(8'h73, 3'd7, 1'b0, 1'b1); // TII
        check_decode(8'hC3, 3'd7, 1'b0, 1'b1); // TDD
        check_decode(8'hD3, 3'd7, 1'b0, 1'b1); // TIN
        check_decode(8'hE3, 3'd7, 1'b0, 1'b1); // TIA
        check_decode(8'hF3, 3'd7, 1'b0, 1'b1); // TAI

        if (fails == 0) $display("[PASS] huc_6280_decode_tb");
        else $fatal(1, "[FAIL] huc_6280_decode_tb: %0d failures", fails);
        $finish;
    end
endmodule : huc_6280_decode_tb
`default_nettype wire