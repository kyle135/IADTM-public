// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_control_unit_tb;
    logic       clk;
    logic       rst_n;
    logic       m2;
    logic       ready_n;
    logic       ir_valid;
    logic       irq_pending;
    logic       nmi_pending;
    logic       is_branch;
    logic       branch_taken;
    logic       branch_page_cross;
    logic       is_jump;
    logic       is_store;
    logic       is_rmw;
    logic       abs_indexed;
    logic       izy_mode;
    logic       page_cross;
    logic [7:0] opcode;
    logic [3:0] dec_alu_op;
    logic [2:0] addr_mode;
    logic [2:0] reg_dest;

    logic       pc_inc;
    logic       pc_load;
    logic       ir_load;
    logic       mem_read;
    logic       mem_write;
    logic       we_a;
    logic       we_x;
    logic       we_y;
    logic       we_sp;
    logic       we_p;
    logic       op_lo_load;
    logic       op_hi_load;
    logic [3:0] alu_op;
    logic [2:0] ctrl_addr_mode;
    logic [4:0] ctrl_state;
    logic       interrupt_accept;
    logic       nmi_vector_active;

    int fails;

    localparam logic [2:0] AM_IMPLIED   = 3'd0;
    localparam logic [2:0] AM_IMMEDIATE = 3'd1;
    localparam logic [2:0] AM_ABSOLUTE  = 3'd7;

    mos_6502_control_unit dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_m2(m2),
        .i_ready_n(ready_n),
        .i_ir_valid(ir_valid),
        .i_irq_pending(irq_pending),
        .i_nmi_pending(nmi_pending),
        .i_is_branch(is_branch),
        .i_branch_taken(branch_taken),
        .i_branch_page_cross(branch_page_cross),
        .i_is_jump(is_jump),
        .i_is_store(is_store),
        .i_is_rmw(is_rmw),
        .i_abs_indexed(abs_indexed),
        .i_izy_mode(izy_mode),
        .i_page_cross(page_cross),
        .i_opcode(opcode),
        .i_dec_alu_op(dec_alu_op),
        .i_addr_mode(addr_mode),
        .i_reg_dest(reg_dest),
        .o_pc_inc(pc_inc),
        .o_pc_load(pc_load),
        .o_ir_load(ir_load),
        .o_mem_read(mem_read),
        .o_mem_write(mem_write),
        .o_we_a(we_a),
        .o_we_x(we_x),
        .o_we_y(we_y),
        .o_we_sp(we_sp),
        .o_we_p(we_p),
        .o_op_lo_load(op_lo_load),
        .o_op_hi_load(op_hi_load),
        .o_alu_op(alu_op),
        .o_addr_mode(ctrl_addr_mode),
        .o_interrupt_accept(interrupt_accept),
        .o_nmi_vector_active(nmi_vector_active),
        .o_state(ctrl_state)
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
        m2 = 1'b1;
        ready_n = 1'b1;
        ir_valid = 1'b1;
        irq_pending = 1'b0;
        nmi_pending = 1'b0;
        is_branch = 1'b0;
        branch_taken = 1'b0;
        branch_page_cross = 1'b0;
        is_jump = 1'b0;
        is_store = 1'b0;
        is_rmw = 1'b0;
        abs_indexed = 1'b0;
        izy_mode = 1'b0;
        page_cross = 1'b0;
        opcode = 8'hA9;
        dec_alu_op = 4'h6;
        addr_mode = AM_IMMEDIATE;
        reg_dest = 3'd0;
        fails = 0;

        // Release reset, traverse the reset sequence (S_RESET, three dummy stack
        // reads, two vector reads, load: 7 cycles as on the NMOS 6502), and
        // check FETCH.
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (7) @(posedge clk);
        #1;
        check_ok(ctrl_state == 5'd1, 17);
        check_ok(mem_read == 1'b1, 1);
        check_ok(ir_load == 1'b1, 2);
        check_ok(pc_inc == 1'b1, 3);

        // Immediate operand is consumed and committed in cycle two.
        @(posedge clk);
        #1;
        check_ok(mem_read == 1'b1, 4);
        check_ok(op_lo_load == 1'b1, 5);
        check_ok(we_a == 1'b1, 6);
        check_ok(we_p == 1'b1, 7);

        // Interrupt pending at FETCH preserves PC and enters the BRK/IRQ sequence.
        @(posedge clk);
        #1;
        check_ok(ctrl_state == 5'd1, 18);
        irq_pending = 1'b1;
        @(posedge clk);
        #1;
        check_ok(pc_inc == 1'b0, 10);
        check_ok(ir_load == 1'b0, 11);
        // Cycle two of the IRQ sequence is a dummy read of PC (S_RESET), as on the
        // 6502; the pushes follow, with the vector in cycles 6-7.
        check_ok(ctrl_state == 5'd0 && mem_read && !mem_write, 15);
        irq_pending = 1'b0;

        @(posedge clk);
        #1;
        check_ok(ctrl_state == 5'd13 && mem_write && we_sp, 16);

        @(posedge clk);
        #1;
        check_ok(ctrl_state == 5'd14 && mem_write && we_sp, 19);

        // Reset and test STA absolute path: DECODE low -> OP_HI -> EXECUTE write.
        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        is_store = 1'b1;
        opcode = 8'h8D;
        addr_mode = AM_ABSOLUTE;
        dec_alu_op = 4'hF;

        repeat (7) @(posedge clk); // 7-cycle reset sequence -> FETCH
        @(posedge clk); // DECODE captures low byte
        #1;
        check_ok(op_lo_load == 1'b1, 12);

        @(posedge clk); // OP_HI captures high byte
        #1;
        check_ok(op_hi_load == 1'b1, 13);

        @(posedge clk); // EXECUTE_0
        #1;
        check_ok(mem_write == 1'b1, 14);

        if (fails == 0)
            $display("[PASS] mos_6502_control_unit_tb");
        else
            $display("[FAIL] mos_6502_control_unit_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end
endmodule

`default_nettype wire
