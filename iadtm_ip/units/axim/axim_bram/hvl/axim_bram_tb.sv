//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_bram_tb.sv
// Module:      axim_bram_tb
// Description: Directed self-checking testbench for axim_bram.
//              Drives AXI4 write and read bursts directly (no VIP dependency) and
//              checks that data read back matches data written.
//
// Test Plan:
//   T1: Reset - verify DUT exits reset cleanly.
//   T2: Single-beat write then read at address 0; compare data.
//   T3: Burst write (4 beats) followed by burst read; compare each beat.
//   T4: Two independent addresses, write then read both; verify no aliasing.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_bram_tb;

    //-----------------------------------------------------------------------------------
    // Parameters - match axim_bram defaults
    //-----------------------------------------------------------------------------------
    localparam integer AXI =  1;
    localparam integer AXA = 12;
    localparam integer AXL =  8;
    localparam integer AXS =  3;
    localparam integer AXT =  2;
    localparam integer AXP =  3;
    localparam integer AXC =  3;
    localparam integer AXD = 64;
    localparam integer AXB =  8;
    localparam integer AXR =  2;
    localparam integer BRAM_DEPTH = 4096;
    localparam integer MAX_BURST  = 8;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg           clk  = 1'b0;
    reg           rstn = 1'b0;

    reg  [AXA-1:0] s_axim_awaddr  = 0;
    reg  [AXL-1:0] s_axim_awlen   = 0;
    reg  [AXS-1:0] s_axim_awsize  = 0;
    reg  [AXT-1:0] s_axim_awburst = 0;
    reg            s_axim_awvalid = 1'b0;
    wire           s_axim_awready;

    reg  [AXD-1:0] s_axim_wdata  = 0;
    reg  [AXB-1:0] s_axim_wstrb  = 0;
    reg            s_axim_wlast  = 1'b0;
    reg            s_axim_wvalid = 1'b0;
    wire           s_axim_wready;

    wire [AXR-1:0] s_axim_bresp;
    wire           s_axim_bvalid;
    reg            s_axim_bready = 1'b1;

    reg  [AXA-1:0] s_axim_araddr  = 0;
    reg  [AXL-1:0] s_axim_arlen   = 0;
    reg  [AXS-1:0] s_axim_arsize  = 0;
    reg  [AXT-1:0] s_axim_arburst = 0;
    reg            s_axim_arvalid = 1'b0;
    wire           s_axim_arready;

    wire [AXD-1:0] s_axim_rdata;
    wire [AXR-1:0] s_axim_rresp;
    wire           s_axim_rlast;
    wire           s_axim_rvalid;
    reg            s_axim_rready = 1'b1;

    //-----------------------------------------------------------------------------------
    // Shared data buffers used by write/read tasks
    //-----------------------------------------------------------------------------------
    reg [AXD-1:0] wr_buf [0:MAX_BURST-1];
    reg [AXD-1:0] rd_buf [0:MAX_BURST-1];

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Loop index
    //-----------------------------------------------------------------------------------
    integer b_idx;

    //-----------------------------------------------------------------------------------
    // Clock - 10 ns period (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin
        #50000;
        $display("[TIMEOUT] Test timed out at %0t ns", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT instantiation
    //-----------------------------------------------------------------------------------
    axim_bram
    #(  .AXI        ( AXI        ),
        .AXA        ( AXA        ),
        .AXL        ( AXL        ),
        .AXS        ( AXS        ),
        .AXT        ( AXT        ),
        .AXP        ( AXP        ),
        .AXC        ( AXC        ),
        .AXD        ( AXD        ),
        .AXB        ( AXB        ),
        .AXR        ( AXR        ),
        .BRAM_DEPTH ( BRAM_DEPTH ))
    u_dut
    (   .s_axim_clk     ( clk            ),
        .s_axim_rstn    ( rstn           ),
        .s_axim_awaddr  ( s_axim_awaddr  ),
        .s_axim_awlen   ( s_axim_awlen   ),
        .s_axim_awsize  ( s_axim_awsize  ),
        .s_axim_awburst ( s_axim_awburst ),
        .s_axim_awvalid ( s_axim_awvalid ),
        .s_axim_awready ( s_axim_awready ),
        .s_axim_wdata   ( s_axim_wdata   ),
        .s_axim_wstrb   ( s_axim_wstrb   ),
        .s_axim_wlast   ( s_axim_wlast   ),
        .s_axim_wvalid  ( s_axim_wvalid  ),
        .s_axim_wready  ( s_axim_wready  ),
        .s_axim_bresp   ( s_axim_bresp   ),
        .s_axim_bvalid  ( s_axim_bvalid  ),
        .s_axim_bready  ( s_axim_bready  ),
        .s_axim_araddr  ( s_axim_araddr  ),
        .s_axim_arlen   ( s_axim_arlen   ),
        .s_axim_arsize  ( s_axim_arsize  ),
        .s_axim_arburst ( s_axim_arburst ),
        .s_axim_arvalid ( s_axim_arvalid ),
        .s_axim_arready ( s_axim_arready ),
        .s_axim_rdata   ( s_axim_rdata   ),
        .s_axim_rresp   ( s_axim_rresp   ),
        .s_axim_rlast   ( s_axim_rlast   ),
        .s_axim_rvalid  ( s_axim_rvalid  ),
        .s_axim_rready  ( s_axim_rready  ));

    //-----------------------------------------------------------------------------------
    // AXI Write Burst task
    //   addr  - byte address
    //   beats - number of data beats; reads wr_buf[0..beats-1]
    //-----------------------------------------------------------------------------------
    task axi_write_burst;
        input [AXA-1:0] addr;
        input integer   beats;
        integer i;
        begin
            @(posedge clk);
            s_axim_awaddr  <= addr;
            s_axim_awlen   <= beats - 1;
            s_axim_awsize  <= 3'b011;
            s_axim_awburst <= 2'b01;
            s_axim_awvalid <= 1'b1;
            @(posedge clk);
            while (!s_axim_awready) @(posedge clk);
            s_axim_awvalid <= 1'b0;

            for (i = 0; i < beats; i = i + 1) begin
                s_axim_wdata  <= wr_buf[i];
                s_axim_wstrb  <= {AXB{1'b1}};
                s_axim_wlast  <= (i == beats - 1) ? 1'b1 : 1'b0;
                s_axim_wvalid <= 1'b1;
                @(posedge clk);
                while (!s_axim_wready) @(posedge clk);
            end
            s_axim_wvalid <= 1'b0;
            s_axim_wlast  <= 1'b0;

            @(posedge clk);
            while (!s_axim_bvalid) @(posedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI Read Burst task
    //   addr  - byte address
    //   beats - number of data beats; stores into rd_buf[0..beats-1]
    //-----------------------------------------------------------------------------------
    task axi_read_burst;
        input [AXA-1:0] addr;
        input integer   beats;
        integer i;
        begin
            @(posedge clk);
            s_axim_araddr  <= addr;
            s_axim_arlen   <= beats - 1;
            s_axim_arsize  <= 3'b011;
            s_axim_arburst <= 2'b01;
            s_axim_arvalid <= 1'b1;
            @(posedge clk);
            while (!s_axim_arready) @(posedge clk);
            s_axim_arvalid <= 1'b0;

            for (i = 0; i < beats; i = i + 1) begin
                @(posedge clk);
                while (!s_axim_rvalid) @(posedge clk);
                rd_buf[i] = s_axim_rdata;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0]   lbl;
        input [AXD-1:0] got;
        input [AXD-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%016h  exp=0x%016h  @%0t ns",
                         lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%016h  @%0t ns", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $dumpfile("axim_bram.vcd");
        $dumpvars(0, axim_bram_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rstn = 1'b0;
        repeat(20) @(posedge clk);
        rstn = 1'b1;
        repeat(2) @(posedge clk);
        $display("[INFO] Out of reset @%0t ns", $realtime);

        // ------------------------------------------------------------------
        // T2: Single-beat write then read at address 0
        // ------------------------------------------------------------------
        $display("--- T2: Single-beat write/read at address 0 ---");
        wr_buf[0] = 64'hDEAD_BEEF_CAFE_BABE;
        axi_write_burst(12'h000, 1);
        axi_read_burst (12'h000, 1);
        check_eq("T2_beat0", rd_buf[0], 64'hDEAD_BEEF_CAFE_BABE);

        // ------------------------------------------------------------------
        // T3: 4-beat burst write then read at address 0x080
        // ------------------------------------------------------------------
        $display("--- T3: 4-beat burst write/read at address 0x080 ---");
        wr_buf[0] = 64'h0000_0001_1111_1111;
        wr_buf[1] = 64'h0000_0002_2222_2222;
        wr_buf[2] = 64'h0000_0003_3333_3333;
        wr_buf[3] = 64'h0000_0004_4444_4444;
        axi_write_burst(12'h080, 4);
        axi_read_burst (12'h080, 4);
        check_eq("T3_beat0", rd_buf[0], 64'h0000_0001_1111_1111);
        check_eq("T3_beat1", rd_buf[1], 64'h0000_0002_2222_2222);
        check_eq("T3_beat2", rd_buf[2], 64'h0000_0003_3333_3333);
        check_eq("T3_beat3", rd_buf[3], 64'h0000_0004_4444_4444);

        // ------------------------------------------------------------------
        // T4: Two independent addresses - no aliasing
        // ------------------------------------------------------------------
        $display("--- T4: Two independent addresses ---");
        wr_buf[0] = 64'hAAAA_AAAA_AAAA_AAAA;
        axi_write_burst(12'h100, 1);
        wr_buf[0] = 64'hBBBB_BBBB_BBBB_BBBB;
        axi_write_burst(12'h108, 1);
        axi_read_burst(12'h100, 1);
        check_eq("T4_addr_A", rd_buf[0], 64'hAAAA_AAAA_AAAA_AAAA);
        axi_read_burst(12'h108, 1);
        check_eq("T4_addr_B", rd_buf[0], 64'hBBBB_BBBB_BBBB_BBBB);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_bram_tb
`default_nettype wire
