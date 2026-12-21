// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

module ahb_decoder_tb;

    localparam int A = 32;
    localparam int D = 32;

    logic clk = 1'b0;
    logic rst_n = 1'b0;

    logic         m_HSEL = 1'b0;
    logic         m_HWRITE = 1'b0;
    logic [1:0]   m_HTRANS = 2'b00;
    logic [2:0]   m_HSIZE = 3'b010;
    logic [3:0]   m_HPROT = 4'b0011;
    logic [A-1:0] m_HADDR = '0;
    logic [D-1:0] m_HWDATA = '0;
    wire [D-1:0]  m_HRDATA;
    wire          m_HREADY;

    wire          s0_HSEL;
    wire          s0_HWRITE;
    wire [1:0]    s0_HTRANS;
    wire [2:0]    s0_HSIZE;
    wire [A-1:0]  s0_HADDR;
    wire [D-1:0]  s0_HWDATA;
    logic [D-1:0] s0_HRDATA = 32'hB007_0000;
    logic         s0_HREADY = 1'b1;

    wire          s1_HSEL;
    wire          s1_HWRITE;
    wire [1:0]    s1_HTRANS;
    wire [2:0]    s1_HSIZE;
    wire [A-1:0]  s1_HADDR;
    wire [D-1:0]  s1_HWDATA;
    logic [D-1:0] s1_HRDATA = 32'hCAFE_0001;
    logic         s1_HREADY = 1'b1;

    wire          s2_HSEL;
    wire          s2_HWRITE;
    wire [1:0]    s2_HTRANS;
    wire [2:0]    s2_HSIZE;
    wire [A-1:0]  s2_HADDR;
    wire [D-1:0]  s2_HWDATA;
    logic [D-1:0] s2_HRDATA = 32'hDD22_0002;
    logic         s2_HREADY = 1'b1;

    int pass_count = 0;
    int fail_count = 0;

    always #5ns clk = ~clk;

    ahb_decoder #(
        .A (A),
        .D (D)
    ) u_dut (
        .clk       (clk),
        .rst_n      (rst_n),
        .m_HSEL    (m_HSEL),
        .m_HWRITE  (m_HWRITE),
        .m_HTRANS  (m_HTRANS),
        .m_HSIZE   (m_HSIZE),
        .m_HPROT   (m_HPROT),
        .m_HADDR   (m_HADDR),
        .m_HWDATA  (m_HWDATA),
        .m_HRDATA  (m_HRDATA),
        .m_HREADY  (m_HREADY),
        .s0_HSEL   (s0_HSEL),
        .s0_HWRITE (s0_HWRITE),
        .s0_HTRANS (s0_HTRANS),
        .s0_HSIZE  (s0_HSIZE),
        .s0_HADDR  (s0_HADDR),
        .s0_HWDATA (s0_HWDATA),
        .s0_HRDATA (s0_HRDATA),
        .s0_HREADY (s0_HREADY),
        .s1_HSEL   (s1_HSEL),
        .s1_HWRITE (s1_HWRITE),
        .s1_HTRANS (s1_HTRANS),
        .s1_HSIZE  (s1_HSIZE),
        .s1_HADDR  (s1_HADDR),
        .s1_HWDATA (s1_HWDATA),
        .s1_HRDATA (s1_HRDATA),
        .s1_HREADY (s1_HREADY),
        .s2_HSEL   (s2_HSEL),
        .s2_HWRITE (s2_HWRITE),
        .s2_HTRANS (s2_HTRANS),
        .s2_HSIZE  (s2_HSIZE),
        .s2_HADDR  (s2_HADDR),
        .s2_HWDATA (s2_HWDATA),
        .s2_HRDATA (s2_HRDATA),
        .s2_HREADY (s2_HREADY)
    );

    task automatic check(input string label, input logic condition);
        if (condition === 1'b1) begin
            $display("[PASS] %s", label);
            pass_count++;
        end else begin
            $display("[FAIL] %s", label);
            fail_count++;
        end
    endtask

    task automatic drive_address(input logic [A-1:0] address);
        m_HSEL = 1'b1;
        m_HTRANS = 2'b10;
        m_HADDR = address;
        #1ns;
    endtask

    initial begin
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        drive_address(32'h1FC0_0040);
        check("boot address selects only slave 0", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b001);
        @(posedge clk);
        #1ns;
        check("boot response is returned", m_HREADY && m_HRDATA == s0_HRDATA);

        @(negedge clk);
        drive_address(32'h1000_0080);
        check("peripheral address selects only slave 1", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b010);
        @(posedge clk);
        #1ns;
        check("peripheral response is returned", m_HREADY && m_HRDATA == s1_HRDATA);

        @(negedge clk);
        s2_HREADY = 1'b0;
        drive_address(32'h0123_4560);
        check("DDR address selects only slave 2", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b100);
        @(posedge clk);
        #1ns;
        check("DDR wait state reaches master", !m_HREADY && m_HRDATA == s2_HRDATA);

        m_HADDR = 32'h1000_0000;
        #1ns;
        check("stalled DDR response remains selected", !m_HREADY && m_HRDATA == s2_HRDATA);
        check("no slave sees the next address during the stall", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b000);
        s2_HREADY = 1'b1;
        #1ns;
        check("the next address is presented as the stall ends", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b010);
        check("DDR transfer completes after wait release", m_HREADY && m_HRDATA == s2_HRDATA);

        @(posedge clk);
        @(negedge clk);
        drive_address(32'h4000_0000);
        check("unmapped address selects no slave", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b000);
        @(posedge clk);
        #1ns;
        check("unmapped address returns default response", m_HREADY && m_HRDATA == '0);

        // The MMU never makes this address from kseg0 or kseg1 (BUG-094)
        @(negedge clk);
        drive_address(32'h8000_0000);
        check("DDR window is not decoded at its kseg0 virtual address", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b000);
        drive_address(32'h0FFF_FFFC);
        check("last DDR word selects only slave 2", {s2_HSEL, s1_HSEL, s0_HSEL} == 3'b100);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count != 0)
            $fatal(1, "AHB decoder regression failed");
        $finish;
    end

endmodule

`default_nettype wire
