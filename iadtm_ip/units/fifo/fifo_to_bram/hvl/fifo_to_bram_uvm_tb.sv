//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Top-level UVM testbench for the fifo_to_bram module.
//              Instantiates the DUT, interface, clock/reset generation,
//              and launches the UVM test infrastructure.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps

`include "uvm_macros.svh"
import uvm_pkg::*;

`include "Interface/src/fifo_to_bram_interface.sv"
`include "fifo_to_bramhdl_pkg.sv"

import fifo_to_bramhdl_pkg::*;

module fifo_to_bram_uvm_tb;

    //-------------------------------------------------------------------------
    // Parameters (must match DUT defaults / config)
    //-------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;
    localparam int N = 64;
    localparam int B = D / 8;

    //-------------------------------------------------------------------------
    // Clock Generation
    //-------------------------------------------------------------------------
    localparam CLK_PERIOD = 10; // 100 MHz

    reg clk;
    initial clk = 1'b0;
    always #(CLK_PERIOD / 2) clk = ~clk;

    //-------------------------------------------------------------------------
    // Interface Instance
    //-------------------------------------------------------------------------
    fifo_to_bram_interface intf();
    assign intf.clk = clk;

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.rst_n = 1'b0;
        intf.reset_fifo_inputs();
        intf.reset_control_inputs();
        repeat (20) @(posedge clk);
        intf.rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    fifo_to_bram #(
        .A ( A ),
        .D ( D ),
        .N ( N ),
        .B ( B )
    ) u_dut (
        .clk        ( intf.clk        ),
        .rst_n       ( intf.rst_n       ),
        .arm        ( intf.arm        ),
        .done       ( intf.done       ),
        .fifo_rena  ( intf.fifo_rena  ),
        .fifo_rdata ( intf.fifo_rdata ),
        .fifo_empty ( intf.fifo_empty ),
        .bram_addr  ( intf.bram_addr  ),
        .bram_wdata ( intf.bram_wdata ),
        .bram_rdata ( intf.bram_rdata ),
        .bram_ena   ( intf.bram_ena   ),
        .bram_wena  ( intf.bram_wena  )
    );

    //-------------------------------------------------------------------------
    // UVM Launch
    //-------------------------------------------------------------------------
    initial begin
        uvm_config_db#(virtual fifo_to_bram_interface)::set(null, "*", "intf", intf);
        run_test("fifo_to_bram_test");
    end

    //-------------------------------------------------------------------------
    // Waveform Dump (optional)
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("fifo_to_bram.vcd");
        $dumpvars(0, fifo_to_bram_uvm_tb);
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fifo_to_bram_uvm_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fifo_to_bram_uvm_tb] SIMULATION PASS");
        else
            $display("[fifo_to_bram_uvm_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fifo_to_bram_uvm_tb
