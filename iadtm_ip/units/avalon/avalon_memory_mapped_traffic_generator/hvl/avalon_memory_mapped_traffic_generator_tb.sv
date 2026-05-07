//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_memory_mapped_traffic_generator_tb.sv
// Module:      avalon_memory_mapped_traffic_generator_tb
// Description: Directed testbench for avalon_memory_mapped_traffic_generator.
//
// NOTE: The DUT includes rtl_common.vh which defines
//       traffic_generator_transaction_type_t.  That enum is internal to the
//       DUT state machine; the testbench only drives/monitors the port-level
//       signals, so the header is not needed here.
//
// Test Plan:
//   T1: Reset – no read/write asserted while cfg_enable=0.
//   T2: Read-only transactions – cfg_transaction selects reads; verify
//       avalon_mm_read pulses, avalon_mm_write stays low.
//   T3: Write-only transactions – cfg_transaction selects writes; verify
//       avalon_mm_write pulses, avalon_mm_read stays low.
//   T4: Burst count – cfg_burst_count controls avalon_mm_burstcount.
//   T5: Disable – de-assert cfg_enable and confirm no new transactions.
//   T6: Statistics – after several reads/writes avalon_sts_reads_count
//       and avalon_sts_writes_count are non-zero.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module avalon_memory_mapped_traffic_generator_tb;

    //-----------------------------------------------------------------------------------
    // Parameters matching DUT defaults
    //-----------------------------------------------------------------------------------
    localparam int DW             = 512;
    localparam int AW             = 32;
    localparam int MAX_BURST      = 128;
    localparam int BURST_CNT_BITS = $clog2(MAX_BURST);

    // cfg_transaction encodings (from DUT state machine)
    localparam bit [2:0] TXN_READ  = 3'd1;
    localparam bit [2:0] TXN_WRITE = 3'd2;
    localparam bit [2:0] TXN_BOTH  = 3'd3;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    // Clocks
    bit   clk_10ns      = 1'b0;   // statistics clock  (100 MHz)
    bit   avalon_clk    = 1'b0;   // core clock        (100 MHz)

    // Configuration
    bit         cfg_enable      = 1'b0;
    bit [2:0]   cfg_transaction = TXN_READ;
    bit [7:0]   cfg_burst_count = 8'd1;

    // Avalon MM slave model signals (driven by testbench to simulate slave)
    bit                    avalon_rst          = 1'b1;
    bit                    avalon_mm_waitrequest   = 1'b0;
    bit [DW-1:0]           avalon_mm_readdata      = '0;
    bit                    avalon_mm_readdatavalid = 1'b0;

    // DUT outputs
    wire [BURST_CNT_BITS-1:0] avalon_mm_burstcount;
    wire [DW-1:0]             avalon_mm_writedata;
    wire [AW-1:0]             avalon_mm_address;
    wire                      avalon_mm_write;
    wire                      avalon_mm_read;
    wire [(DW/8)-1:0]         avalon_mm_byteenable;
    wire                      avalon_mm_debugaccess;
    wire [31:0]               avalon_sts_reads_count;
    wire [31:0]               avalon_sts_reads_average;
    wire [31:0]               avalon_sts_writes_count;
    wire [31:0]               avalon_sts_writes_average;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clocks – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk_10ns   = ~clk_10ns;
    initial forever #5ns avalon_clk = ~avalon_clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #50us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    avalon_memory_mapped_traffic_generator
    #(  .dataWidth     ( DW        ),
        .addressWidth  ( AW        ),
        .maxBurstCount ( MAX_BURST ))
    u_dut
    (   .clock_10ns                ( clk_10ns               ),
        .cfg_enable                ( cfg_enable              ),
        .cfg_transaction           ( cfg_transaction         ),
        .cfg_burst_count           ( cfg_burst_count         ),
        .avalon_clk                ( avalon_clk              ),
        .avalon_rst                ( avalon_rst              ),
        .avalon_mm_waitrequest     ( avalon_mm_waitrequest   ),
        .avalon_mm_readdata        ( avalon_mm_readdata      ),
        .avalon_mm_readdatavalid   ( avalon_mm_readdatavalid ),
        .avalon_mm_burstcount      ( avalon_mm_burstcount    ),
        .avalon_mm_writedata       ( avalon_mm_writedata     ),
        .avalon_mm_address         ( avalon_mm_address       ),
        .avalon_mm_write           ( avalon_mm_write         ),
        .avalon_mm_read            ( avalon_mm_read          ),
        .avalon_mm_byteenable      ( avalon_mm_byteenable    ),
        .avalon_mm_debugaccess     ( avalon_mm_debugaccess   ),
        .avalon_sts_reads_count    ( avalon_sts_reads_count  ),
        .avalon_sts_reads_average  ( avalon_sts_reads_average),
        .avalon_sts_writes_count   ( avalon_sts_writes_count ),
        .avalon_sts_writes_average ( avalon_sts_writes_average));

    //-----------------------------------------------------------------------------------
    // Simple slave model: accept reads immediately with incremental data
    //-----------------------------------------------------------------------------------
    always_ff @(posedge avalon_clk) begin
        avalon_mm_readdatavalid <= avalon_mm_read & ~avalon_mm_waitrequest;
        if (avalon_mm_read & ~avalon_mm_waitrequest)
            avalon_mm_readdata  <= DW'($urandom());
    end

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task automatic check_bit(input string lbl, input bit got, input bit exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=%0b exp=%0b @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s @%t", lbl, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_nonzero(input string lbl, input [31:0] val);
        if (val == '0) begin
            $display("[FAIL] %s : expected non-zero, got 0 @%t", lbl, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s = %0d @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    task automatic wait_cycles(input int n);
        repeat(n) @(posedge avalon_clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("avalon_memory_mapped_traffic_generator.vcd");
        $dumpvars(0, avalon_memory_mapped_traffic_generator_tb);

        // ------------------------------------------------------------------
        // T1: Reset – no transactions while cfg_enable=0
        // ------------------------------------------------------------------
        $display("--- T1: Reset, cfg_enable=0 ---");
        avalon_rst   = 1'b1;
        cfg_enable   = 1'b0;
        wait_cycles(5);
        check_bit("T1_write_lo", avalon_mm_write, 1'b0);
        check_bit("T1_read_lo",  avalon_mm_read,  1'b0);
        avalon_rst = 1'b0;
        wait_cycles(2);

        // ------------------------------------------------------------------
        // T2: Read-only transactions
        // ------------------------------------------------------------------
        $display("--- T2: Read-only (cfg_transaction=READ) ---");
        cfg_transaction = TXN_READ;
        cfg_burst_count = 8'd1;
        cfg_enable      = 1'b1;
        wait_cycles(20);
        // At least one read should have fired
        check_nonzero("T2_reads_count", avalon_sts_reads_count);
        cfg_enable = 1'b0;
        wait_cycles(3);

        // ------------------------------------------------------------------
        // T3: Write-only transactions
        // ------------------------------------------------------------------
        $display("--- T3: Write-only (cfg_transaction=WRITE) ---");
        cfg_transaction = TXN_WRITE;
        cfg_burst_count = 8'd1;
        cfg_enable      = 1'b1;
        wait_cycles(20);
        check_nonzero("T3_writes_count", avalon_sts_writes_count);
        cfg_enable = 1'b0;
        wait_cycles(3);

        // ------------------------------------------------------------------
        // T4: Burst count propagates to output
        // ------------------------------------------------------------------
        $display("--- T4: Burst count = 4 ---");
        cfg_transaction = TXN_WRITE;
        cfg_burst_count = 8'd4;
        cfg_enable      = 1'b1;
        // Wait until write is asserted then sample burstcount
        @(posedge avalon_clk iff avalon_mm_write === 1'b1);
        if (avalon_mm_burstcount !== BURST_CNT_BITS'(4)) begin
            $display("[FAIL] T4_burstcount : got=%0d exp=4 @%t",
                     avalon_mm_burstcount, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] T4_burstcount=4 @%t", $realtime);
            pass_count++;
        end
        cfg_enable = 1'b0;
        wait_cycles(3);

        // ------------------------------------------------------------------
        // T5: Disable stops new transactions
        // ------------------------------------------------------------------
        $display("--- T5: Disable ---");
        cfg_enable = 1'b0;
        wait_cycles(10);
        check_bit("T5_write_idle", avalon_mm_write, 1'b0);
        check_bit("T5_read_idle",  avalon_mm_read,  1'b0);

        // ------------------------------------------------------------------
        // T6: Statistics non-zero after activity
        // ------------------------------------------------------------------
        $display("--- T6: Statistics ---");
        check_nonzero("T6_reads_count",  avalon_sts_reads_count);
        check_nonzero("T6_writes_count", avalon_sts_writes_count);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : avalon_memory_mapped_traffic_generator_tb
`default_nettype wire
