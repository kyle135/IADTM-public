// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        fifo_asynchronous_tb.sv
// Description: Directed self-checking testbench for fifo_asynchronous.
//
// DUT: fifo_asynchronous #(.D=32, .N=8, .SYNC_READ=1)
//   Write side: i_wclk 100 MHz, i_wrst_n, i_wena, i_wdat[31:0], o_full
//   Read  side: i_rclk  73 MHz, i_rrst_n, i_rena, o_rdat[31:0], o_empty
//
// Tests:
//   T1 – Reset: verify o_empty=1, o_full=0 immediately after reset
//   T2 – Single write then read: data integrity check
//   T3 – Fill to full: verify o_full asserts after N writes
//   T4 – Overflow guard: write-while-full does not corrupt data
//   T5 – Ordered drain: all N words read back in FIFO order
//   T6 – Pointer rollover: write+read 2*N words; verify wrap-around
//   T7 – Simultaneous write and read: throughput test at different clock rates
//   T8 – Read-while-empty guard: i_rena when empty has no side-effect

`default_nettype none

module fifo_asynchronous_tb;

    //=========================================================================
    // Parameters
    //=========================================================================
    localparam int D     = 32;
    localparam int N     = 8;    // small depth for fast simulation
    localparam int A     = $clog2(N);

    //=========================================================================
    // Clocks and resets
    //=========================================================================
    reg i_wclk   = 1'b0;
    reg i_rclk   = 1'b0;
    reg i_wrst_n = 1'b0;
    reg i_rrst_n = 1'b0;

    always #5ns  i_wclk = ~i_wclk;   // 100 MHz write clock
    always #6.8ns i_rclk = ~i_rclk;  // ~73 MHz read clock (intentionally skewed)

    //=========================================================================
    // DUT signals
    //=========================================================================
    reg          i_wena = 1'b0;
    reg  [D-1:0] i_wdat = '0;
    wire         o_full;

    reg          i_rena = 1'b0;
    wire [D-1:0] o_rdat;
    wire         o_empty;

    //=========================================================================
    // DUT
    //=========================================================================
    fifo_asynchronous #(
        .D         (D),
        .N         (N),
        .SYNC_READ (1'b1)
    ) u_dut (
        .i_wclk  (i_wclk),
        .i_wrst_n(i_wrst_n),
        .i_wena  (i_wena),
        .i_wdat  (i_wdat),
        .o_full  (o_full),
        .i_rclk  (i_rclk),
        .i_rrst_n(i_rrst_n),
        .i_rena  (i_rena),
        .o_rdat  (o_rdat),
        .o_empty (o_empty)
    );

    //=========================================================================
    // Helpers
    //=========================================================================
    int fail_count = 0;

    // Write one word into the FIFO (blocks if full)
    task automatic fifo_write(input [D-1:0] data);
        @(posedge i_wclk);
        while (o_full) @(posedge i_wclk);
        i_wena = 1'b1;
        i_wdat = data;
        @(posedge i_wclk);
        i_wena = 1'b0;
    endtask

    // Read one word from the FIFO (blocks if empty; returns data)
    task automatic fifo_read(output [D-1:0] data);
        @(posedge i_rclk);
        while (o_empty) @(posedge i_rclk);
        i_rena = 1'b1;
        @(posedge i_rclk);
        i_rena = 1'b0;
        @(posedge i_rclk); // SYNC_READ=1: data valid one cycle after rena
        data = o_rdat;
    endtask

    task automatic check(
        input string  label,
        input logic   got,
        input logic   exp
    );
        if (got !== exp) begin
            $display("FAIL %s: got=%b expected=%b", label, got, exp);
            fail_count++;
        end else
            $display("PASS %s", label);
    endtask

    task automatic check_data(
        input string  label,
        input [D-1:0] got,
        input [D-1:0] exp
    );
        if (got !== exp) begin
            $display("FAIL %s: got=0x%08h expected=0x%08h", label, got, exp);
            fail_count++;
        end else
            $display("PASS %s: data=0x%08h", label, got);
    endtask

    //=========================================================================
    // Test sequence
    //=========================================================================
    reg [D-1:0] rdata;
    int         i;

    initial begin : TEST_SEQUENCE

        // ------------------------------------------------------------------ //
        // T1 – Reset: empty asserted, full deasserted                        //
        // ------------------------------------------------------------------ //
        i_wrst_n = 1'b0;
        i_rrst_n = 1'b0;
        repeat (8) @(posedge i_wclk);
        repeat (8) @(posedge i_rclk);
        i_wrst_n = 1'b1;
        repeat (4) @(posedge i_rclk);
        i_rrst_n = 1'b1;
        repeat (4) @(posedge i_rclk);

        check("T1_empty_after_reset", o_empty, 1'b1);
        check("T1_not_full_after_reset", o_full, 1'b0);

        // ------------------------------------------------------------------ //
        // T2 – Single write then read                                        //
        // ------------------------------------------------------------------ //
        fifo_write(32'hA5A5_A5A5);
        // Allow pointer sync (2 rclk cycles)
        repeat (4) @(posedge i_rclk);
        check("T2_not_empty_after_write", o_empty, 1'b0);

        fifo_read(rdata);
        check_data("T2_read_data", rdata, 32'hA5A5_A5A5);
        repeat (4) @(posedge i_rclk);
        check("T2_empty_after_drain", o_empty, 1'b1);

        // ------------------------------------------------------------------ //
        // T3 – Fill to full: N writes → o_full                              //
        // ------------------------------------------------------------------ //
        for (i = 0; i < N; i++) begin
            @(posedge i_wclk);
            if (!o_full) begin
                i_wena = 1'b1;
                i_wdat = 32'h1000_0000 + i;
                @(posedge i_wclk);
                i_wena = 1'b0;
            end
        end
        // Allow pointer sync to write domain
        repeat (4) @(posedge i_wclk);
        check("T3_full_after_N_writes", o_full, 1'b1);

        // ------------------------------------------------------------------ //
        // T4 – Overflow guard: write-while-full should not push              //
        // ------------------------------------------------------------------ //
        @(posedge i_wclk);
        i_wena = 1'b1;
        i_wdat = 32'hDEAD_BEEF;  // should be rejected
        @(posedge i_wclk);
        i_wena = 1'b0;
        repeat (4) @(posedge i_wclk);
        check("T4_still_full_after_overflow_write", o_full, 1'b1);

        // ------------------------------------------------------------------ //
        // T5 – Ordered drain: read back all N words in FIFO order           //
        // ------------------------------------------------------------------ //
        for (i = 0; i < N; i++) begin
            fifo_read(rdata);
            check_data($sformatf("T5_word%0d", i), rdata,
                       32'h1000_0000 + i);
        end
        repeat (4) @(posedge i_rclk);
        check("T5_empty_after_drain", o_empty, 1'b1);

        // ------------------------------------------------------------------ //
        // T6 – Pointer rollover: write+read 2*N words                       //
        // ------------------------------------------------------------------ //
        fork
            begin : writer_T6
                for (i = 0; i < 2*N; i++) begin
                    fifo_write(32'hC000_0000 + i);
                end
            end
            begin : reader_T6
                for (i = 0; i < 2*N; i++) begin
                    fifo_read(rdata);
                    check_data($sformatf("T6_word%0d", i), rdata,
                               32'hC000_0000 + i);
                end
            end
        join
        repeat (4) @(posedge i_rclk);
        check("T6_empty_after_rollover", o_empty, 1'b1);

        // ------------------------------------------------------------------ //
        // T7 – Simultaneous write/read at different rates (throughput)       //
        // ------------------------------------------------------------------ //
        fork
            begin : writer_T7
                for (i = 0; i < 4*N; i++) begin
                    fifo_write(32'hB000_0000 + i);
                end
            end
            begin : reader_T7
                for (i = 0; i < 4*N; i++) begin
                    fifo_read(rdata);
                    check_data($sformatf("T7_word%0d", i), rdata,
                               32'hB000_0000 + i);
                end
            end
        join
        repeat (4) @(posedge i_rclk);
        check("T7_empty_after_throughput", o_empty, 1'b1);

        // ------------------------------------------------------------------ //
        // T8 – Read-while-empty guard: no side-effects                      //
        // ------------------------------------------------------------------ //
        repeat (4) @(posedge i_rclk);
        check("T8_confirm_empty_before", o_empty, 1'b1);
        @(posedge i_rclk);
        i_rena = 1'b1;         // assert rena while empty
        @(posedge i_rclk);
        i_rena = 1'b0;
        repeat (4) @(posedge i_rclk);
        check("T8_empty_unchanged", o_empty, 1'b1);
        // Write one word and read it to confirm FIFO still functional
        fifo_write(32'hFEED_CAFE);
        repeat (4) @(posedge i_rclk);
        fifo_read(rdata);
        check_data("T8_fifo_still_functional", rdata, 32'hFEED_CAFE);

        // ------------------------------------------------------------------ //
        // Summary                                                            //
        // ------------------------------------------------------------------ //
        repeat (8) @(posedge i_wclk);
        if (fail_count == 0)
            $display("[FIFO_ASYNC_TB] ALL TESTS PASSED");
        else
            $display("[FIFO_ASYNC_TB] %0d TEST(S) FAILED", fail_count);
        $finish;

    end : TEST_SEQUENCE

    // Timeout watchdog
    initial begin
        #100us;
        $display("[FIFO_ASYNC_TB] TIMEOUT");
        $finish;
    end

endmodule : fifo_asynchronous_tb

`default_nettype wire
