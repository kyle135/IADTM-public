// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module dport_apb_path_tb;
    import mips32_1_hdl_pkg::*;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic memory_read = 1'b0;
    logic [31:0] memory_address = 32'd0;

    wire [31:0] memory_read_data;
    wire memory_stall;
    wire memory_align_fault;
    wire memory_sc_fail;
    wire cpu_hsel;
    wire cpu_hwrite;
    wire [1:0] cpu_htrans;
    wire [2:0] cpu_hsize;
    wire [3:0] cpu_hprot;
    wire [31:0] cpu_haddr;
    wire [31:0] cpu_hwdata;
    wire [31:0] cpu_hrdata;
    wire cpu_hready;

    wire bus_hsel;
    wire [31:0] bus_haddr;
    wire bus_hwrite;
    wire [2:0] bus_hsize;
    wire [1:0] bus_htrans;
    wire [3:0] bus_hprot;
    wire [31:0] bus_hwdata;
    wire [31:0] bus_hrdata;
    wire bus_hready;
    wire periph_hsel;
    wire bridge_hready;
    wire [31:0] bridge_hrdata;
    wire apb_psel;
    wire apb_penable;
    wire apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;

    always #5 clk = ~clk;

    data_memory u_data_memory (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .ll_invalidate(1'b0),
        .memory_op_code(LW_OP),
        .memory_address(memory_address),
        .memory_write_data(32'd0),
        .memory_reg_data(32'd0),
        .memory_read(memory_read),
        .memory_write(1'b0),
        .memory_read_data(memory_read_data),
        .memory_stall(memory_stall),
        .memory_align_fault(memory_align_fault),
        .memory_sc_fail(memory_sc_fail),
        .HSEL(cpu_hsel),
        .HWRITE(cpu_hwrite),
        .HTRANS(cpu_htrans),
        .HSIZE(cpu_hsize),
        .HPROT(cpu_hprot),
        .HADDR(cpu_haddr),
        .HWDATA(cpu_hwdata),
        .HRDATA(cpu_hrdata),
        .HREADY(cpu_hready), .HRESP(1'b0)
    );

    ahb_4_to_1_arbiter u_d_arbiter (
        .clk(clk),
        .rst_n(rst_n),
        .s_HSEL(bus_hsel),
        .s_HADDR(bus_haddr),
        .s_HWRITE(bus_hwrite),
        .s_HSIZE(bus_hsize),
        .s_HTRANS(bus_htrans),
        .s_HPROT(bus_hprot),
        .s_HWDATA(bus_hwdata),
        .s_HRDATA(bridge_hrdata),
        .s_HREADY(bus_hready),
        .m0_HADDR(cpu_haddr),
        .m0_HWRITE(cpu_hwrite),
        .m0_HSIZE(cpu_hsize),
        .m0_HTRANS(cpu_htrans),
        .m0_HPROT(cpu_hprot),
        .m0_HWDATA(cpu_hwdata),
        .m0_HRDATA(cpu_hrdata),
        .m0_HREADY(cpu_hready),
        .m1_HADDR(32'd0), .m1_HWRITE(1'b0), .m1_HSIZE(3'd0), .m1_HTRANS(2'd0),
        .m1_HPROT(4'd0), .m1_HWDATA(32'd0), .m1_HRDATA(), .m1_HREADY(),
        .m2_HADDR(32'd0), .m2_HWRITE(1'b0), .m2_HSIZE(3'd0), .m2_HTRANS(2'd0),
        .m2_HPROT(4'd0), .m2_HWDATA(32'd0), .m2_HRDATA(), .m2_HREADY(),
        .m3_HADDR(32'd0), .m3_HWRITE(1'b0), .m3_HSIZE(3'd0), .m3_HTRANS(2'd0),
        .m3_HPROT(4'd0), .m3_HWDATA(32'd0), .m3_HRDATA(), .m3_HREADY()
    );

    assign periph_hsel = bus_hsel && (bus_haddr[31:16] == 16'h1000);
    assign bus_hready = periph_hsel ? bridge_hready : 1'b1;

    ahb_to_apb_bridge u_d_bridge (
        .clk(clk),
        .rst_n(rst_n),
        .HSEL(periph_hsel),
        .HWRITE(bus_hwrite),
        .HTRANS(bus_htrans),
        .HSIZE(bus_hsize),
        .HADDR(bus_haddr),
        .HWDATA(bus_hwdata),
        .HRDATA(bridge_hrdata),
        .HREADY(bridge_hready),
        .PSEL(apb_psel),
        .PENABLE(apb_penable),
        .PWRITE(apb_pwrite),
        .PADDR(apb_paddr),
        .PWDATA(apb_pwdata),
        .PRDATA(32'h1234_5678),
        .PREADY(1'b1),
        .PSLVERR(1'b0)
    );

    initial begin
        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        memory_address = 32'h1000_0080;
        memory_read = 1'b1;

        wait (periph_hsel);
        if (bus_haddr !== 32'h1000_0080)
            $fatal(1, "wrong peripheral address: %08x", bus_haddr);
        @(posedge clk);
        @(negedge clk);
        memory_read = 1'b0;

        wait (apb_psel);
        if (apb_paddr !== 32'h1000_0080)
            $fatal(1, "wrong APB address: %08x", apb_paddr);
        wait (apb_penable);
        if (!apb_psel)
            $fatal(1, "PENABLE asserted without PSEL");
        wait (bridge_hready && !apb_psel);

        $display("[dport_apb_path_tb] RESULT: PASS");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "timeout waiting for the peripheral transfer");
    end
endmodule