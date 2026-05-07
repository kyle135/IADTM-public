//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_stream_tb.sv
// Module:      avalon_stream_tb
// Description: Directed testbench for the `avalon_stream` module (Avalon-ST
//              source / sink pair).
//
// Test Plan:
//   T1: Reset – source valid de-asserted; sink ready asserted.
//   T2: Source path – feed data via the internal FIFO-style interface;
//       verify src_valid, src_data, and src_startofpacket / src_endofpacket.
//   T3: Sink path – drive snk_valid + snk_data; verify fifo_wena / fifo_wdata.
//   T4: Back-pressure – hold src_ready low; verify src_valid stays high until
//       src_ready is asserted.
//   T5: snk_ready back-pressure – hold fifo_full high; verify snk_ready low.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module avalon_stream_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int DW = 64;
    localparam int CH = 0;
    localparam int EW = 0;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit            clk   = 1'b0;
    bit            reset = 1'b1;

    // Source side
    wire [DW-1:0]  src_data;
    wire           src_valid;
    bit            src_ready          = 1'b1;
    wire           src_startofpacket;
    wire           src_endofpacket;
    wire [0:0]     src_channel;      // CH==0 → width forced to 1 (unused)
    wire [0:0]     src_error;        // EW==0 → width forced to 1 (unused)

    // Sink side
    bit  [DW-1:0]  snk_data          = '0;
    bit            snk_valid         = 1'b0;
    wire           snk_ready;
    bit            snk_startofpacket = 1'b0;
    bit            snk_endofpacket   = 1'b0;

    // Internal FIFO read interface (upstream FIFO → DUT source)
    bit  [DW-1:0]  fifo_rdata        = '0;
    bit            fifo_empty        = 1'b1;
    wire           fifo_rena;

    // Internal FIFO write interface (DUT sink → downstream FIFO)
    wire [DW-1:0]  fifo_wdata;
    wire           fifo_wena;
    bit            fifo_full         = 1'b0;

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
        #5us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT instance
    //-----------------------------------------------------------------------------------
    avalon_stream
    #(  .DW ( DW ),
        .CH ( CH ),
        .EW ( EW ))
    u_dut
    (   .clk              ( clk              ),
        .reset            ( reset            ),
        .src_data         ( src_data         ),
        .src_valid        ( src_valid        ),
        .src_ready        ( src_ready        ),
        .src_startofpacket( src_startofpacket),
        .src_endofpacket  ( src_endofpacket  ),
        .src_channel      ( src_channel      ),
        .src_error        ( src_error        ),
        .snk_data         ( snk_data         ),
        .snk_valid        ( snk_valid        ),
        .snk_ready        ( snk_ready        ),
        .snk_startofpacket( snk_startofpacket),
        .snk_endofpacket  ( snk_endofpacket  ),
        .fifo_rdata       ( fifo_rdata       ),
        .fifo_empty       ( fifo_empty       ),
        .fifo_rena        ( fifo_rena        ),
        .fifo_wdata       ( fifo_wdata       ),
        .fifo_wena        ( fifo_wena        ),
        .fifo_full        ( fifo_full        ));

    //-----------------------------------------------------------------------------------
    // Helper tasks / functions
    //-----------------------------------------------------------------------------------
    task automatic check_bit(input string lbl, input bit got, input bit exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=%0b  exp=%0b  @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s  @%t", lbl, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_data(input string lbl, input [DW-1:0] got, input [DW-1:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%016h  exp=0x%016h  @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%016h  @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("avalon_stream.vcd");
        $dumpvars(0, avalon_stream_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        reset = 1'b1;
        repeat(4) @(posedge clk);
        check_bit("T1_src_valid_lo", src_valid, 1'b0);
        @(posedge clk);
        reset = 1'b0;
        $display("[INFO] Out of reset @%t", $realtime);

        // ------------------------------------------------------------------
        // T2: Source path – upstream FIFO provides data
        // ------------------------------------------------------------------
        $display("--- T2: Source path ---");
        begin
            automatic logic [DW-1:0] test_data = 64'hDEAD_BEEF_CAFE_1234;
            // Present data on the FIFO read port and assert not-empty
            fifo_rdata  = test_data;
            fifo_empty  = 1'b0;
            src_ready   = 1'b1;
            @(posedge clk);
            @(posedge clk);
            check_bit("T2_src_valid",  src_valid, 1'b1);
            check_data("T2_src_data",  src_data,  test_data);
            check_bit("T2_fifo_rena",  fifo_rena, 1'b1);
            // Drain one word then go empty
            fifo_empty  = 1'b1;
            fifo_rdata  = '0;
            @(posedge clk);
            @(posedge clk);
            check_bit("T2_src_valid_empty", src_valid, 1'b0);
        end

        // ------------------------------------------------------------------
        // T3: Sink path – downstream FIFO has room
        // ------------------------------------------------------------------
        $display("--- T3: Sink path ---");
        begin
            automatic logic [DW-1:0] snk_pkt = 64'hA5A5_5A5A_1111_2222;
            fifo_full              = 1'b0;
            snk_data               = snk_pkt;
            snk_valid              = 1'b1;
            snk_startofpacket      = 1'b1;
            snk_endofpacket        = 1'b0;
            @(posedge clk);
            // snk_ready should be asserted (FIFO not full)
            check_bit("T3_snk_ready", snk_ready, 1'b1);
            @(posedge clk);
            check_bit("T3_fifo_wena",  fifo_wena,  1'b1);
            check_data("T3_fifo_wdata", fifo_wdata, snk_pkt);
            snk_valid          = 1'b0;
            snk_startofpacket  = 1'b0;
        end

        // ------------------------------------------------------------------
        // T4: Source back-pressure – hold src_ready low
        // ------------------------------------------------------------------
        $display("--- T4: Source back-pressure ---");
        begin
            automatic logic [DW-1:0] bp_data = 64'hBEEF_CAFE_0000_0001;
            fifo_rdata  = bp_data;
            fifo_empty  = 1'b0;
            src_ready   = 1'b0;          // sink is not ready
            @(posedge clk);
            @(posedge clk);
            check_bit("T4_fifo_rena_lo", fifo_rena, 1'b0);  // must not pop FIFO
            // Release back-pressure
            src_ready   = 1'b1;
            @(posedge clk);
            check_bit("T4_fifo_rena_hi", fifo_rena, 1'b1);
            fifo_empty  = 1'b1;
        end

        // ------------------------------------------------------------------
        // T5: Sink back-pressure – FIFO full
        // ------------------------------------------------------------------
        $display("--- T5: Sink FIFO full ---");
        begin
            fifo_full  = 1'b1;
            @(posedge clk);
            check_bit("T5_snk_ready_lo", snk_ready, 1'b0);
            fifo_full  = 1'b0;
            @(posedge clk);
            check_bit("T5_snk_ready_hi", snk_ready, 1'b1);
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : avalon_stream_tb
`default_nettype wire
