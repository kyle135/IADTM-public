`timescale 1ns/1ps
`default_nettype none

module mos_6502_bus_interface_tb;
    localparam int A = 16;
    localparam int D = 8;

    logic [A-1:0] i_addr;
    logic [D-1:0] i_write_data;
    logic         i_mem_read;
    logic         i_mem_write;
    logic [D-1:0] i_read_data;

    logic [A-1:0] o_addr;
    logic [D-1:0] o_write_data;
    logic         o_rd_wr_n;
    logic [D-1:0] o_data_to_cpu;

    int fails;

    mos_6502_bus_interface #(.A(A), .D(D)) dut (
        .i_addr(i_addr),
        .i_write_data(i_write_data),
        .i_mem_read(i_mem_read),
        .i_mem_write(i_mem_write),
        .i_read_data(i_read_data),
        .o_addr(o_addr),
        .o_write_data(o_write_data),
        .o_rd_wr_n(o_rd_wr_n),
        .o_data_to_cpu(o_data_to_cpu)
    );

    task automatic check_ok(input logic cond, input int id);
        begin
            if (!cond) begin
                fails = fails + 1;
                $display("FAIL id=%0d", id);
            end
        end
    endtask

    initial begin
        fails = 0;

        i_addr = 16'hABCD;
        i_write_data = 8'h55;
        i_mem_read = 1'b1;
        i_mem_write = 1'b0;
        i_read_data = 8'h42;
        #1;

        check_ok(o_addr == 16'hABCD, 1);
        check_ok(o_write_data == 8'h55, 2);
        check_ok(o_rd_wr_n == 1'b1, 3);
        check_ok(o_data_to_cpu == 8'h42, 4);

        i_addr = 16'h00FF;
        i_write_data = 8'hA5;
        i_mem_write = 1'b1;
        i_read_data = 8'h99;
        #1;

        check_ok(o_addr == 16'h00FF, 5);
        check_ok(o_write_data == 8'hA5, 6);
        check_ok(o_rd_wr_n == 1'b0, 7);
        check_ok(o_data_to_cpu == 8'h99, 8);

        if (fails == 0)
            $display("[PASS] mos_6502_bus_interface_tb");
        else
            $display("[FAIL] mos_6502_bus_interface_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
