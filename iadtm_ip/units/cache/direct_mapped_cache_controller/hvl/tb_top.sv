// Author: Kyle D. Gilsdorf
// tb_top — SystemVerilog top module for the cache controller UVM testbench.
//
// This is the only non-package SystemVerilog file in the testbench.  Its jobs:
//   1. Generate the clock.
//   2. Instantiate the DUT and the interface.
//   3. Connect the DUT ports to the interface signals.
//   4. Push the virtual interface handle into uvm_config_db.
//   5. Call run_test() to hand control to the UVM factory.
//
// The test class to run is selected at simulation time via:
//   +UVM_TESTNAME=cache_read_test

`timescale 1ns/1ps

import uvm_pkg::*;
`include "uvm_macros.svh"

import cache_controller_pkg::*;
import cache_tb_pkg::*;

module tb_top;

    // ── Clock generation ──────────────────────────────────────────────────────
    logic clk = 1'b0;
    always #5 clk = ~clk;   // 100 MHz, 10 ns period

    // ── Interface instance ────────────────────────────────────────────────────
    cache_if dut_if (.clk(clk));

    // ── DUT ───────────────────────────────────────────────────────────────────
    cache_controller u_dut (
        .clk       ( clk               ),
        .rst_n      ( dut_if.rst_n       ),
        .cpu_req   ( dut_if.cpu_req    ),
        .cpu_addr  ( dut_if.cpu_addr   ),
        .cpu_we    ( dut_if.cpu_we     ),
        .cpu_wdata ( dut_if.cpu_wdata  ),
        .cpu_ack   ( dut_if.cpu_ack    ),
        .cpu_rdata ( dut_if.cpu_rdata  ),
        .mem_req   ( dut_if.mem_req    ),
        .mem_addr  ( dut_if.mem_addr   ),
        .mem_we    ( dut_if.mem_we     ),
        .mem_wdata ( dut_if.mem_wdata  ),
        .mem_ack   ( dut_if.mem_ack    ),
        .mem_rdata ( dut_if.mem_rdata  )
    );

    // ── Push the virtual interface into config_db ─────────────────────────────
    // Every UVM component fetches it with:
    //   uvm_config_db #(virtual cache_if)::get(this, "", "vif", vif)
    initial begin
        uvm_config_db #(virtual cache_if)::set(null, "uvm_test_top.*", "vif", dut_if);
        run_test();  // UVM factory picks the test from +UVM_TESTNAME
    end

    // ── Simulation timeout guard ──────────────────────────────────────────────
    initial begin
        #1_000_000;
        `uvm_fatal("TIMEOUT", "Simulation exceeded 1 ms — check for a hung FSM")
    end


    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[tb_top] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[tb_top] SIMULATION PASS");
        else
            $display("[tb_top] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : tb_top
