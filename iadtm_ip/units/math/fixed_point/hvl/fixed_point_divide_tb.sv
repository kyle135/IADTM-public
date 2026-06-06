//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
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
    // Interface — reuse divide's interface (identical port set)
    //-------------------------------------------------------------------------
    divide_interface intf();

    //-------------------------------------------------------------------------
    // DUT — fixed_point_divide wrapper (not the raw divide module)
    //-------------------------------------------------------------------------
    fixed_point_divide #(.D(D), .R(R), .TOP("RTL")) u_dut (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .signed_unsigned ( intf.signed_unsigned ),
        .c               ( intf.c               )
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
