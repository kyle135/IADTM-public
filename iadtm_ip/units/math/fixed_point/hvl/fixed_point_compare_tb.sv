//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the fixed_point_compare integration
//              wrapper. Reuses the compare sub-module UVM infrastructure
//              (compare_hdl_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner compare module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module fixed_point_compare_tb;
    import uvm_pkg::*;
    import compare_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface — reuse compare's interface (identical port set)
    //-------------------------------------------------------------------------
    compare_interface intf();

    //-------------------------------------------------------------------------
    // DUT — fixed_point_compare wrapper (not the raw compare module)
    //-------------------------------------------------------------------------
    fixed_point_compare #(.D(D)) u_dut (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .signed_unsigned ( intf.signed_unsigned ),
        .gt              ( intf.gt              ),
        .eq              ( intf.eq              ),
        .lt              ( intf.lt              )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, fixed_point_compare_tb);
    end

    initial begin
        uvm_config_db#(virtual compare_interface)::set(null, "*", "intf", intf);
        run_test("compare_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fixed_point_compare_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fixed_point_compare_tb] SIMULATION PASS");
        else
            $display("[fixed_point_compare_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fixed_point_compare_tb
