// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_alu_tb;
    localparam int D = 8;

    logic [D-1:0] a;
    logic [D-1:0] b;
    logic         carry;
    logic         decimal;
    logic [3:0]   op;

    logic [D-1:0] y;
    logic         n;
    logic         z;
    logic         c;
    logic         v;

    int checks;
    int fails;

    mos_6502_alu #(.D(D)) dut (
        .i_ctrl_state(5'd6),
        .i_dec_is_branch(1'b0),
        .i_dec_reg_dest(3'd0),
        .i_is_tax(1'b0),
        .i_is_tay(1'b0),
        .i_is_txa(1'b0),
        .i_is_tya(1'b0),
        .i_is_tsx(1'b0),
        .i_is_txs(1'b0),
        .i_is_inx(1'b0),
        .i_is_iny(1'b0),
        .i_is_dex(1'b0),
        .i_is_dey(1'b0),
        .i_reg_a(a),
        .i_reg_x(8'h00),
        .i_reg_y(8'h00),
        .i_reg_sp(8'h00),
        .i_op_lo(b),
        .i_bus_rdata(b),
        .i_rmw_q(b),
        .i_carry(carry),
        .i_decimal(decimal),
        .i_op(op),
        .o_y(y),
        .o_n(n),
        .o_z(z),
        .o_c(c),
        .o_v(v)
    );

    task automatic check_case(
        input logic [3:0] t_op,
        input logic [7:0] t_a,
        input logic [7:0] t_b,
        input logic       t_carry,
        input logic [7:0] exp_y,
        input logic       exp_c,
        input logic       exp_v
    );
        begin
            op = t_op;
            a = t_a;
            b = t_b;
            carry = t_carry;
            #1;

            checks = checks + 1;
            if (y !== exp_y || c !== exp_c || v !== exp_v || n !== exp_y[7] || z !== (exp_y == 8'h00)) begin
                fails = fails + 1;
                $display("FAIL op=%0h a=%02h b=%02h carry=%0b -> y=%02h c=%0b v=%0b n=%0b z=%0b expected y=%02h c=%0b v=%0b n=%0b z=%0b",
                         t_op, t_a, t_b, t_carry,
                         y, c, v, n, z,
                         exp_y, exp_c, exp_v, exp_y[7], (exp_y == 8'h00));
            end
        end
    endtask

    initial begin
        int ai;
        int bi;
        int ci;
        logic [8:0] ext;
        logic [7:0] exp_y;
        logic exp_c;
        logic exp_v;

        checks = 0;
        fails = 0;
        decimal = 1'b0;

        // PASS_A
        for (ai = 0; ai < 256; ai = ai + 1) begin
            check_case(4'h0, ai[7:0], 8'h00, 1'b0, ai[7:0], 1'b0, 1'b0);
        end

        // PASS_B
        for (bi = 0; bi < 256; bi = bi + 1) begin
            check_case(4'h6, 8'h00, bi[7:0], 1'b0, bi[7:0], 1'b0, 1'b0);
        end

        // AND/OR/XOR exhaustive
        for (ai = 0; ai < 256; ai = ai + 1) begin
            for (bi = 0; bi < 256; bi = bi + 1) begin
                check_case(4'h3, ai[7:0], bi[7:0], 1'b0, (ai & bi), 1'b0, 1'b0);
                check_case(4'h4, ai[7:0], bi[7:0], 1'b0, (ai | bi), 1'b0, 1'b0);
                check_case(4'h5, ai[7:0], bi[7:0], 1'b0, (ai ^ bi), 1'b0, 1'b0);
            end
        end

        // ADD exhaustive for carry=0/1
        for (ci = 0; ci < 2; ci = ci + 1) begin
            for (ai = 0; ai < 256; ai = ai + 1) begin
                for (bi = 0; bi < 256; bi = bi + 1) begin
                    ext = {1'b0, ai[7:0]} + {1'b0, bi[7:0]} + ci[0];
                    exp_y = ext[7:0];
                    exp_c = ext[8];
                    exp_v = (~(ai[7] ^ bi[7])) & (ai[7] ^ exp_y[7]);
                    check_case(4'h1, ai[7:0], bi[7:0], ci[0], exp_y, exp_c, exp_v);
                end
            end
        end

        // SUB exhaustive for carry=0/1 (6502 semantics: subtract borrow when carry=0)
        for (ci = 0; ci < 2; ci = ci + 1) begin
            for (ai = 0; ai < 256; ai = ai + 1) begin
                for (bi = 0; bi < 256; bi = bi + 1) begin
                    ext = {1'b0, ai[7:0]} - {1'b0, bi[7:0]} - (ci ? 9'd0 : 9'd1);
                    exp_y = ext[7:0];
                    exp_c = ~ext[8];
                    exp_v = (ai[7] ^ bi[7]) & (ai[7] ^ exp_y[7]);
                    check_case(4'h2, ai[7:0], bi[7:0], ci[0], exp_y, exp_c, exp_v);
                end
            end
        end

        // CMP exhaustive (a - b with no borrow; 6502 CMP ignores carry-in)
        for (ci = 0; ci < 2; ci = ci + 1) begin
            for (ai = 0; ai < 256; ai = ai + 1) begin
                for (bi = 0; bi < 256; bi = bi + 1) begin
                    ext = {1'b0, ai[7:0]} - {1'b0, bi[7:0]};
                    exp_y = ext[7:0];
                    exp_c = ~ext[8];
                    check_case(4'h7, ai[7:0], bi[7:0], ci[0], exp_y, exp_c, 1'b0);
                end
            end
        end

        // ASL/LSR exhaustive
        for (ai = 0; ai < 256; ai = ai + 1) begin
            check_case(4'h8, ai[7:0], 8'h00, 1'b0, {ai[6:0], 1'b0}, ai[7], 1'b0);
            check_case(4'h9, ai[7:0], 8'h00, 1'b0, {1'b0, ai[7:1]}, ai[0], 1'b0);
        end

        // ROL/ROR exhaustive for carry=0/1
        for (ci = 0; ci < 2; ci = ci + 1) begin
            for (ai = 0; ai < 256; ai = ai + 1) begin
                check_case(4'hA, ai[7:0], 8'h00, ci[0], {ai[6:0], ci[0]}, ai[7], 1'b0);
                check_case(4'hB, ai[7:0], 8'h00, ci[0], {ci[0], ai[7:1]}, ai[0], 1'b0);
            end
        end

        // INC (0xC): y = a + 1, flags from result only
        for (ai = 0; ai < 256; ai = ai + 1) begin
            exp_y = ai[7:0] + 8'h01;
            check_case(4'hC, ai[7:0], 8'hAA, 1'b1, exp_y, 1'b0, 1'b0);
        end

        // DEC (0xD): y = a - 1, flags from result only
        for (ai = 0; ai < 256; ai = ai + 1) begin
            exp_y = ai[7:0] - 8'h01;
            check_case(4'hD, ai[7:0], 8'h55, 1'b0, exp_y, 1'b0, 1'b0);
        end

        // Unused ops should default to PASS_A behavior.
        for (ai = 0; ai < 256; ai = ai + 1) begin
            check_case(4'hE, ai[7:0], 8'hFF, 1'b1, ai[7:0], 1'b0, 1'b0);
            check_case(4'hF, ai[7:0], 8'h00, 1'b0, ai[7:0], 1'b0, 1'b0);
        end

        if (fails == 0)
            $display("[PASS] mos_6502_alu_tb: %0d checks", checks);
        else
            $display("[FAIL] mos_6502_alu_tb: %0d failures out of %0d checks", fails, checks);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
