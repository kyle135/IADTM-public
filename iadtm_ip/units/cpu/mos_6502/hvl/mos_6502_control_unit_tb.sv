`timescale 1ns/1ps
`default_nettype none

module mos_6502_control_unit_tb;
    logic       clk;
    logic       rst_n;
    logic       m2;
    logic       ir_valid;
    logic       irq_pending;
    logic       nmi_pending;
    logic       is_branch;
    logic       is_jump;
    logic       is_store;
    logic [3:0] dec_alu_op;
    logic [2:0] addr_mode;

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

    int fails;

    localparam logic [2:0] AM_IMPLIED   = 3'd0;
    localparam logic [2:0] AM_IMMEDIATE = 3'd1;
    localparam logic [2:0] AM_ABSOLUTE  = 3'd7;

    mos_6502_control_unit dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_m2(m2),
        .i_ir_valid(ir_valid),
        .i_irq_pending(irq_pending),
        .i_nmi_pending(nmi_pending),
        .i_is_branch(is_branch),
        .i_is_jump(is_jump),
        .i_is_store(is_store),
        .i_dec_alu_op(dec_alu_op),
        .i_addr_mode(addr_mode),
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
        ir_valid = 1'b1;
        irq_pending = 1'b0;
        nmi_pending = 1'b0;
        is_branch = 1'b0;
        is_jump = 1'b0;
        is_store = 1'b0;
        dec_alu_op = 4'h6;
        addr_mode = AM_IMMEDIATE;
        fails = 0;

        // Release reset and check FETCH behavior.
        #12;
        rst_n = 1'b1;
        @(posedge clk);
        #1;
        check_ok(mem_read == 1'b1, 1);
        check_ok(ir_load == 1'b1, 2);
        check_ok(pc_inc == 1'b1, 3);

        // Next cycle is DECODE (mostly idle).
        @(posedge clk);
        #1;
        check_ok(mem_read == 1'b0, 4);
        check_ok(op_lo_load == 1'b0, 5);

        // Immediate goes to OP_LO, then EXECUTE_0 writes A/P.
        @(posedge clk);
        #1;
        check_ok(op_lo_load == 1'b1, 6);
        check_ok(mem_read == 1'b1, 7);

        @(posedge clk);
        #1;
        check_ok(we_a == 1'b1, 8);
        check_ok(we_p == 1'b1, 9);

        // Interrupt pending should suppress fetch pc_inc/ir_load.
        irq_pending = 1'b1;
        @(posedge clk);
        #1;
        check_ok(pc_inc == 1'b0, 10);
        check_ok(ir_load == 1'b0, 11);
        irq_pending = 1'b0;

        // Reset and test STA absolute path: OP_LO -> OP_HI -> EXECUTE mem_write.
        rst_n = 1'b0;
        #2;
        rst_n = 1'b1;
        is_store = 1'b1;
        addr_mode = AM_ABSOLUTE;
        dec_alu_op = 4'hF;

        @(posedge clk); // FETCH
        @(posedge clk); // DECODE
        @(posedge clk); // OP_LO
        #1;
        check_ok(op_lo_load == 1'b1, 12);

        @(posedge clk); // OP_HI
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
