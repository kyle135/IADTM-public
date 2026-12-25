// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

import mips32_1_hdl_pkg::*;

module ll_sc_invalidation_tb;
    bit clk = 1'b0;
    bit rst_n = 1'b0;
    bit ll_invalidate = 1'b0;
    bit [5:0] memory_op_code = LW_OP;
    bit [31:0] memory_address = 32'h8000_0100;
    bit memory_read = 1'b0;
    bit memory_write = 1'b0;

    wire memory_stall;
    wire memory_sc_fail;
    wire HSEL;
    wire HWRITE;
    wire [1:0] HTRANS;

    int store_transfer_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    initial forever #5ns clk = ~clk;

    data_memory u_dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .ll_invalidate(ll_invalidate),
        .memory_op_code(memory_op_code),
        .memory_op_class(3'b000),
        .memory_address(memory_address),
        .memory_write_data(32'hCAFE_BABE),
        .memory_reg_data('0),
        .memory_read(memory_read),
        .memory_write(memory_write),
        .memory_read_data(),
        .memory_stall(memory_stall),
        .memory_align_fault(),
        .memory_sc_fail(memory_sc_fail),
        .HSEL(HSEL),
        .HWRITE(HWRITE),
        .HTRANS(HTRANS),
        .HSIZE(),
        .HPROT(),
        .HADDR(),
        .HWDATA(),
        .HRDATA(32'h1234_5678),
        .HREADY(1'b1), .HRESP(1'b0)
    );

    always @(posedge clk) begin
        if (rst_n && HSEL && HWRITE && HTRANS[1])
            store_transfer_count++;
    end

    task automatic check(input string label_text, input bit condition);
        if (condition) begin
            $display("[PASS] %s", label_text);
            pass_count++;
        end else begin
            $display("[FAIL] %s", label_text);
            fail_count++;
        end
    endtask

    task automatic issue_ll;
        @(negedge clk);
        memory_op_code = LL_OP;
        memory_read = 1'b1;
        wait (memory_stall);
        wait (!memory_stall);
        @(negedge clk);
        memory_read = 1'b0;
        repeat (2) @(posedge clk);
    endtask

    task automatic issue_successful_sc;
        automatic int stores_before = store_transfer_count;
        @(negedge clk);
        memory_op_code = SC_OP;
        memory_write = 1'b1;
        #1ns;
        check("SC after LL reports success", !memory_sc_fail);
        wait (memory_stall);
        wait (!memory_stall);
        @(negedge clk);
        memory_write = 1'b0;
        repeat (2) @(posedge clk);
        check("successful SC reaches AHB", store_transfer_count == stores_before + 1);
    endtask

    task automatic issue_failed_sc;
        automatic int stores_before = store_transfer_count;
        @(negedge clk);
        memory_op_code = SC_OP;
        memory_write = 1'b1;
        #1ns;
        check("SC after remote invalidation reports failure", memory_sc_fail);
        check("failed SC is suppressed before AHB", !HSEL);
        @(negedge clk);
        memory_write = 1'b0;
        repeat (2) @(posedge clk);
        check("failed SC emits no AHB store", store_transfer_count == stores_before);
    endtask

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        issue_ll();
        issue_successful_sc();

        issue_ll();
        @(negedge clk);
        ll_invalidate = 1'b1;
        @(posedge clk);
        @(negedge clk);
        ll_invalidate = 1'b0;
        issue_failed_sc();

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $fatal(1, "[TEST] FAILED");
        $finish;
    end
endmodule

`default_nettype wire
