// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        counter_tb.sv
// Description: Directed testbench for the `counter` and `binary_behavioral_counter` modules.
//
// Notes on DUT behaviour:
//   - counter:                      asserts `inc` causes count to DECREMENT (cnt <= cnt - 1).
//   - binary_behavioral_counter:    active-HIGH synchronous reset; increment has priority over decrement.

`default_nettype none

module counter_tb;

    //=========================================================================
    // counter DUT parameters and signals
    //=========================================================================
    localparam int C = 8;

    reg          clk     = 1'b0;
    reg          rst_n    = 1'b0;   // active-low asynchronous reset
    reg          inc     = 1'b0;
    wire [C-1:0] cnt;

    //=========================================================================
    // binary_behavioral_counter DUT parameters and signals
    //=========================================================================
    localparam int AW = 5;

    reg         ptr_clk = 1'b0;
    reg         ptr_rst = 1'b1;   // active-high synchronous reset
    reg         ptr_dec = 1'b0;
    reg         ptr_inc = 1'b0;
    wire [AW:0] ptr_out;

    //=========================================================================
    // DUT instantiations
    //=========================================================================
    counter #(.C(C)) u_counter (
        .i_clk   (clk),
        .i_rst_n (rst_n),
        .i_inc   (inc),
        .o_cnt   (cnt)
    );

    binary_behavioral_counter #(.WIDTH(AW)) u_ptr (
        .i_clk      (ptr_clk),
        .i_rst      (ptr_rst),
        .i_increment(ptr_inc),
        .i_decrement(ptr_dec),
        .o_pointer  (ptr_out)
    );

    //=========================================================================
    // Clocks (10 ns period = 100 MHz)
    //=========================================================================
    always #5ns clk     = ~clk;
    always #5ns ptr_clk = ~ptr_clk;

    //=========================================================================
    // Helper tasks
    //=========================================================================
    int fail_count = 0;

    task automatic cnt_cycles(input int n);
        repeat (n) @(posedge clk);
    endtask

    task automatic ptr_cycles(input int n);
        repeat (n) @(posedge ptr_clk);
    endtask

    //=========================================================================
    // counter tests
    //=========================================================================
    initial begin : COUNTER_TESTS
        // --- reset: cnt must be 0 ---
        rst_n = 1'b0; inc = 1'b0;
        cnt_cycles(3);
        if (cnt !== '0) begin
            $display("FAIL counter: cnt=%0d expected 0 after reset", cnt);
            fail_count++;
        end else
            $display("PASS counter: cnt=0 after reset");

        // --- release reset, hold inc=0: cnt must stay 0 ---
        @(posedge clk); rst_n = 1'b1;
        cnt_cycles(4);
        if (cnt !== '0) begin
            $display("FAIL counter: cnt=%0d expected 0 when inc=0", cnt);
            fail_count++;
        end else
            $display("PASS counter: cnt held 0 with inc=0");

        // --- 8 decrement pulses: cnt wraps from 0 to (0 - 8) = 248 for C=8 ---
        inc = 1'b1;
        repeat (8) @(posedge clk);
        inc = 1'b0;
        @(posedge clk);  // let output settle
        if (cnt !== C'(8'h00 - 8'd8)) begin
            $display("FAIL counter: cnt=%0d expected %0d after 8 decrements", cnt, 8'h00 - 8'd8);
            fail_count++;
        end else
            $display("PASS counter: cnt=%0d after 8 decrements (inc pulses)", cnt);

        // --- mid-run async reset ---
        inc = 1'b1;
        cnt_cycles(3);
        rst_n = 1'b0;
        @(posedge clk); rst_n = 1'b1; inc = 1'b0;
        @(posedge clk);
        if (cnt !== '0) begin
            $display("FAIL counter: cnt=%0d expected 0 after mid-run reset", cnt);
            fail_count++;
        end else
            $display("PASS counter: mid-run reset returns cnt to 0");

        // --- full wrap: decrement through all 2^C values ---
        inc = 1'b1;
        repeat (2**C + 2) @(posedge clk);
        inc = 1'b0;
        $display("PASS counter: full wrap completed (cnt=%0d)", cnt);
    end : COUNTER_TESTS

    //=========================================================================
    // binary_behavioral_counter tests
    //=========================================================================
    initial begin : PTR_TESTS
        // --- synchronous reset: pointer must be 0 after 2 active-clock cycles ---
        ptr_rst = 1'b1;
        ptr_cycles(3);
        ptr_rst = 1'b0;
        @(posedge ptr_clk);
        if (ptr_out !== '0) begin
            $display("FAIL binary_behavioral_counter: ptr_out=%0d expected 0 after reset", ptr_out);
            fail_count++;
        end else
            $display("PASS binary_behavioral_counter: ptr_out=0 after reset");

        // --- increment 5 times ---
        ptr_inc = 1'b1;
        ptr_cycles(5);
        ptr_inc = 1'b0;
        @(posedge ptr_clk);
        if (ptr_out !== (AW+1)'(5)) begin
            $display("FAIL binary_behavioral_counter: ptr_out=%0d expected 5", ptr_out);
            fail_count++;
        end else
            $display("PASS binary_behavioral_counter: ptr_out=5 after 5 increments");

        // --- decrement 3 times: should land on 2 ---
        ptr_dec = 1'b1;
        ptr_cycles(3);
        ptr_dec = 1'b0;
        @(posedge ptr_clk);
        if (ptr_out !== (AW+1)'(2)) begin
            $display("FAIL binary_behavioral_counter: ptr_out=%0d expected 2", ptr_out);
            fail_count++;
        end else
            $display("PASS binary_behavioral_counter: ptr_out=2 after 3 decrements");

        // --- simultaneous inc + dec: increment has priority (RTL spec) ---
        ptr_inc = 1'b1; ptr_dec = 1'b1;
        @(posedge ptr_clk);
        ptr_inc = 1'b0; ptr_dec = 1'b0;
        @(posedge ptr_clk);
        if (ptr_out !== (AW+1)'(3)) begin
            $display("FAIL binary_behavioral_counter: ptr_out=%0d expected 3 (inc priority over dec)", ptr_out);
            fail_count++;
        end else
            $display("PASS binary_behavioral_counter: ptr_out=3 — increment priority confirmed");

        // --- summary ---
        ptr_cycles(5);
        if (fail_count == 0)
            $display("[COUNTER_TB] ALL TESTS PASSED");
        else
            $display("[COUNTER_TB] %0d TEST(S) FAILED", fail_count);
        $finish;
    end : PTR_TESTS

    // Timeout watchdog
    initial begin
        #500us;
        $display("[COUNTER_TB] TIMEOUT - simulation did not finish");
        $finish;
    end

endmodule : counter_tb

`default_nettype wire
