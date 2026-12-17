// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module axim_vga_tb;
    localparam int AXA = 32;
    localparam int AXD = 32;

    reg                   clk;
    reg                   rst_n;
    reg  [AXA-1:0]        awaddr;
    reg  [7:0]            awlen;
    reg  [2:0]            awsize;
    reg  [1:0]            awburst;
    reg                   awvalid;
    wire                  awready;
    reg  [AXD-1:0]        wdata;
    reg  [(AXD/8)-1:0]    wstrb;
    reg                   wlast;
    reg                   wvalid;
    wire                  wready;
    wire [1:0]            bresp;
    wire                  bvalid;
    reg                   bready;
    reg  [AXA-1:0]        araddr;
    reg  [7:0]            arlen;
    reg  [2:0]            arsize;
    reg  [1:0]            arburst;
    reg                   arvalid;
    wire                  arready;
    wire [AXD-1:0]        rdata;
    wire [1:0]            rresp;
    wire                  rvalid;
    wire                  rlast;
    reg                   rready;

    integer pass_count;
    integer fail_count;

    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Clocking block: every wait is on cb, and the DUT's outputs are read as sampled
    // just before each rising edge (#1step). Reading them straight after
    // @(posedge clk) raced the DUT's own update at that edge, and simulators
    // resolve that race differently.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge clk);
        default input #1step;
        input awready, wready, bresp, bvalid,
              arready, rdata, rresp, rvalid,
              rlast;
    endclocking

    task automatic axi_write_single(input [AXA-1:0] addr, input [AXD-1:0] data);
    begin
        awaddr  = addr;
        awlen   = 8'd0;
        awsize  = 3'd2;
        awburst = 2'b01;
        awvalid = 1'b1;
        while (!cb.awready) @(cb);
        @(cb);
        awvalid = 1'b0;

        wdata  = data;
        wstrb  = '1;
        wlast  = 1'b1;
        wvalid = 1'b1;
        while (!cb.wready) @(cb);
        @(cb);
        wvalid = 1'b0;

        bready = 1'b1;
        while (!cb.bvalid) @(cb);
        if (cb.bresp == 2'b00) pass_count = pass_count + 1;
        else fail_count = fail_count + 1;
        @(cb);
        bready = 1'b0;
    end
    endtask

    task automatic axi_read_single(input [AXA-1:0] addr, input [AXD-1:0] exp_data);
    begin
        araddr  = addr;
        arlen   = 8'd0;
        arsize  = 3'd2;
        arburst = 2'b01;
        arvalid = 1'b1;
        while (!cb.arready) @(cb);
        @(cb);
        arvalid = 1'b0;

        rready = 1'b1;
        while (!cb.rvalid) @(cb);
        if ((cb.rresp == 2'b00) && (cb.rdata == exp_data) && cb.rlast) pass_count = pass_count + 1;
        else fail_count = fail_count + 1;
        @(cb);
        rready = 1'b0;
    end
    endtask

    task automatic axi_write_reg(input [AXA-1:0] addr, input [AXD-1:0] data);
    begin
        axi_write_single(addr, data);
    end
    endtask

    axim_vga
    #(
        .AXA(AXA),
        .AXD(AXD),
        .AXB(AXD/8),
        .MAX_WIDTH(16),
        .MAX_HEIGHT(16),
        .H_ACTIVE(16),
        .V_ACTIVE(16)
    ) dut (
        .s_axim_clk   (clk),
        .s_axim_rst_n  (rst_n),
        .s_axim_awaddr(awaddr),
        .s_axim_awlen (awlen),
        .s_axim_awsize(awsize),
        .s_axim_awburst(awburst),
        .s_axim_awvalid(awvalid),
        .s_axim_awready(awready),
        .s_axim_wdata (wdata),
        .s_axim_wstrb (wstrb),
        .s_axim_wlast (wlast),
        .s_axim_wvalid(wvalid),
        .s_axim_wready(wready),
        .s_axim_bresp (bresp),
        .s_axim_bvalid(bvalid),
        .s_axim_bready(bready),
        .s_axim_araddr(araddr),
        .s_axim_arlen (arlen),
        .s_axim_arsize(arsize),
        .s_axim_arburst(arburst),
        .s_axim_arvalid(arvalid),
        .s_axim_arready(arready),
        .s_axim_rdata (rdata),
        .s_axim_rresp (rresp),
        .s_axim_rvalid(rvalid),
        .s_axim_rlast (rlast),
        .s_axim_rready(rready),
        .i_red        ('0),
        .i_green      ('0),
        .i_blue       ('0),
        .o_vga_r      (),
        .o_vga_g      (),
        .o_vga_b      (),
        .o_hsync      (),
        .o_vsync      (),
        .o_vga_sync   (),
        .o_vga_blank  (),
        .o_vga_clock  ()
    );

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        awaddr = '0;
        awlen = '0;
        awsize = '0;
        awburst = '0;
        awvalid = 1'b0;
        wdata = '0;
        wstrb = '0;
        wlast = 1'b0;
        wvalid = 1'b0;
        bready = 1'b0;
        araddr = '0;
        arlen = '0;
        arsize = '0;
        arburst = '0;
        arvalid = 1'b0;
        rready = 1'b0;
        pass_count = 0;
        fail_count = 0;

        repeat (5) @(cb);
        rst_n = 1'b1;
        repeat (2) @(cb);

        axi_write_single(32'h0000_1000, 32'h00AA_5511);
        axi_read_single(32'h0000_1000, 32'h00AA_5511);
        axi_read_single(32'h0000_0000, 32'h5647_4158);
        axi_write_reg(32'h0000_0014, 32'h0012_3456);
        axi_read_single(32'h0000_0014, 32'h0012_3456);
        axi_write_reg(32'h0000_0010, 32'h0000_0003);
        axi_read_single(32'h0000_0010, 32'h0000_0003);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("[TEST] PASSED");
        end else begin
            $display("[TEST] FAILED");
            $fatal(1);
        end
        $finish;
    end
endmodule
`default_nettype wire
