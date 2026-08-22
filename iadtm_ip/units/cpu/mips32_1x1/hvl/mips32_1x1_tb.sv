`default_nettype none
`timescale 1ns/1ps

module mips32_1x1_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic i_HREADY = 1'b1;
    logic d_HREADY = 1'b1;
    wire i_HSEL;
    wire [31:0] i_HADDR;
    wire i_HWRITE;
    wire [2:0] i_HSIZE;
    wire [1:0] i_HTRANS;
    wire [3:0] i_HPROT;
    wire [31:0] i_HWDATA;
    wire d_HSEL;
    wire [31:0] d_HADDR;
    wire d_HWRITE;
    wire [2:0] d_HSIZE;
    wire [1:0] d_HTRANS;
    wire [3:0] d_HPROT;
    wire [31:0] d_HWDATA;

    always #5ns clk = ~clk;

    mips32_1x1 u_dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_HSEL(i_HSEL),
        .i_HADDR(i_HADDR),
        .i_HWRITE(i_HWRITE),
        .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS),
        .i_HPROT(i_HPROT),
        .i_HWDATA(i_HWDATA),
        .i_HRDATA(32'b0),
        .i_HREADY(i_HREADY),
        .i_HRESP(2'b0),
        .d_HSEL(d_HSEL),
        .d_HADDR(d_HADDR),
        .d_HWRITE(d_HWRITE),
        .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS),
        .d_HPROT(d_HPROT),
        .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'b0),
        .d_HREADY(d_HREADY),
        .d_HRESP(2'b0)
    );

    initial begin
        logic [31:0] stalled_addr;
        bit fetch_seen = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        repeat (100) begin
            @(posedge clk);
            if (i_HSEL && i_HTRANS[1]) begin
                fetch_seen = 1'b1;
                stalled_addr = i_HADDR;
                i_HREADY = 1'b0;
                repeat (4) begin
                    @(posedge clk);
                    if (i_HADDR !== stalled_addr)
                        $fatal(1, "instruction address changed while stalled");
                end
                i_HREADY = 1'b1;
                break;
            end
        end

        if (!fetch_seen)
            $fatal(1, "instruction fetch did not begin");

        $display("PASS: mips32_1x1 reset, fetch, and wait-state smoke");
        $finish;
    end

    initial begin
        #20us;
        $fatal(1, "mips32_1x1 timeout");
    end
endmodule
`default_nettype wire
