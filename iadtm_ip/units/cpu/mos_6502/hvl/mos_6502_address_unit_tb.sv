// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_address_unit_tb;
    localparam int A = 16;
    localparam int D = 8;

    logic [A-1:0] pc;
    logic [D-1:0] a;
    logic [D-1:0] x;
    logic [D-1:0] y;
    logic [D-1:0] sp;
    logic [2:0]   addr_mode;
    logic [D-1:0] op_lo;
    logic [D-1:0] op_hi;
    logic [A-1:0] addr;

    int fails;

    mos_6502_address_unit #(.A(A), .D(D)) dut (
        .i_pc(pc),
        .i_a(a),
        .i_x(x),
        .i_y(y),
        .i_sp(sp),
        .i_addr_mode(addr_mode),
        .i_op_lo(op_lo),
        .i_op_hi(op_hi),
        .o_addr(addr)
    );

    task automatic check_addr(
        input logic [2:0] mode,
        input logic [7:0] lo,
        input logic [7:0] hi,
        input logic [15:0] exp,
        input int id
    );
        begin
            addr_mode = mode;
            op_lo = lo;
            op_hi = hi;
            #1;
            if (addr !== exp) begin
                fails = fails + 1;
                $display("FAIL id=%0d: got %04h expected %04h", id, addr, exp);
            end
        end
    endtask

    initial begin
        fails = 0;
        pc = 16'h1234;
        a = 8'h11;
        x = 8'h20;
        y = 8'h30;
        sp = 8'hFD;
        op_lo = 8'h00;
        op_hi = 8'h00;
        addr_mode = 3'd0;

        check_addr(3'd0, 8'hAA, 8'hBB, 16'h1234, 1);
        check_addr(3'd1, 8'hAA, 8'hBB, 16'h1234, 2);
        check_addr(3'd2, 8'hFE, 8'h00, 16'h00FE, 3);
        check_addr(3'd3, 8'hF0, 8'h00, 16'h0010, 4);
        check_addr(3'd4, 8'hF0, 8'h00, 16'h0020, 5);
        check_addr(3'd5, 8'h80, 8'h00, 16'h00A0, 6);
        check_addr(3'd6, 8'h55, 8'h00, 16'h0055, 7);
        check_addr(3'd7, 8'h34, 8'h12, 16'h1234, 8);

        if (fails == 0)
            $display("[PASS] mos_6502_address_unit_tb");
        else
            $display("[FAIL] mos_6502_address_unit_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
