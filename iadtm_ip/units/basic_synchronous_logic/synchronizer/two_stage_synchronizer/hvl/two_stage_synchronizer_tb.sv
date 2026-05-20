// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        two_stage_synchronizer_tb.sv
// Description: Directed testbench for the `two_stage_synchronizer` module.
//
// DUT notes:
//   - Module: two_stage_synchronizer
//   - Parameter: N=32 (data width)
//   - Ports: sdat[N-1:0] (combinational input, no source clock),
//            dclk (destination clock), ddat[N-1:0] (registered output)
//   - Latency: exactly 2 dclk rising edges for data to appear on ddat
//   - Internal: din_r2 <- sdat, din_r1 <- din_r2; ddat = din_r1

`default_nettype none

module two_stage_synchronizer_tb;

    //=========================================================================
    // Parameters
    //=========================================================================
    localparam int N = 32;

    //=========================================================================
    // Signals
    //=========================================================================
    reg  [N-1:0] sdat   = '0;
    reg          dclk   = 1'b0;
    reg          drst_n = 1'b0;
    wire [N-1:0] ddat;

    //=========================================================================
    // DUT
    //=========================================================================
    two_stage_synchronizer #(.N(N)) u_dut (
        .i_sdat   (sdat),
        .i_dclk   (dclk),
        .i_drst_n (drst_n),
        .o_ddat   (ddat)
    );

    //=========================================================================
    // Clock: 10 ns period
    //=========================================================================
    always #5ns dclk = ~dclk;

    //=========================================================================
    // Helper
    //=========================================================================
    int fail_count = 0;

    task automatic apply_and_check(
        input [N-1:0] stimulus,
        input string  label
    );
        // Drive sdat
        sdat = stimulus;
        // Two rising edges for synchroniser latency
        repeat (2) @(posedge dclk);
        #1ns;  // small combinational delay guard
        if (ddat !== stimulus) begin
            $display("FAIL %s: sdat=0x%0h ddat=0x%0h (expected match after 2 clocks)",
                     label, stimulus, ddat);
            fail_count++;
        end else
            $display("PASS %s: ddat=0x%0h after 2-cycle latency", label, ddat);
    endtask

    //=========================================================================
    // Test sequence
    //=========================================================================
    initial begin : TEST_SEQUENCE
        // Apply and release reset
        drst_n = 1'b0;
        repeat (4) @(posedge dclk);
        drst_n = 1'b1;
        // Let DUT settle post-reset
        repeat (4) @(posedge dclk);

        // --- Test 1: all-zeros ---
        apply_and_check(32'h0000_0000, "all_zeros");

        // --- Test 2: all-ones ---
        apply_and_check(32'hFFFF_FFFF, "all_ones");

        // --- Test 3: walking one (LSB) ---
        apply_and_check(32'h0000_0001, "walking_one_lsb");

        // --- Test 4: walking one (MSB) ---
        apply_and_check(32'h8000_0000, "walking_one_msb");

        // --- Test 5: alternating pattern ---
        apply_and_check(32'hAAAA_AAAA, "alt_0xAAAA");
        apply_and_check(32'h5555_5555, "alt_0x5555");

        // --- Test 6: rapid toggle — verify latency holds ---
        // Drive two different values back-to-back; only the last one should settle
        sdat = 32'hDEAD_BEEF;
        @(posedge dclk);    // one cycle with first value
        sdat = 32'hCAFE_BABE;
        repeat (2) @(posedge dclk);
        #1ns;
        if (ddat !== 32'hCAFE_BABE) begin
            $display("FAIL rapid_toggle: ddat=0x%0h expected 0xCAFEBABE", ddat);
            fail_count++;
        end else
            $display("PASS rapid_toggle: ddat=0x%0h", ddat);

        // --- Test 7: hold stable for many cycles ---
        sdat = 32'h1234_5678;
        repeat (2) @(posedge dclk);
        #1ns;
        begin
            // `automatic` so the initializer captures ddat at block entry
            // (after the two settling cycles above), not pre-T0. The
            // implicit-static default would snapshot ddat==0 at sim time 0,
            // which then always compares unequal to the post-settle value.
            automatic logic [N-1:0] stable = ddat;
            repeat (10) @(posedge dclk);
            #1ns;
            if (ddat !== stable) begin
                $display("FAIL stability: ddat changed while sdat stable");
                fail_count++;
            end else
                $display("PASS stability: ddat=0x%0h held for 10 extra clocks", ddat);
        end

        // --- Summary ---
        repeat (4) @(posedge dclk);
        if (fail_count == 0)
            $display("[TWO_STAGE_SYNC_TB] ALL TESTS PASSED");
        else
            $display("[TWO_STAGE_SYNC_TB] %0d TEST(S) FAILED", fail_count);
        $finish;
    end : TEST_SEQUENCE

    // Timeout watchdog
    initial begin
        #10us;
        $display("[TWO_STAGE_SYNC_TB] TIMEOUT");
        $finish;
    end

endmodule : two_stage_synchronizer_tb

`default_nettype wire
