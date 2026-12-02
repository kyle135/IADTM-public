// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_tb                                     ║
// ║ Description : UVM top-level testbench for the fixed_point_count_leading IP.    ║
// ║               Instantiates both fixed_point_count_leading_zeros and             ║
// ║               fixed_point_count_leading_ones in parallel, sharing the same      ║
// ║               stimulus interface. A single UVM environment drives           ║
// ║               stimulus, captures all outputs, and checks correctness via    ║
// ║               the scoreboard.                                               ║
// ║                                                                             ║
// ║               Modules under test:                                           ║
// ║                 [0] fixed_point_count_leading_zeros                              ║
// ║                 [1] fixed_point_count_leading_ones                               ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module fixed_point_count_leading_tb;
    import uvm_pkg::*;
    import fixed_point_count_leading_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int C = $clog2(D+1);

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    fixed_point_count_leading_interface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiations — both share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] fixed_point_count_leading_zeros
    fixed_point_count_leading_zeros #(.D(D)) u_clz (
        .a ( intf.a     ),
        .c ( intf.c_clz )
    );

    // [1] fixed_point_count_leading_ones
    fixed_point_count_leading_ones #(.D(D)) u_clo (
        .a ( intf.a     ),
        .c ( intf.c_clo )
    );

    //-------------------------------------------------------------------------
    // VCD Waveform Dump
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, fixed_point_count_leading_tb);
    end

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        uvm_config_db#(virtual fixed_point_count_leading_interface)::set(null, "*", "intf", intf);
        run_test("fixed_point_count_leading_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fixed_point_count_leading_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fixed_point_count_leading_tb] SIMULATION PASS");
        else
            $display("[fixed_point_count_leading_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fixed_point_count_leading_tb
