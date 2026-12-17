// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_bus_interface_tb;
    localparam int A = 16;
    localparam int D = 8;

    logic [4:0]   i_ctrl_state;
    logic         i_reset_vector_active;
    logic         i_nmi_vector_active;
    logic         i_hardware_interrupt;
    logic         i_is_pha;
    logic         i_is_php;
    logic         i_is_pla;
    logic         i_is_plp;
    logic         i_dec_is_stx;
    logic         i_dec_is_sty;
    logic         i_izx_mode;
    logic [D-1:0] i_reg_a;
    logic [D-1:0] i_reg_x;
    logic [D-1:0] i_reg_y;
    logic [D-1:0] i_reg_sp;
    logic [D-1:0] i_reg_p;
    logic [D-1:0] i_op_lo;
    logic [D-1:0] i_op_hi;
    logic [A-1:0] i_eff_addr_preliminary;
    logic [A-1:0] i_eff_addr_final;
    logic [A-1:0] i_pc_stack_base;
    logic [D-1:0] i_rmw_q;
    logic [D-1:0] i_rmw_rdata;
    logic         i_mem_read;
    logic         i_mem_write;
    logic [D-1:0] i_read_data;

    logic [A-1:0] o_addr;
    logic [D-1:0] o_write_data;
    logic         o_rd_wr_n;
    logic [D-1:0] o_data_to_cpu;

    int fails;

    mos_6502_bus_interface #(.A(A), .D(D)) dut (
        .i_ctrl_state(i_ctrl_state),
        .i_reset_vector_active(i_reset_vector_active),
        .i_nmi_vector_active(i_nmi_vector_active),
        .i_hardware_interrupt(i_hardware_interrupt),
        .i_is_pha(i_is_pha), .i_is_php(i_is_php),
        .i_is_pla(i_is_pla), .i_is_plp(i_is_plp),
        .i_dec_is_stx(i_dec_is_stx), .i_dec_is_sty(i_dec_is_sty),
        .i_izx_mode(i_izx_mode),
        .i_reg_a(i_reg_a), .i_reg_x(i_reg_x), .i_reg_y(i_reg_y),
        .i_reg_sp(i_reg_sp), .i_reg_p(i_reg_p),
        .i_op_lo(i_op_lo), .i_op_hi(i_op_hi),
        .i_eff_addr_preliminary(i_eff_addr_preliminary),
        .i_eff_addr_final(i_eff_addr_final),
        .i_pc_stack_base(i_pc_stack_base), .i_rmw_q(i_rmw_q), .i_rmw_rdata(i_rmw_rdata),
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

        i_ctrl_state = 5'd0;
        i_reset_vector_active = 1'b0;
        i_nmi_vector_active = 1'b0;
        i_hardware_interrupt = 1'b0;
        i_is_pha = 1'b0;
        i_is_php = 1'b0;
        i_is_pla = 1'b0;
        i_is_plp = 1'b0;
        i_dec_is_stx = 1'b0;
        i_dec_is_sty = 1'b0;
        i_izx_mode = 1'b0;
        i_reg_a = 8'h55;
        i_reg_x = 8'h66;
        i_reg_y = 8'h77;
        i_reg_sp = 8'hFD;
        i_reg_p = 8'h24;
        i_op_lo = 8'h34;
        i_op_hi = 8'h12;
        i_eff_addr_preliminary = 16'hC000;
        i_eff_addr_final = 16'hC100;
        i_pc_stack_base = 16'h8123;
        i_rmw_q = 8'h82;
        i_rmw_rdata = 8'hA7;
        i_mem_read = 1'b1;
        i_mem_write = 1'b0;
        i_read_data = 8'h42;
        #1;

        check_ok(o_addr == 16'hC100, 1);
        check_ok(o_write_data == 8'h55, 2);
        check_ok(o_rd_wr_n == 1'b1, 3);
        check_ok(o_data_to_cpu == 8'h42, 4);

        i_ctrl_state = 5'd5;
        i_mem_write = 1'b1;
        i_read_data = 8'h99;
        #1;

        check_ok(o_addr == 16'hC000, 5);
        check_ok(o_write_data == 8'h55, 6);
        check_ok(o_rd_wr_n == 1'b0, 7);
        check_ok(o_data_to_cpu == 8'h99, 8);

        // RMW dummy write: the byte the read took (BUG-064), not the live bus (0x99).
        i_ctrl_state = 5'd23;
        #1;
        check_ok(o_addr == 16'hC100, 9);
        check_ok(o_write_data == 8'hA7, 10);

        i_ctrl_state = 5'd24;
        #1;
        check_ok(o_write_data == 8'h82, 11);

        i_ctrl_state = 5'd16;
        i_nmi_vector_active = 1'b1;
        i_mem_write = 1'b0;
        #1;
        check_ok(o_addr == 16'hFFFA, 12);

        if (fails == 0)
            $display("[PASS] mos_6502_bus_interface_tb");
        else
            $display("[FAIL] mos_6502_bus_interface_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
