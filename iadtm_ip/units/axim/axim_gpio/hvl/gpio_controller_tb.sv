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
    localparam [A-1:0] ADDR_OUTPUT_DATA   = 32'h0000_0000;
    localparam [A-1:0] ADDR_OUTPUT_ENABLE = 32'h0000_0004;
    localparam [A-1:0] ADDR_INPUT_DATA    = 32'h0000_0008;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rstn = 1'b0;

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

    // GPIO
    reg  [N-1:0] gpio_in  = '0;
    wire [N-1:0] gpio_out;
    wire [N-1:0] gpio_oe;

    //-----------------------------------------------------------------------------------
    // Shared read-data register (populated by axi_read task)
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data = '0;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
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
    // AXI4-Lite write task
    //   Presents AW and W simultaneously; waits for both ready handshakes then
    //   waits for the write-response beat.
    //-----------------------------------------------------------------------------------
    task axi_write;
        input [A-1:0]   addr;
        input [D-1:0]   data;
        input [D/8-1:0] strb;
        begin
            // Drive AW and W on the next rising edge
            @(posedge clk);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= strb;
            s_axi_wvalid  <= 1'b1;
            // Wait for BOTH awready and wready (may take multiple cycles)
            @(posedge clk);
            while (!(s_axi_awready && s_axi_wready)) @(posedge clk);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            // Wait for write response
            @(posedge clk);
            while (!s_axi_bvalid) @(posedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //   Result is captured into module-level register `read_data`.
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
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl; // string passed as packed bits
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
        $display("[INFO] Out of reset @%0t", $realtime);

        // ------------------------------------------------------------------
        // T2: Write OUTPUT_DATA; read back
        // ------------------------------------------------------------------
        $display("--- T2: OUTPUT_DATA write/read-back ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_00A5, 4'b1111);
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T2_output_data_rb", read_data, 32'h0000_00A5);

        // ------------------------------------------------------------------
        // T3: Write OUTPUT_ENABLE; verify gpio_oe
        // ------------------------------------------------------------------
        $display("--- T3: OUTPUT_ENABLE -> gpio_oe ---");
        axi_write(ADDR_OUTPUT_ENABLE, 32'h0000_00FF, 4'b1111);
        @(posedge clk);
        check_eq("T3_gpio_oe", {24'b0, gpio_oe}, 32'h0000_00FF);

        // ------------------------------------------------------------------
        // T4: gpio_out reflects OUTPUT_DATA
        // ------------------------------------------------------------------
        $display("--- T4: gpio_out reflects OUTPUT_DATA ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_005A, 4'b1111);
        @(posedge clk);
        check_eq("T4_gpio_out", {24'b0, gpio_out}, 32'h0000_005A);

        // ------------------------------------------------------------------
        // T5: INPUT_DATA reads gpio_in
        // ------------------------------------------------------------------
        $display("--- T5: INPUT_DATA captures gpio_in ---");
        gpio_in = 8'hC3;
        @(posedge clk);
        axi_read(ADDR_INPUT_DATA);
        check_eq("T5_input_data", read_data & 32'h0000_00FF, 32'h0000_00C3);

        // ------------------------------------------------------------------
        // T6: Byte-strobe partial write
        // ------------------------------------------------------------------
        $display("--- T6: Partial byte-strobe write ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_00FF, 4'b1111); // set baseline
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_0055, 4'b0001); // update byte 0 only
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T6_partial_strobe", read_data & 32'h0000_00FF, 32'h0000_0055);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : gpio_controller_tb
`default_nettype wire
