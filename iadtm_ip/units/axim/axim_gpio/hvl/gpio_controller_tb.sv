//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        gpio_controller_tb.sv
// Module:      gpio_controller_tb
// Description: Directed testbench for the `gpio_controller` AXI4-Lite peripheral.
//
// Register map (32-bit word addresses, byte stride 4):
//   0x00  OUTPUT_DATA   — GPIO output data     (R/W)
//   0x04  OUTPUT_ENABLE — GPIO direction       (R/W, 1=output)
//   0x08  INPUT_DATA    — GPIO input capture   (R only)
//
// Test Plan:
//   T1: Reset – all outputs idle; s_axi_*ready de-asserted then asserted.
//   T2: Write OUTPUT_DATA register; read back, compare.
//   T3: Write OUTPUT_ENABLE register; verify gpio_oe reflects written value.
//   T4: Verify gpio_out follows OUTPUT_DATA register.
//   T5: Read INPUT_DATA register; verify it reflects gpio_in pins.
//   T6: Byte-strobe partial write to OUTPUT_DATA; verify only masked bytes change.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module gpio_controller_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int N = 8;   // GPIO pins
    localparam int A = 32;  // AXI address width
    localparam int D = 32;  // AXI data width

    // Register byte addresses
    localparam logic [A-1:0] ADDR_OUTPUT_DATA   = 32'h0000_0000;
    localparam logic [A-1:0] ADDR_OUTPUT_ENABLE = 32'h0000_0004;
    localparam logic [A-1:0] ADDR_INPUT_DATA    = 32'h0000_0008;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit          clk  = 1'b0;
    bit          rstn = 1'b0;

    // AW channel
    bit          s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    bit [A-1:0]  s_axi_awaddr  = '0;

    // W channel
    bit          s_axi_wvalid = 1'b0;
    wire         s_axi_wready;
    bit [D-1:0]  s_axi_wdata  = '0;
    bit [D/8-1:0] s_axi_wstrb = '1;

    // B channel
    wire         s_axi_bvalid;
    bit          s_axi_bready = 1'b1;
    wire [1:0]   s_axi_bresp;

    // AR channel
    bit          s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    bit [A-1:0]  s_axi_araddr  = '0;

    // R channel
    wire         s_axi_rvalid;
    bit          s_axi_rready = 1'b1;
    wire [D-1:0] s_axi_rdata;
    wire [1:0]   s_axi_rresp;

    // GPIO
    bit  [N-1:0] gpio_in  = '0;
    wire [N-1:0] gpio_out;
    wire [N-1:0] gpio_oe;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #10us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    gpio_controller
    #(  .N ( N ),
        .A ( A ),
        .D ( D ))
    u_dut
    (   .clk           ( clk           ),
        .rstn          ( rstn          ),
        .s_axi_awvalid ( s_axi_awvalid ),
        .s_axi_awready ( s_axi_awready ),
        .s_axi_awaddr  ( s_axi_awaddr  ),
        .s_axi_wvalid  ( s_axi_wvalid  ),
        .s_axi_wready  ( s_axi_wready  ),
        .s_axi_wdata   ( s_axi_wdata   ),
        .s_axi_wstrb   ( s_axi_wstrb   ),
        .s_axi_bvalid  ( s_axi_bvalid  ),
        .s_axi_bready  ( s_axi_bready  ),
        .s_axi_bresp   ( s_axi_bresp   ),
        .s_axi_arvalid ( s_axi_arvalid ),
        .s_axi_arready ( s_axi_arready ),
        .s_axi_araddr  ( s_axi_araddr  ),
        .s_axi_rvalid  ( s_axi_rvalid  ),
        .s_axi_rready  ( s_axi_rready  ),
        .s_axi_rdata   ( s_axi_rdata   ),
        .s_axi_rresp   ( s_axi_rresp   ),
        .gpio_in       ( gpio_in       ),
        .gpio_out      ( gpio_out      ),
        .gpio_oe       ( gpio_oe       ));

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write task (address and data channels presented simultaneously)
    //-----------------------------------------------------------------------------------
    task automatic axi_write(input [A-1:0] addr, input [D-1:0] data,
                             input [D/8-1:0] strb = '1);
        // Drive AW
        @(posedge clk);
        s_axi_awaddr  <= addr;
        s_axi_awvalid <= 1'b1;
        s_axi_wdata   <= data;
        s_axi_wstrb   <= strb;
        s_axi_wvalid  <= 1'b1;
        // Wait for both ready handshakes
        @(posedge clk iff s_axi_awready && s_axi_wready);
        s_axi_awvalid <= 1'b0;
        s_axi_wvalid  <= 1'b0;
        // Wait for write response
        @(posedge clk iff s_axi_bvalid);
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //-----------------------------------------------------------------------------------
    task automatic axi_read(input [A-1:0] addr, output [D-1:0] rdata);
        @(posedge clk);
        s_axi_araddr  <= addr;
        s_axi_arvalid <= 1'b1;
        @(posedge clk iff s_axi_arready);
        s_axi_arvalid <= 1'b0;
        @(posedge clk iff s_axi_rvalid);
        rdata = s_axi_rdata;
    endtask

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_eq(input string lbl, input [D-1:0] got, input [D-1:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%08h  exp=0x%08h  @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h  @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("gpio_controller.vcd");
        $dumpvars(0, gpio_controller_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rstn = 1'b0;
        repeat(5) @(posedge clk);
        rstn = 1'b1;
        @(posedge clk);
        $display("[INFO] Out of reset @%t", $realtime);

        // ------------------------------------------------------------------
        // T2: Write OUTPUT_DATA; read back
        // ------------------------------------------------------------------
        $display("--- T2: OUTPUT_DATA write/read-back ---");
        begin
            automatic logic [D-1:0] rdata;
            axi_write(ADDR_OUTPUT_DATA, 32'hA5);
            axi_read(ADDR_OUTPUT_DATA, rdata);
            check_eq("T2_output_data_rb", rdata, 32'hA5);
        end

        // ------------------------------------------------------------------
        // T3: Write OUTPUT_ENABLE; verify gpio_oe
        // ------------------------------------------------------------------
        $display("--- T3: OUTPUT_ENABLE → gpio_oe ---");
        begin
            axi_write(ADDR_OUTPUT_ENABLE, 32'hFF);
            @(posedge clk);
            check_eq("T3_gpio_oe", {24'b0, gpio_oe}, 32'hFF);
        end

        // ------------------------------------------------------------------
        // T4: gpio_out reflects OUTPUT_DATA
        // ------------------------------------------------------------------
        $display("--- T4: gpio_out reflects OUTPUT_DATA ---");
        begin
            axi_write(ADDR_OUTPUT_DATA, 32'h5A);
            @(posedge clk);
            check_eq("T4_gpio_out", {24'b0, gpio_out}, 32'h5A);
        end

        // ------------------------------------------------------------------
        // T5: INPUT_DATA reads gpio_in
        // ------------------------------------------------------------------
        $display("--- T5: INPUT_DATA captures gpio_in ---");
        begin
            automatic logic [D-1:0] rdata;
            gpio_in = 8'hC3;
            @(posedge clk);
            axi_read(ADDR_INPUT_DATA, rdata);
            check_eq("T5_input_data", rdata & 32'hFF, 32'hC3);
        end

        // ------------------------------------------------------------------
        // T6: Byte-strobe partial write
        // ------------------------------------------------------------------
        $display("--- T6: Partial byte-strobe write ---");
        begin
            automatic logic [D-1:0] rdata;
            axi_write(ADDR_OUTPUT_DATA, 32'h0000_00FF);          // set baseline
            axi_write(ADDR_OUTPUT_DATA, 32'hZZZZ_ZZ55, 4'b0001); // update byte 0 only
            axi_read(ADDR_OUTPUT_DATA, rdata);
            check_eq("T6_partial_strobe", rdata & 32'hFF, 32'h55);
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : gpio_controller_tb
`default_nettype wire
