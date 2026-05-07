//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        wishbone_generic_master_tb.sv
// Module:      wishbone_generic_master_tb
// Description: Directed testbench for the `wishbone_generic_master` module.
//
// NOTE: The current RTL body is a stub (no internal logic yet).  This testbench
//       verifies that the module compiles, instantiates correctly, and that all
//       output ports are driveable / observable.  Tests will be extended as the
//       RTL is implemented.
//
// Wishbone B4 master port signals under test:
//   addr_o   — address driven by master
//   dat_o    — data driven by master to slave
//   we_o     — write enable
//   sel_o    — byte lane selects
//   stb_o    — strobe (valid transfer)
//   cyc_o    — bus cycle active
//   lock_o   — locked sequence
//   taga_o   — address tag
//
// Slave-model response signals driven by TB:
//   dat_i    — data from slave
//   ack_i    — transfer complete
//   err_i    — error
//   stall_i  — pipeline stall
//   rty_i    — retry
//   tagc_o   — cycle tag (driven by slave; 'o' suffix is from slave's POV)
//
// Test Plan:
//   T1: After reset all master outputs stable (no X/Z).
//   T2: Slave ack – assert ack_i for one cycle; observe no fault.
//   T3: Slave stall – assert stall_i; observe no fault.
//   T4: Slave error – assert err_i; observe no fault.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module wishbone_generic_master_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int D = 32;
    localparam int B = D / 8;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit          clk_i  = 1'b0;
    bit          rst_i  = 1'b1;

    // Slave-side inputs (driven by testbench)
    bit [D-1:0]  dat_i   = '0;
    bit          err_i   = 1'b0;
    bit          stall_i = 1'b0;
    bit          rty_i   = 1'b0;
    bit          ack_i   = 1'b0;
    bit          tagc_o  = 1'b0;   // cycle tag from slave

    // Master outputs
    wire [D-1:0] addr_o;
    wire [D-1:0] dat_o;
    wire         we_o;
    wire [B-1:0] sel_o;
    wire         stb_o;
    wire         cyc_o;
    wire         lock_o;
    wire         taga_o;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk_i = ~clk_i;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #5us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    wishbone_generic_master
    #(  .D                 ( D ),
        .B                 ( B ),
        .BURST_ENABLE      ( 1 ),
        .PIPE_LINE_ENABLED ( 1 ))
    u_dut
    (   .clk_i  ( clk_i  ),
        .rst_i  ( rst_i  ),
        .addr_o ( addr_o ),
        .dat_i  ( dat_i  ),
        .dat_o  ( dat_o  ),
        .we_o   ( we_o   ),
        .err_i  ( err_i  ),
        .lock_o ( lock_o ),
        .stall_i( stall_i),
        .rty_i  ( rty_i  ),
        .sel_o  ( sel_o  ),
        .stb_o  ( stb_o  ),
        .ack_i  ( ack_i  ),
        .cyc_o  ( cyc_o  ),
        .taga_o ( taga_o ),
        .tagc_o ( tagc_o ));

    //-----------------------------------------------------------------------------------
    // Check: no X/Z on a 1-bit output
    //-----------------------------------------------------------------------------------
    task automatic check_defined_bit(input string lbl, input logic val);
        if ($isunknown(val)) begin
            $display("[FAIL] %s : output is X/Z @%t", lbl, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : %0b @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_defined_bus(input string lbl, input logic [D-1:0] val);
        if ($isunknown(val)) begin
            $display("[FAIL] %s : output contains X/Z (0x%08h) @%t", lbl, val, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("wishbone_generic_master.vcd");
        $dumpvars(0, wishbone_generic_master_tb);

        // ------------------------------------------------------------------
        // T1: Hold reset; verify outputs are defined (not X/Z)
        // ------------------------------------------------------------------
        $display("--- T1: In-reset output stability ---");
        rst_i = 1'b1;
        repeat(5) @(posedge clk_i);
        check_defined_bus("T1_addr_o", addr_o);
        check_defined_bus("T1_dat_o",  dat_o);
        check_defined_bit("T1_we_o",   we_o);
        check_defined_bit("T1_stb_o",  stb_o);
        check_defined_bit("T1_cyc_o",  cyc_o);
        check_defined_bit("T1_lock_o", lock_o);
        rst_i = 1'b0;
        $display("[INFO] Out of reset @%t", $realtime);
        repeat(3) @(posedge clk_i);

        // ------------------------------------------------------------------
        // T2: Slave ack
        // ------------------------------------------------------------------
        $display("--- T2: Slave ack ---");
        dat_i = 32'hDEAD_BEEF;
        ack_i = 1'b1;
        @(posedge clk_i);
        ack_i = 1'b0;
        @(posedge clk_i);
        check_defined_bus("T2_addr_o_post_ack", addr_o);

        // ------------------------------------------------------------------
        // T3: Slave stall
        // ------------------------------------------------------------------
        $display("--- T3: Slave stall ---");
        stall_i = 1'b1;
        repeat(4) @(posedge clk_i);
        check_defined_bit("T3_cyc_o_during_stall", cyc_o);
        stall_i = 1'b0;
        @(posedge clk_i);

        // ------------------------------------------------------------------
        // T4: Slave error
        // ------------------------------------------------------------------
        $display("--- T4: Slave error ---");
        err_i = 1'b1;
        @(posedge clk_i);
        err_i = 1'b0;
        @(posedge clk_i);
        check_defined_bit("T4_cyc_o_post_err", cyc_o);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : wishbone_generic_master_tb
`default_nettype wire
