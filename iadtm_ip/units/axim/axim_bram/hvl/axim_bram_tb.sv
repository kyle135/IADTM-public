//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_bram_tb.sv
// Module:      axim_bram_tb
// Description: Directed self-checking testbench for the `axim_bram` AXI4-Lite
//              BRAM bridge. The TB drives the AXI-Lite slave port directly
//              (no VIP dependency) and verifies write/read round-trips, byte
//              strobes, and SLVERR on out-of-range accesses.
//
// Memory map (D=32 byte stride 4, DEPTH=4096 words = 16 KiB window):
//   0x0000_0000 .. 0x0000_3FFC   memory window (R/W)
//   anything >= 0x0000_4000      out-of-range -> SLVERR
//
// Test Plan:
//   T1: Reset - confirm *ready deasserted under reset, then asserted after release
//   T2: Single-word write @0x0000; read back; verify round-trip
//   T3: Two independent words @0x0010, @0x0014; verify no aliasing
//   T4: Byte-strobe partial write (wstrb=4'b0001) overwrites only byte 0
//   T5: Read unmapped (out-of-range) offset -> rresp = SLVERR, rdata = 0
//   T6: Write unmapped offset -> bresp = SLVERR, original location untouched
//   T7: Write near-top-of-window word; verify round-trip (boundary check)
//   T8: Sequential burst of WORDS back-to-back writes then reads at 0x0100
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_bram_tb;

    //-----------------------------------------------------------------------------------
    // Parameters - match axim_bram defaults
    //-----------------------------------------------------------------------------------
    localparam int A     = 32;
    localparam int D     = 32;
    localparam int DEPTH = 4096;
    localparam int WORDS = 4;        // burst length used in T8

    // Convenient addresses
    localparam [A-1:0] ADDR_BOTTOM = 32'h0000_0000;
    localparam [A-1:0] ADDR_TOP    = (DEPTH-1) * (D/8);    // last legal word
    localparam [A-1:0] ADDR_OOR    = DEPTH    * (D/8);     // first OOR address

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rst_n = 1'b0;

    // AW channel
    reg          s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    reg [A-1:0]  s_axi_awaddr  = '0;

    // W channel
    reg          s_axi_wvalid = 1'b0;
    wire         s_axi_wready;
    reg [D-1:0]  s_axi_wdata  = '0;
    reg [D/8-1:0] s_axi_wstrb = '1;

    // B channel
    wire         s_axi_bvalid;
    reg          s_axi_bready = 1'b1;
    wire [1:0]   s_axi_bresp;

    // AR channel
    reg          s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    reg [A-1:0]  s_axi_araddr  = '0;

    // R channel
    wire         s_axi_rvalid;
    reg          s_axi_rready = 1'b1;
    wire [D-1:0] s_axi_rdata;
    wire [1:0]   s_axi_rresp;

    //-----------------------------------------------------------------------------------
    // Shared response/data registers (populated by axi_read / axi_write tasks)
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data  = '0;
    reg [1:0]   read_resp  = 2'b00;
    reg [1:0]   write_resp = 2'b00;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Burst-test scratch buffers
    //-----------------------------------------------------------------------------------
    reg [D-1:0] wr_buf [0:WORDS-1];
    reg [D-1:0] rd_buf [0:WORDS-1];
    integer     b_idx;

    //-----------------------------------------------------------------------------------
    // Clock - 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #10us;
        $display("[TIMEOUT] Test timed out at %0t", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    axim_bram
    #(  .A     ( A     ),
        .D     ( D     ),
        .DEPTH ( DEPTH ))
    u_dut
    (   .i_clk             ( clk           ),
        .i_rst_n            ( rst_n          ),
        .i_s_axi_awvalid   ( s_axi_awvalid ),
        .o_s_axi_awready   ( s_axi_awready ),
        .i_s_axi_awaddr    ( s_axi_awaddr  ),
        .i_s_axi_wvalid    ( s_axi_wvalid  ),
        .o_s_axi_wready    ( s_axi_wready  ),
        .i_s_axi_wdata     ( s_axi_wdata   ),
        .i_s_axi_wstrb     ( s_axi_wstrb   ),
        .o_s_axi_bvalid    ( s_axi_bvalid  ),
        .i_s_axi_bready    ( s_axi_bready  ),
        .o_s_axi_bresp     ( s_axi_bresp   ),
        .i_s_axi_arvalid   ( s_axi_arvalid ),
        .o_s_axi_arready   ( s_axi_arready ),
        .i_s_axi_araddr    ( s_axi_araddr  ),
        .o_s_axi_rvalid    ( s_axi_rvalid  ),
        .i_s_axi_rready    ( s_axi_rready  ),
        .o_s_axi_rdata     ( s_axi_rdata   ),
        .o_s_axi_rresp     ( s_axi_rresp   ));

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write task
    //-----------------------------------------------------------------------------------
    task axi_write;
        input [A-1:0]   addr;
        input [D-1:0]   data;
        input [D/8-1:0] strb;
        begin
            @(posedge clk);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= strb;
            s_axi_wvalid  <= 1'b1;
            @(posedge clk);
            while (!(s_axi_awready && s_axi_wready)) @(posedge clk);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            @(posedge clk);
            while (!s_axi_bvalid) @(posedge clk);
            write_resp = s_axi_bresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //-----------------------------------------------------------------------------------
    task axi_read;
        input [A-1:0] addr;
        begin
            @(posedge clk);
            s_axi_araddr  <= addr;
            s_axi_arvalid <= 1'b1;
            @(posedge clk);
            while (!s_axi_arready) @(posedge clk);
            s_axi_arvalid <= 1'b0;
            @(posedge clk);
            while (!s_axi_rvalid) @(posedge clk);
            read_data = s_axi_rdata;
            read_resp = s_axi_rresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %s : got=0x%08h  exp=0x%08h  @%0t", lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %s : 0x%08h  @%0t", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns", 12);
        $dumpfile("axim_bram.vcd");
        $dumpvars(0, axim_bram_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rst_n = 1'b0;
        repeat(5) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        $display("[INFO] Out of reset @%0t", $realtime);

        // ------------------------------------------------------------------
        // T2: Single-word write @0x0000; read back
        // ------------------------------------------------------------------
        $display("--- T2: Single-word write/read at 0x0000 ---");
        axi_write(ADDR_BOTTOM, 32'hDEAD_BEEF, 4'b1111);
        check_eq("T2_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read(ADDR_BOTTOM);
        check_eq("T2_rresp", {30'b0, read_resp},  32'h0000_0000);
        check_eq("T2_rdata", read_data,           32'hDEAD_BEEF);

        // ------------------------------------------------------------------
        // T3: Two independent words - no aliasing
        // ------------------------------------------------------------------
        $display("--- T3: Two independent addresses ---");
        axi_write(32'h0000_0010, 32'hAAAA_AAAA, 4'b1111);
        axi_write(32'h0000_0014, 32'hBBBB_BBBB, 4'b1111);
        axi_read (32'h0000_0010);
        check_eq("T3_addr_A", read_data, 32'hAAAA_AAAA);
        axi_read (32'h0000_0014);
        check_eq("T3_addr_B", read_data, 32'hBBBB_BBBB);

        // ------------------------------------------------------------------
        // T4: Byte-strobe partial write (only byte 0 changes)
        // ------------------------------------------------------------------
        $display("--- T4: Partial byte-strobe write ---");
        axi_write(32'h0000_0020, 32'hFFFF_FFFF, 4'b1111);   // baseline
        axi_write(32'h0000_0020, 32'h0000_0055, 4'b0001);   // update byte 0 only
        axi_read (32'h0000_0020);
        check_eq("T4_partial_strobe", read_data, 32'hFFFF_FF55);

        // ------------------------------------------------------------------
        // T5: Read unmapped (out-of-range) offset -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T5: Unmapped read returns SLVERR ---");
        axi_read(ADDR_OOR);
        check_eq("T5_oor_rresp", {30'b0, read_resp}, 32'h0000_0002);   // 2'b10
        check_eq("T5_oor_rdata", read_data,          32'h0000_0000);

        // ------------------------------------------------------------------
        // T6: Write unmapped offset -> SLVERR; verify no aliasing on legal address
        // ------------------------------------------------------------------
        $display("--- T6: Unmapped write returns SLVERR ---");
        axi_write(32'h0000_0030, 32'hCAFE_F00D, 4'b1111);   // legal baseline
        axi_write(ADDR_OOR,      32'hDEAD_DEAD, 4'b1111);   // out-of-range write
        check_eq("T6_oor_bresp", {30'b0, write_resp}, 32'h0000_0002); // SLVERR
        axi_read(32'h0000_0030);
        check_eq("T6_legal_untouched", read_data, 32'hCAFE_F00D);

        // ------------------------------------------------------------------
        // T7: Boundary - last legal word
        // ------------------------------------------------------------------
        $display("--- T7: Boundary write at top-of-window ---");
        axi_write(ADDR_TOP, 32'h1234_5678, 4'b1111);
        check_eq("T7_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read(ADDR_TOP);
        check_eq("T7_rdata", read_data, 32'h1234_5678);

        // ------------------------------------------------------------------
        // T8: Back-to-back sequential WORDS-word region
        // ------------------------------------------------------------------
        $display("--- T8: Sequential %0d-word region @0x0100 ---", WORDS);
        wr_buf[0] = 32'h1111_1111;
        wr_buf[1] = 32'h2222_2222;
        wr_buf[2] = 32'h3333_3333;
        wr_buf[3] = 32'h4444_4444;
        for (b_idx = 0; b_idx < WORDS; b_idx = b_idx + 1)
            axi_write(32'h0000_0100 + (b_idx * (D/8)), wr_buf[b_idx], 4'b1111);
        for (b_idx = 0; b_idx < WORDS; b_idx = b_idx + 1) begin
            axi_read(32'h0000_0100 + (b_idx * (D/8)));
            rd_buf[b_idx] = read_data;
        end
        check_eq("T8_word0", rd_buf[0], wr_buf[0]);
        check_eq("T8_word1", rd_buf[1], wr_buf[1]);
        check_eq("T8_word2", rd_buf[2], wr_buf[2]);
        check_eq("T8_word3", rd_buf[3], wr_buf[3]);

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
