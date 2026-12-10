//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the fixed_point_divide integration
//              wrapper. Reuses the divide sub-module UVM infrastructure
//              (divide_hdl_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner divide module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module fixed_point_divide_tb;
    import uvm_pkg::*;
    import divide_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int R = 2*D;

    //-------------------------------------------------------------------------
    // Interface — divide's interface; c = {remainder, quotient}
    //-------------------------------------------------------------------------
    divide_interface intf();

    //-------------------------------------------------------------------------
    // DUT — fixed_point_divide wrapper (not the raw divide module)
    //-------------------------------------------------------------------------
    // The interface's c carries {remainder, quotient}
    fixed_point_divide #(.D(D), .TOP("restoring")) u_dut (
        .dividend        ( intf.a               ),
        .divisor         ( intf.b               ),
        .signed_unsigned ( intf.signed_unsigned ),
        .quotient        ( intf.c[D-1:0]        ),
        .remainder       ( intf.c[R-1:D]        )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, fixed_point_divide_tb);
    end

    initial begin
        uvm_config_db#(virtual divide_interface)::set(null, "*", "intf", intf);
        run_test("divide_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fixed_point_divide_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fixed_point_divide_tb] SIMULATION PASS");
        else
            $display("[fixed_point_divide_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fixed_point_divide_tb
