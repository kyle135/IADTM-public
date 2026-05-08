`timescale 1ns/1ps
module performance_counter_tb;

    localparam integer EPOCH_LIMIT = 100;

    reg        signal_clk;
    reg        signal_rst;
    reg        signal_event;
    wire [31:0] signal_count;
    wire [31:0] signal_average;
    reg        timer_clk;

    integer pass_count;
    integer fail_count;
    integer ei;

    initial signal_clk = 1'b0;
    always #5 signal_clk = ~signal_clk;
    initial timer_clk = 1'b0;
    always #4 timer_clk = ~timer_clk;

    performance_counter #(.EPOCH_LIMIT(EPOCH_LIMIT)) u_dut (
        .signal_clk     (signal_clk   ),
        .signal_rst     (signal_rst   ),
        .signal_event   (signal_event ),
        .signal_count   (signal_count ),
        .signal_average (signal_average),
        .timer_clk      (timer_clk    )
    );

    task check_eq;
        input [127:0] lbl;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%0d exp=%0d", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %0d", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_nonzero;
        input [127:0] lbl;
        input [31:0]  val;
        begin
            if (val == 32'd0) begin
                $display("[FAIL] %0s : expected non-zero, got 0", lbl);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %0d", lbl, val);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Wait one full epoch from timer perspective + CDC settling
    task wait_one_epoch;
        begin
            repeat (EPOCH_LIMIT) @(posedge timer_clk);
            repeat (10) @(posedge signal_clk);
        end
    endtask

    task drive_events;
        input integer n;
        begin
            for (ei = 0; ei < n; ei = ei + 1) begin
                @(posedge signal_clk); signal_event = 1'b1;
                @(posedge signal_clk); signal_event = 1'b0;
            end
        end
    endtask

    initial begin
        pass_count   = 0;
        fail_count   = 0;
        signal_rst   = 1'b1;
        signal_event = 1'b0;

        // T1 - Reset: both outputs must be 0
        repeat (20) @(posedge signal_clk); #1;
        check_eq("T1_count_zero",   signal_count,   32'd0);
        check_eq("T1_average_zero", signal_average, 32'd0);
        signal_rst = 1'b0;
        repeat (10) @(posedge signal_clk);

        // T2 - Drive 5 events then let one full epoch complete.
        //      After the epoch edge signal_average captures the epoch count,
        //      and signal_count resets to 0.  We check average (non-zero).
        drive_events(5);
        wait_one_epoch;
        // signal_average now holds the captured count from epoch 1
        check_nonzero("T2_average_nonzero", signal_average);

        // T3 - Drive 10 events in the next epoch, then observe average
        drive_events(10);
        wait_one_epoch;
        check_nonzero("T3_average_nonzero", signal_average);
        if (signal_average > 32'd10) begin
            $display("[FAIL] T3_average_bounds : %0d > 10", signal_average);
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T3_average_bounds : %0d", signal_average);
            pass_count = pass_count + 1;
        end

        // T4 - No events in next epoch -> signal_count resets to 0 on edge
        //      Also check average stays non-zero (retains previous value)
        wait_one_epoch;
        check_eq("T4_count_zero",        signal_count,   32'd0);
        check_nonzero("T4_average_kept", signal_average);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule
