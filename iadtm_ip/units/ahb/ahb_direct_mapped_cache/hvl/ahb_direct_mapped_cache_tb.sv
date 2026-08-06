`timescale 1ns/1ps

module ahb_direct_mapped_cache_tb;
    localparam int A = 32;
    localparam int D = 32;

    logic clk = 1'b0;
    logic rstn = 1'b0;

    logic s_hsel = 1'b0;
    logic [1:0] s_htrans = 2'b00;
    logic s_hwrite = 1'b0;
    logic [2:0] s_hsize = 3'b010;
    logic [A-1:0] s_haddr = '0;
    logic [D-1:0] s_hwdata = '0;
    logic [D-1:0] s_hrdata;
    logic s_hready;

    logic m_hsel;
    logic [1:0] m_htrans;
    logic m_hwrite;
    logic [2:0] m_hsize;
    logic [A-1:0] m_haddr;
    logic [D-1:0] m_hwdata;
    logic [D-1:0] m_hrdata = 32'hfeed_f00d;
    logic m_hready = 1'b1;

    always #5 clk = ~clk;

    ahb_direct_mapped_cache #( .A(A), .D(D) ) dut (
        .i_clk      (clk),
        .i_rstn     (rstn),
        .i_s_HSEL   (s_hsel),
        .i_s_HTRANS (s_htrans),
        .s_HWRITE   (s_hwrite),
        .s_HSIZE    (s_hsize),
        .s_HADDR    (s_haddr),
        .s_HWDATA   (s_hwdata),
        .s_HRDATA   (s_hrdata),
        .s_HREADY   (s_hready),
        .m_HSEL     (m_hsel),
        .m_HTRANS   (m_htrans),
        .m_HWRITE   (m_hwrite),
        .m_HSIZE    (m_hsize),
        .m_HADDR    (m_haddr),
        .m_HWDATA   (m_hwdata),
        .m_HRDATA   (m_hrdata),
        .m_HREADY   (m_hready)
    );

    task automatic drive_ahb_write(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b1;
            s_haddr = addr;
            s_hwdata = data;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (12) @(posedge clk);
        end
    endtask

    task automatic drive_ahb_read(input logic [A-1:0] addr);
        begin
            s_hsel = 1'b1;
            s_htrans = 2'b10;
            s_hwrite = 1'b0;
            s_haddr = addr;
            @(posedge clk);
            s_htrans = 2'b00;
            repeat (12) @(posedge clk);
        end
    endtask

    initial begin
        rstn = 1'b0;
        repeat (3) @(posedge clk);
        rstn = 1'b1;

        // Write a word into the cache and read it back.
        drive_ahb_write(32'h0000_0000, 32'hdead_beef);
        drive_ahb_read(32'h0000_0000);
        if (s_hrdata !== 32'hdead_beef) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected deadbeef, got %h", s_hrdata);
            $fatal(1);
        end

        // Write a second word in the same cache line and read it back.
        drive_ahb_write(32'h0000_0004, 32'h1234_5678);
        drive_ahb_read(32'h0000_0004);
        if (s_hrdata !== 32'h1234_5678) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected 12345678, got %h", s_hrdata);
            $fatal(1);
        end

        // Write and read a second cache entry on a different line to confirm
        // the wrapper handles distinct cache entries independently.
        drive_ahb_write(32'h0000_0010, 32'hc0de_f00d);
        drive_ahb_read(32'h0000_0010);
        if (s_hrdata !== 32'hc0de_f00d) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected c0def00d, got %h", s_hrdata);
            $fatal(1);
        end

        // Read the first word again to confirm the earlier entry is still intact.
        drive_ahb_read(32'h0000_0000);
        if (s_hrdata !== 32'hdead_beef) begin
            $display("[ahb_direct_mapped_cache_tb] SIMULATION FAIL: expected deadbeef after second access, got %h", s_hrdata);
            $fatal(1);
        end

        $display("[ahb_direct_mapped_cache_tb] SIMULATION PASS");
        $finish;
    end
endmodule
