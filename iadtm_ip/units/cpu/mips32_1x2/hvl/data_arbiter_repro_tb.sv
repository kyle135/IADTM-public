// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

import mips32_1_hdl_pkg::*;

module data_arbiter_repro_tb;
    localparam int A = 32;
    localparam int D = 32;

    bit clk = 1'b0;
    bit rst_n = 1'b0;
    bit [1:0] memory_read = 2'b00;

    wire [1:0] m_HSEL;
    wire [1:0] m_HWRITE;
    wire [3:0] m_HTRANS;
    wire [5:0] m_HSIZE;
    wire [7:0] m_HPROT;
    wire [2*A-1:0] m_HADDR;
    wire [2*D-1:0] m_HWDATA;
    wire [2*D-1:0] m_HRDATA;
    wire [1:0] m_HREADY;

    wire s_HSEL;
    wire s_HWRITE;
    wire [1:0] s_HTRANS;
    wire [2:0] s_HSIZE;
    wire [3:0] s_HPROT;
    wire [A-1:0] s_HADDR;
    wire [D-1:0] s_HWDATA;

    int master_request_count = 0;
    int slave_transfer_count = 0;
    bit [1:0] serviced_addresses = 2'b00;

    initial forever #5ns clk = ~clk;

    initial begin
        #1us;
        $display("[FAIL] Timed out waiting for both data masters");
        $fatal(1);
    end

    generate
        for (genvar core = 0; core < 2; core++) begin : gen_master
            data_memory #(
                .A (A),
                .D (D)
            ) u_data_memory (
                .i_clk               (clk),
                .i_rst_n              (rst_n),
                .ll_invalidate       (s_HSEL && s_HWRITE && s_HTRANS[1]),
                .memory_op_code      (LW_OP),
                .memory_op_class     (3'b000),
                .memory_address      (32'h1000_0000 + core * 4),
                .memory_write_data   ('0),
                .memory_reg_data     ('0),
                .memory_read         (memory_read[core]),
                .memory_write        (1'b0),
                .memory_read_data    (),
                .memory_stall        (),
                .memory_align_fault  (),
                .memory_sc_fail      (),
                .HSEL                (m_HSEL[core]),
                .HWRITE              (m_HWRITE[core]),
                .HTRANS              (m_HTRANS[core*2 +: 2]),
                .HSIZE               (m_HSIZE[core*3 +: 3]),
                .HPROT               (m_HPROT[core*4 +: 4]),
                .HADDR               (m_HADDR[core*A +: A]),
                .HWDATA              (m_HWDATA[core*D +: D]),
                .HRDATA              (m_HRDATA[core*D +: D]),
                .HREADY              (m_HREADY[core]), .HRESP(1'b0)
            );
        end
    endgenerate

    ahb_arbiter #(
        .N (2),
        .A (A),
        .D (D)
    ) u_arbiter (
        .i_clk      (clk),
        .i_rst_n     (rst_n),
        .i_m_HSEL   (m_HSEL),
        .i_m_HWRITE (m_HWRITE),
        .i_m_HTRANS (m_HTRANS),
        .i_m_HSIZE  (m_HSIZE),
        .i_m_HPROT  (m_HPROT),
        .i_m_HADDR  (m_HADDR),
        .i_m_HWDATA (m_HWDATA),
        .o_m_HRDATA (m_HRDATA),
        .o_m_HREADY (m_HREADY),
        .o_s_HSEL   (s_HSEL),
        .o_s_HWRITE (s_HWRITE),
        .o_s_HTRANS (s_HTRANS),
        .o_s_HSIZE  (s_HSIZE),
        .o_s_HPROT  (s_HPROT),
        .o_s_HADDR  (s_HADDR),
        .o_s_HWDATA (s_HWDATA),
        .i_s_HRDATA (32'h1234_5678),
        .i_s_HREADY (1'b1)
    );

    always @(posedge clk) begin
        if (rst_n) begin
            if (|(m_HSEL & {m_HTRANS[3], m_HTRANS[1]}))
                master_request_count++;
            if (s_HSEL && s_HTRANS[1]) begin
                slave_transfer_count++;
                if (s_HADDR == 32'h1000_0000) serviced_addresses[0] = 1'b1;
                if (s_HADDR == 32'h1000_0004) serviced_addresses[1] = 1'b1;
            end
        end
    end

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        memory_read = 2'b11;
        wait (slave_transfer_count == 2);
        @(negedge clk);
        memory_read = 2'b00;
        repeat (4) @(posedge clk);

        if (master_request_count == 0) begin
            $display("[FAIL] Reproducer did not observe core-side requests");
            $fatal(1);
        end
        if (slave_transfer_count != 2 || serviced_addresses != 2'b11) begin
            $display("[FAIL] Expected both transfers, observed count=%0d addresses=%02b",
                     slave_transfer_count, serviced_addresses);
            $fatal(1);
        end

        $display("[PASS] Both data masters serviced: requests=%0d transfers=%0d addresses=%02b",
                 master_request_count, slave_transfer_count, serviced_addresses);
        $finish;
    end
endmodule

`default_nettype wire
