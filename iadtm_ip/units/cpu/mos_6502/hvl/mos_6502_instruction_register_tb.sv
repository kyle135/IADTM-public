// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_instruction_register_tb;
    localparam int D = 8;

    logic clk;
    logic rst_n;
    logic load;
    logic [D-1:0] data;
    logic [D-1:0] opcode;
    logic ir_valid;

    int fails;

    mos_6502_instruction_register #(.D(D)) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_load(load),
        .i_data(data),
        .o_opcode(opcode),
        .o_ir_valid(ir_valid)
    );

    always #5 clk = ~clk;

    task automatic check_ok(input logic cond, input int id);
        begin
            if (!cond) begin
                fails = fails + 1;
                $display("FAIL id=%0d", id);
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        load = 1'b0;
        data = 8'h00;
        fails = 0;

        #2;
        check_ok(opcode == 8'h00, 1);
        check_ok(ir_valid == 1'b0, 2);

        #8;
        rst_n = 1'b1;
        @(posedge clk);

        // No load should hold defaults.
        check_ok(opcode == 8'h00, 3);
        check_ok(ir_valid == 1'b0, 4);

        // First opcode load.
        data = 8'hA9;
        load = 1'b1;
        @(posedge clk);
        #1;
        check_ok(opcode == 8'hA9, 5);
        check_ok(ir_valid == 1'b1, 6);

        // Hold opcode when load drops.
        load = 1'b0;
        data = 8'h42;
        @(posedge clk);
        #1;
        check_ok(opcode == 8'hA9, 7);
        check_ok(ir_valid == 1'b1, 8);

        // Reload opcode.
        load = 1'b1;
        data = 8'h8D;
        @(posedge clk);
        #1;
        check_ok(opcode == 8'h8D, 9);
        check_ok(ir_valid == 1'b1, 10);

        // Async reset should clear immediately.
        rst_n = 1'b0;
        #1;
        check_ok(opcode == 8'h00, 11);
        check_ok(ir_valid == 1'b0, 12);

        if (fails == 0)
            $display("[PASS] mos_6502_instruction_register_tb");
        else
            $display("[FAIL] mos_6502_instruction_register_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
