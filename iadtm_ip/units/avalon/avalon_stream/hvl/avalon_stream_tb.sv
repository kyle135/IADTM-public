// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    avalon_stream_tb.sv
// Module:  avalon_stream_tb
// ============================================================================
`timescale 1ns/1ps

module avalon_stream_tb;

    localparam integer DW = 64;
    localparam integer CH = 0;
    localparam integer EW = 0;

    reg              clk;
    reg              reset;

    wire [DW-1:0]    src_data;
    wire             src_valid;
    reg              src_ready;
    wire             src_startofpacket;
    wire             src_endofpacket;
    wire [0:0]       src_channel;
    wire [0:0]       src_error;

    reg  [DW-1:0]    snk_data;
    reg              snk_valid;
    wire             snk_ready;
    reg              snk_startofpacket;
    reg              snk_endofpacket;

    reg  [DW-1:0]    fifo_rdata;
    reg              fifo_empty;
    wire             fifo_rena;

    wire [DW-1:0]    fifo_wdata;
    wire             fifo_wena;
    reg              fifo_full;

    integer pass_count;
    integer fail_count;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    avalon_stream #(.DW(DW), .CH(CH), .EW(EW)) u_dut (
        .clk              (clk              ),
        .reset            (reset            ),
        .src_data         (src_data         ),
        .src_valid        (src_valid        ),
        .src_ready        (src_ready        ),
        .src_startofpacket(src_startofpacket),
        .src_endofpacket  (src_endofpacket  ),
        .src_channel      (src_channel      ),
        .src_error        (src_error        ),
        .snk_data         (snk_data         ),
        .snk_valid        (snk_valid        ),
        .snk_ready        (snk_ready        ),
        .snk_startofpacket(snk_startofpacket),
        .snk_endofpacket  (snk_endofpacket  ),
        .fifo_rdata       (fifo_rdata       ),
        .fifo_empty       (fifo_empty       ),
        .fifo_rena        (fifo_rena        ),
        .fifo_wdata       (fifo_wdata       ),
        .fifo_wena        (fifo_wena        ),
        .fifo_full        (fifo_full        )
    );

    task check_bit;
        input [127:0] lbl;
        input         got;
        input         exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%0b exp=%0b", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s", lbl);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_data;
        input [127:0]  lbl;
        input [DW-1:0] got;
        input [DW-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%0h exp=0x%0h", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%0h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    initial begin
        pass_count        = 0;
        fail_count        = 0;
        reset             = 1'b1;
        src_ready         = 1'b1;
        snk_data          = {DW{1'b0}};
        snk_valid         = 1'b0;
        snk_startofpacket = 1'b0;
        snk_endofpacket   = 1'b0;
        fifo_rdata        = {DW{1'b0}};
        fifo_empty        = 1'b1;
        fifo_full         = 1'b0;

        // T1 - Reset
        repeat (4) @(posedge clk); #1;
        check_bit("T1_src_valid_lo", src_valid, 1'b0);
        @(negedge clk); reset = 1'b0;

        // T2 - Source path
        @(negedge clk);
        fifo_rdata = 64'hDEAD_BEEF_CAFE_1234;
        fifo_empty = 1'b0;
        src_ready  = 1'b1;
        @(posedge clk); #1;
        @(posedge clk); #1;
        check_bit("T2_src_valid",  src_valid, 1'b1);
        check_data("T2_src_data",  src_data,  64'hDEAD_BEEF_CAFE_1234);
        check_bit("T2_fifo_rena",  fifo_rena, 1'b1);
        @(negedge clk); fifo_empty = 1'b1; fifo_rdata = {DW{1'b0}};
        @(posedge clk); #1;
        @(posedge clk); #1;
        check_bit("T2_src_valid_after_empty", src_valid, 1'b0);

        // T3 - Sink path
        @(negedge clk);
        snk_data  = 64'hA5A5_5A5A_1111_2222;
        snk_valid = 1'b1;
        fifo_full = 1'b0;
        @(posedge clk); #1;
        check_bit("T3_snk_ready", snk_ready, 1'b1);
        @(posedge clk); #1;
        check_bit("T3_fifo_wena",  fifo_wena,  1'b1);
        check_data("T3_fifo_wdata", fifo_wdata, 64'hA5A5_5A5A_1111_2222);
        @(negedge clk); snk_valid = 1'b0;

        // T4 - Source back-pressure
        @(negedge clk);
        fifo_rdata = 64'hBEEF_CAFE_0000_0001;
        fifo_empty = 1'b0;
        src_ready  = 1'b0;
        @(posedge clk); #1;
        check_bit("T4_fifo_rena_lo", fifo_rena, 1'b0);
        @(negedge clk); src_ready = 1'b1;
        @(posedge clk); #1;
        check_bit("T4_fifo_rena_hi", fifo_rena, 1'b1);
        @(negedge clk); fifo_empty = 1'b1;

        // T5 - Sink back-pressure
        @(negedge clk); fifo_full = 1'b1;
        @(posedge clk); #1;
        check_bit("T5_snk_ready_lo", snk_ready, 1'b0);
        @(negedge clk); fifo_full = 1'b0;
        @(posedge clk); #1;
        check_bit("T5_snk_ready_hi", snk_ready, 1'b1);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule
