// ============================================================================
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        avalon_memory_mapped_tb.sv
// Module:      avalon_memory_mapped_tb
// Description: iverilog-compatible directed TB for avalon_memory_mapped slave.
//
// Tests:
//   T1 - Reset: readdata=0, readdatavalid=0, waitrequest=0
//   T2 - Write/read-back registers 0-3
//   T3 - Partial byte-enable write
//   T4 - Read after reset = 0
//   T5 - Back-to-back writes
//   T6 - waitrequest always 0
// ============================================================================
`timescale 1ns/1ps

module avalon_memory_mapped_tb;

    localparam integer AW      = 4;
    localparam integer DW      = 32;
    localparam integer LATENCY = 1;

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg              clk;
    reg              reset;
    reg  [AW-1:0]    address;
    reg              read_req;
    reg              write_req;
    reg  [DW-1:0]    writedata;
    reg  [DW/8-1:0]  byteenable;
    wire [DW-1:0]    readdata;
    wire             readdatavalid;
    wire             waitrequest;

    // -------------------------------------------------------------------------
    // Scoreboard
    // -------------------------------------------------------------------------
    integer pass_count;
    integer fail_count;
    reg [DW-1:0] read_result;

    // -------------------------------------------------------------------------
    // Clock: 10 ns period
    // -------------------------------------------------------------------------
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // -------------------------------------------------------------------------
    // DUT instance
    // -------------------------------------------------------------------------
    avalon_memory_mapped #(.AW(AW), .DW(DW), .LATENCY(LATENCY)) u_dut (
        .clk          (clk          ),
        .reset        (reset        ),
        .address      (address      ),
        .read         (read_req     ),
        .write        (write_req    ),
        .writedata    (writedata    ),
        .byteenable   (byteenable   ),
        .readdata     (readdata     ),
        .readdatavalid(readdatavalid),
        .waitrequest  (waitrequest  )
    );

    // -------------------------------------------------------------------------
    // Check tasks
    // -------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
        input [DW-1:0] got;
        input [DW-1:0] expected;
        begin
            if (got !== expected) begin
                $display("[FAIL] %0s : got=0x%0h exp=0x%0h", lbl, got, expected);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%0h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Write one word (full byteenable)
    task do_write;
        input [AW-1:0] addr;
        input [DW-1:0] data;
        input [DW/8-1:0] be;
        begin
            @(negedge clk);
            address    = addr;
            writedata  = data;
            byteenable = be;
            write_req  = 1'b1;
            @(posedge clk); #1;
            @(negedge clk);
            write_req  = 1'b0;
            byteenable = {(DW/8){1'b1}};
        end
    endtask

    // Read one word; result in read_result
    task do_read;
        input [AW-1:0] addr;
        begin
            @(negedge clk);
            address  = addr;
            read_req = 1'b1;
            @(posedge clk); #1;
            @(negedge clk);
            read_req = 1'b0;
            // LATENCY=1: readdatavalid should be high on the cycle after read
            @(posedge clk); #1;
            read_result = readdata;
        end
    endtask

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    initial begin
        pass_count = 0;
        fail_count = 0;
        reset      = 1'b1;
        address    = {AW{1'b0}};
        read_req   = 1'b0;
        write_req  = 1'b0;
        writedata  = {DW{1'b0}};
        byteenable = {(DW/8){1'b1}};

        // =====================================================================
        // T1 - Reset: outputs should be 0
        // =====================================================================
        repeat (4) @(posedge clk); #1;
        check_eq("T1_readdata",      readdata,     {DW{1'b0}});
        check_eq("T1_readdatavalid", readdatavalid, 1'b0);
        check_eq("T1_waitrequest",   waitrequest,   1'b0);
        @(negedge clk); reset = 1'b0;

        // =====================================================================
        // T2 - Write/read-back registers 0-3
        // =====================================================================
        do_write(4'd0, 32'hDEAD_BEEF, 4'b1111);
        do_read(4'd0);
        check_eq("T2_reg0", read_result, 32'hDEAD_BEEF);

        do_write(4'd1, 32'hCAFE_BABE, 4'b1111);
        do_read(4'd1);
        check_eq("T2_reg1", read_result, 32'hCAFE_BABE);

        do_write(4'd2, 32'h1234_5678, 4'b1111);
        do_read(4'd2);
        check_eq("T2_reg2", read_result, 32'h1234_5678);

        do_write(4'd3, 32'hA5A5_A5A5, 4'b1111);
        do_read(4'd3);
        check_eq("T2_reg3", read_result, 32'hA5A5_A5A5);

        // =====================================================================
        // T3 - Partial byte-enable: write 32'h12345678 to reg0, then update
        //      only byte 3 (MSB) with 32'hAB000000 via be=4'b1000
        //      Expected: 32'hAB345678
        // =====================================================================
        do_write(4'd0, 32'h12345678, 4'b1111);
        do_write(4'd0, 32'hAB000000, 4'b1000);
        do_read(4'd0);
        check_eq("T3_partial_be", read_result, 32'hAB345678);

        // =====================================================================
        // T4 - Read after reset = 0
        // =====================================================================
        @(negedge clk); reset = 1'b1;
        repeat (3) @(posedge clk);
        @(negedge clk); reset = 1'b0;
        do_read(4'd5);
        check_eq("T4_reset_clears_reg", read_result, 32'h0);

        // =====================================================================
        // T5 - Back-to-back writes then read-back
        // =====================================================================
        do_write(4'd0, 32'h00000000, 4'b1111);
        do_write(4'd1, 32'hDEAD0001, 4'b1111);
        do_write(4'd2, 32'hDEAD0002, 4'b1111);
        do_write(4'd3, 32'hDEAD0003, 4'b1111);
        do_read(4'd3);
        check_eq("T5_btob_last", read_result, 32'hDEAD0003);

        // =====================================================================
        // T6 - waitrequest always 0
        // =====================================================================
        check_eq("T6_waitrequest", {{(DW-1){1'b0}}, waitrequest}, {DW{1'b0}});

        // =====================================================================
        // Summary
        // =====================================================================
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0)
            $display("[TEST] PASSED");
        else
            $display("[TEST] FAILED");
        $finish;
    end

endmodule : avalon_memory_mapped_tb
