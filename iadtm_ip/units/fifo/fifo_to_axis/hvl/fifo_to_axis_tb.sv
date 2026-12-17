// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps
//---------------------------------------------------------------------------
// fifo_to_axis_tb: directed self-checking TB.
// Behavioral FIFO uses separate wr/rd counters to avoid driving reg from
// multiple blocks.
//---------------------------------------------------------------------------
module fifo_to_axis_tb;

    localparam integer AXD            = 64;
    localparam integer BEH_DEPTH      = 32;
    localparam integer TIMEOUT_CYCLES = 4000;

    //-----------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------
    reg             clk  = 1'b0;
    reg             rst_n = 1'b0;

    // Behavioral FIFO storage (wr side managed only by push task)
    reg [AXD-1:0]  fifo_mem [0:BEH_DEPTH-1];
    integer        fifo_wr_cnt = 0;  // push task writes, initial block only
    integer        fifo_rd_cnt = 0;  // always @posedge clk writes (nonblocking)

    wire            fifo_rena;
    wire            fifo_empty;
    wire [AXD-1:0]  fifo_rdata;

    reg             axis_tready = 1'b1;
    wire            axis_tvalid;
    wire [AXD-1:0]  axis_tdata;

    //-----------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------
    // Clock
    //-----------------------------------------------------------------------
    initial forever #5 clk = ~clk;

    //-----------------------------------------------------------------------
    // Timeout
    //-----------------------------------------------------------------------
    initial begin
        repeat(TIMEOUT_CYCLES) @(posedge clk);
        $display("[TIMEOUT] %0t ns", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------
    // Behavioral FIFO outputs (combinational, no reg driver conflict)
    //-----------------------------------------------------------------------
    assign fifo_empty = (fifo_rd_cnt >= fifo_wr_cnt);
    assign fifo_rdata = fifo_mem[fifo_rd_cnt % BEH_DEPTH];

    // Advance read pointer when DUT reads
    always @(posedge clk) begin
        if (fifo_rena && (fifo_rd_cnt < fifo_wr_cnt))
            fifo_rd_cnt <= fifo_rd_cnt + 1;
    end

    //-----------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------
    fifo_to_axis #(.AXD(AXD)) u_dut (
        .clk         ( clk         ),
        .rst_n        ( rst_n        ),
        .fifo_rena   ( fifo_rena   ),
        .fifo_rdata  ( fifo_rdata  ),
        .fifo_empty  ( fifo_empty  ),
        .axis_tready ( axis_tready ),
        .axis_tvalid ( axis_tvalid ),
        .axis_tdata  ( axis_tdata  )
    );

    //-----------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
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

    task fifo_push;
        input [AXD-1:0] data;
        begin
            fifo_mem[fifo_wr_cnt % BEH_DEPTH] = data;
            fifo_wr_cnt = fifo_wr_cnt + 1;
        end
    endtask

    task fifo_reset_state;
        integer k;
        begin
            // Wait until rd_cnt catches up (flush remaining reads)
            // We just fast-forward wr_cnt = rd_cnt to empty the FIFO logically
            // by resetting both to 0 (safe in initial block between clk edges)
            @(posedge clk); @(posedge clk);
            fifo_wr_cnt = fifo_rd_cnt;  // match write to read = empty
        end
    endtask

    reg [AXD-1:0] recv_buf [0:31];
    integer       recv_cnt;

    // Receive exactly n beats from axis-s
    task recv_n;
        input integer n;
        begin
            recv_cnt = 0;
            while (recv_cnt < n) begin
                @(posedge clk);
                if (axis_tvalid && axis_tready) begin
                    recv_buf[recv_cnt] = axis_tdata;
                    recv_cnt = recv_cnt + 1;
                end
            end
        end
    endtask

    //-----------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------
    integer i, j;
    reg [AXD-1:0] exp_arr [0:7];

    initial begin : STIMULUS
        $dumpfile("fifo_to_axis.vcd");
        $dumpvars(0, fifo_to_axis_tb);

        rst_n         = 1'b0;
        axis_tready  = 1'b1;
        fifo_wr_cnt  = 0;
        repeat(10) @(posedge clk);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);

        // -------------------------------------------------------------------
        // T1: FIFO empty — tvalid must be 0
        // -------------------------------------------------------------------
        $display("--- T1: FIFO empty ---");
        repeat(5) @(posedge clk);
        if (axis_tvalid !== 1'b0) begin
            $display("[FAIL] T1_empty : tvalid=%0b @%0t ns", axis_tvalid, $realtime);
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T1_empty : tvalid=0 @%0t ns", $realtime);
            pass_count = pass_count + 1;
        end

        // -------------------------------------------------------------------
        // T2: 8 entries, all consumed in order
        // -------------------------------------------------------------------
        $display("--- T2: 8-entry burst ---");
        axis_tready = 1'b1;
        for (j = 0; j < 8; j = j + 1) begin
            exp_arr[j] = 64'hA0B0_C0D0_0000_0000 | j;
            fifo_push(exp_arr[j]);
        end
        recv_n(8);
        for (j = 0; j < 8; j = j + 1)
            check_eq("T2_data", recv_buf[j], exp_arr[j]);

        // -------------------------------------------------------------------
        // T3: Second burst (different data pattern, verify no corruption)
        // -------------------------------------------------------------------
        $display("--- T3: Second burst ---");
        // drain DUT pipeline: wait until tvalid=0 (DUT has exhausted T2 data)
        @(posedge clk);
        while (axis_tvalid) @(posedge clk);
        // Push 4 more entries
        for (j = 0; j < 4; j = j + 1) begin
            exp_arr[j] = 64'hDEAD_BEEF_0000_0000 | j;
            fifo_push(exp_arr[j]);
        end
        recv_n(4);
        for (j = 0; j < 4; j = j + 1)
            check_eq("T3_data", recv_buf[j], exp_arr[j]);

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : fifo_to_axis_tb
`default_nettype wire
