`timescale 1ns/1ps

module ahb_4_to_1_arbiter_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic slave_ready = 1'b1;
    logic [31:0] slave_rdata = 32'd0;
    logic [31:0] m0_addr = 32'd0;
    logic [1:0] m0_trans = 2'b00;
    logic [31:0] m1_addr = 32'd0;
    logic [1:0] m1_trans = 2'b00;

    wire slave_sel;
    wire [31:0] slave_addr;
    wire [1:0] slave_trans;
    wire [31:0] m0_rdata;
    wire m0_ready;
    wire [31:0] m1_rdata;
    wire m1_ready;

    always #5 clk = ~clk;

    ahb_4_to_1_arbiter dut (
        .clk(clk),
        .rst_n(rst_n),
        .s_HSEL(slave_sel),
        .s_HADDR(slave_addr),
        .s_HWRITE(),
        .s_HSIZE(),
        .s_HTRANS(slave_trans),
        .s_HPROT(),
        .s_HWDATA(),
        .s_HRDATA(slave_rdata),
        .s_HREADY(slave_ready),
        .m0_HADDR(m0_addr), .m0_HWRITE(1'b0), .m0_HSIZE(3'd2),
        .m0_HTRANS(m0_trans), .m0_HPROT(4'd0), .m0_HWDATA(32'd0),
        .m0_HRDATA(m0_rdata), .m0_HREADY(m0_ready),
        .m1_HADDR(m1_addr), .m1_HWRITE(1'b0), .m1_HSIZE(3'd2),
        .m1_HTRANS(m1_trans), .m1_HPROT(4'd0), .m1_HWDATA(32'd0),
        .m1_HRDATA(m1_rdata), .m1_HREADY(m1_ready),
        .m2_HADDR(32'd0), .m2_HWRITE(1'b0), .m2_HSIZE(3'd0), .m2_HTRANS(2'd0),
        .m2_HPROT(4'd0), .m2_HWDATA(32'd0), .m2_HRDATA(), .m2_HREADY(),
        .m3_HADDR(32'd0), .m3_HWRITE(1'b0), .m3_HSIZE(3'd0), .m3_HTRANS(2'd0),
        .m3_HPROT(4'd0), .m3_HWDATA(32'd0), .m3_HRDATA(), .m3_HREADY()
    );

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        m0_addr = 32'h1000_0084;
        m0_trans = 2'b10;
        wait (slave_sel && slave_addr == 32'h1000_0084);
        @(posedge clk);

        @(negedge clk);
        m0_trans = 2'b00;
        m1_addr = 32'h1000_008c;
        m1_trans = 2'b10;
        slave_ready = 1'b0;
        slave_rdata = 32'h1111_2222;
        repeat (2) begin
            @(posedge clk);
            #1;
            if (m0_ready || m1_ready)
                $fatal(1, "a master advanced while the selected response was stalled");
            if (m0_rdata !== 32'd0 || m1_rdata !== 32'd0)
                $fatal(1, "stalled response data leaked to a non-completing master");
        end

        @(negedge clk);
        slave_ready = 1'b1;
        #1;
        if (!m0_ready || m1_ready || m0_rdata !== 32'h1111_2222)
            $fatal(1, "master 0 did not exclusively receive its response");
        @(posedge clk);
        #1;
        if (!slave_sel || slave_addr !== 32'h1000_008c || slave_trans[1] !== 1'b1)
            $fatal(1, "master 1 request was not granted after master 0 completed");

        @(negedge clk);
        m0_addr = 32'h1000_0090;
        m0_trans = 2'b10;
        @(posedge clk);
        #1;
        if (!slave_sel || slave_addr !== 32'h1000_0090 || slave_trans[1] !== 1'b1)
            $fatal(1, "master 0 did not receive the next address grant");

        @(negedge clk);
        m1_trans = 2'b00;
        slave_ready = 1'b0;
        slave_rdata = 32'h3333_4444;
        repeat (2) begin
            @(posedge clk);
            #1;
            if (m0_ready || m1_ready)
                $fatal(1, "address owner advanced while slave inserted wait states");
        end

        @(negedge clk);
        slave_ready = 1'b1;
        #1;
        if (!m1_ready || !m0_ready || m1_rdata !== 32'h3333_4444 || m0_rdata !== 32'd0)
            $fatal(1, "overlapped address/data phases were not routed independently");

        $display("[ahb_4_to_1_arbiter_tb] RESULT: PASS");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "timeout waiting for arbiter phases");
    end
endmodule