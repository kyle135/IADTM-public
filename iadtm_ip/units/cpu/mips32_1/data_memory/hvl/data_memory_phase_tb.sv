// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module data_memory_phase_tb;
    import mips32_1_hdl_pkg::*;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic memory_read = 1'b0;
    logic memory_write = 1'b0;
    logic [5:0] memory_op_code = SW_OP;
    logic [31:0] memory_address = 32'd0;
    logic [31:0] memory_write_data = 32'd0;
    logic [31:0] hrdata = 32'd0;
    logic hready = 1'b0;

    wire [31:0] memory_read_data;
    wire memory_stall;
    wire memory_align_fault;
    wire memory_sc_fail;
    wire hsel;
    wire hwrite;
    wire [1:0] htrans;
    wire [2:0] hsize;
    wire [3:0] hprot;
    wire [31:0] haddr;
    wire [31:0] hwdata;

    always #5 clk = ~clk;

    data_memory dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .ll_invalidate(1'b0),
        .memory_op_code(memory_op_code), .memory_op_class(3'b000),
        .memory_address(memory_address),
        .memory_cacheable(1'b0),
        .memory_write_data(memory_write_data),
        .memory_reg_data(32'd0),
        .memory_read(memory_read),
        .memory_write(memory_write),
        .memory_read_data(memory_read_data),
        .memory_stall(memory_stall),
        .memory_align_fault(memory_align_fault),
        .memory_sc_fail(memory_sc_fail),
        .HSEL(hsel),
        .HWRITE(hwrite),
        .HTRANS(htrans),
        .HSIZE(hsize),
        .HPROT(hprot),
        .HADDR(haddr),
        .HWDATA(hwdata),
        .HRDATA(hrdata),
        .HREADY(hready)
    );

    task automatic accept_address(input logic [31:0] expected_addr, input int waits);
        wait (hsel && htrans[1]);
        #1;
        if (haddr !== expected_addr)
            $fatal(1, "address %08x expected %08x", haddr, expected_addr);
        repeat (waits) begin
            @(negedge clk);
            hready = 1'b0;
            @(posedge clk);
            #1;
            if (!hsel || !htrans[1] || haddr !== expected_addr)
                $fatal(1, "address phase changed before HREADY");
        end
        @(negedge clk);
        hready = 1'b1;
        @(posedge clk);
        #1;
        if (htrans[1])
            $fatal(1, "address phase was not followed by an IDLE data phase");
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        memory_address = 32'h0000_2000;
        memory_write_data = 32'hCAFE_BABE;
        memory_write = 1'b1;
        accept_address(32'h0000_2000, 2);

        if (hwdata !== 32'hCAFE_BABE)
            $fatal(1, "store data %08x expected CAFEBABE", hwdata);
        repeat (2) begin
            @(negedge clk);
            hready = 1'b0;
            @(posedge clk);
            #1;
            if (hwdata !== 32'hCAFE_BABE || htrans[1])
                $fatal(1, "store data phase changed while stalled");
        end
        @(negedge clk);
        hready = 1'b1;
        @(posedge clk);
        #1;

        memory_write = 1'b0;
        memory_read = 1'b1;
        memory_op_code = LW_OP;
        memory_address = 32'h0000_3000;
        accept_address(32'h0000_3000, 1);

        @(negedge clk);
        hready = 1'b0;
        hrdata = 32'h1234_5678;
        repeat (2) begin
            @(posedge clk);
            #1;
            if (!memory_stall)
                $fatal(1, "load left its data phase before HREADY");
        end
        @(negedge clk);
        hready = 1'b1;
        @(posedge clk);
        #1;

        // The pipeline moves on, and the register file takes its last write, in the cycle
        // after the data phase: the loaded value must be there, not the bus.
        hrdata = 32'hDEAD_DEAD;
        if (memory_stall)
            $fatal(1, "load still stalls after its data phase");
        if (memory_read_data !== 32'h1234_5678)
            $fatal(1, "load data %08x not held after the data phase", memory_read_data);

        $display("[data_memory_phase_tb] RESULT: PASS");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "timeout waiting for data transfer completion");
    end
endmodule