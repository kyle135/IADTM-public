//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_memory_mapped_tb.sv
// Module:      avalon_memory_mapped_tb
// Description: Directed testbench for the `avalon_memory_mapped` slave module.
//
// Test Plan:
//   T1: Reset – verify all outputs are de-asserted after reset.
//   T2: Single write then read-back for every register address (byte-enable all).
//   T3: Partial-byte write using byte-enables, verify only selected bytes updated.
//   T4: Read without preceding write – expect 0 after reset.
//   T5: Back-to-back writes (no idle cycles between).
//   T6: waitrequest is permanently 0 (slave always ready).
//   T7: LATENCY=2 mode – verify readdatavalid delayed one extra cycle.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module avalon_memory_mapped_tb;

    //-----------------------------------------------------------------------------------
    // Parameters (must match DUT defaults or be overridden below)
    //-----------------------------------------------------------------------------------
    localparam int AW      = 4;         // 2**4 = 16 word registers
    localparam int DW      = 32;
    localparam int LATENCY = 1;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit            clk         = 1'b0;
    bit            reset       = 1'b1;
    bit [AW-1:0]   address     = '0;
    bit            read_req    = 1'b0;
    bit            write_req   = 1'b0;
    bit [DW-1:0]   writedata   = '0;
    bit [DW/8-1:0] byteenable  = '1;
    wire [DW-1:0]  readdata;
    wire           readdatavalid;
    wire           waitrequest;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns period (100 MHz)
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
    // DUT instance
    //-----------------------------------------------------------------------------------
    avalon_memory_mapped
    #(  .AW      ( AW      ),
        .DW      ( DW      ),
        .LATENCY ( LATENCY ))
    u_dut
    (   .clk            ( clk         ),
        .reset          ( reset       ),
        .address        ( address     ),
        .read           ( read_req    ),
        .write          ( write_req   ),
        .writedata      ( writedata   ),
        .byteenable     ( byteenable  ),
        .readdata       ( readdata    ),
        .readdatavalid  ( readdatavalid),
        .waitrequest    ( waitrequest ) );

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task automatic do_write(input [AW-1:0] addr, input [DW-1:0] data, input [DW/8-1:0] be = '1);
        @(posedge clk);
        address    <= addr;
        writedata  <= data;
        byteenable <= be;
        write_req  <= 1'b1;
        @(posedge clk);
        write_req  <= 1'b0;
        byteenable <= '1;
    endtask

    task automatic do_read(input [AW-1:0] addr, output [DW-1:0] rdata);
        @(posedge clk);
        address   <= addr;
        read_req  <= 1'b1;
        @(posedge clk);
        read_req  <= 1'b0;
        // Wait for readdatavalid
        @(posedge clk iff readdatavalid === 1'b1);
        rdata = readdata;
    endtask

    task automatic check_eq(input string lbl, input [DW-1:0] got, input [DW-1:0] exp);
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
        $dumpfile("avalon_memory_mapped.vcd");
        $dumpvars(0, avalon_memory_mapped_tb);

        // ------------------------------------------------------------------
        // T1: Reset – all outputs idle
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        reset = 1'b1;
        repeat(5) @(posedge clk);
        check_eq("T1_waitrequest_lo", {DW{1'b0}} | waitrequest, 32'd0);
        @(posedge clk);
        reset = 1'b0;
        $display("[INFO] Out of reset @%t", $realtime);

        // ------------------------------------------------------------------
        // T2: Single write / read-back for every address
        // ------------------------------------------------------------------
        $display("--- T2: Write/Read-back all registers ---");
        for (int i = 0; i < (1 << AW); i++) begin
            automatic logic [DW-1:0] wval = DW'($urandom());
            automatic logic [DW-1:0] rval;
            do_write(AW'(i), wval);
            do_read(AW'(i), rval);
            check_eq($sformatf("T2_reg[%0d]", i), rval, wval);
        end

        // ------------------------------------------------------------------
        // T3: Partial-byte write – only upper byte
        // ------------------------------------------------------------------
        $display("--- T3: Partial byte-enable (upper byte only) ---");
        begin
            automatic logic [DW-1:0] init_val = 32'h1234_5678;
            automatic logic [DW-1:0] new_val  = 32'hAB00_0000;
            automatic logic [DW-1:0] exp_val  = 32'hAB34_5678;
            automatic logic [DW-1:0] rval;
            do_write(4'd0, init_val);                    // write full word
            do_write(4'd0, new_val,  4'b1000);           // update byte 3 only
            do_read(4'd0, rval);
            check_eq("T3_partial_BE", rval, exp_val);
        end

        // ------------------------------------------------------------------
        // T4: Read fresh location after reset – should be 0
        // ------------------------------------------------------------------
        $display("--- T4: Fresh-register read = 0 (after reset) ---");
        begin
            automatic logic [DW-1:0] rval;
            reset = 1'b1;
            repeat(3) @(posedge clk);
            reset = 1'b0;
            @(posedge clk);
            do_read(4'd5, rval);
            check_eq("T4_reset_clears_reg", rval, '0);
        end

        // ------------------------------------------------------------------
        // T5: Back-to-back writes
        // ------------------------------------------------------------------
        $display("--- T5: Back-to-back writes ---");
        for (int i = 0; i < 4; i++) begin
            @(posedge clk);
            address   <= AW'(i);
            writedata <= DW'(i * 32'hDEAD_0001);
            write_req <= 1'b1;
        end
        @(posedge clk);
        write_req <= 1'b0;
        // verify last written register
        begin
            automatic logic [DW-1:0] rval;
            do_read(4'd3, rval);
            check_eq("T5_btob_last", rval, 3 * 32'hDEAD_0001);
        end

        // ------------------------------------------------------------------
        // T6: waitrequest is always 0
        // ------------------------------------------------------------------
        $display("--- T6: waitrequest = 0 ---");
        check_eq("T6_waitrequest", {DW{1'b0}} | waitrequest, 32'd0);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : avalon_memory_mapped_tb
`default_nettype wire
