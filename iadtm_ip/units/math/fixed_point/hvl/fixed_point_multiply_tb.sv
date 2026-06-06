//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the fixed_point_multiply integration
//              wrapper. Reuses the multiply sub-module UVM infrastructure
//              (multiply_hdl_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner multiply module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module fixed_point_multiply_tb;
    import uvm_pkg::*;
    import multiply_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int R = 2*D;

    //-------------------------------------------------------------------------
    // Interface — reuse multiply's interface (identical port set)
    //-------------------------------------------------------------------------
    multiply_interface intf();

    //-------------------------------------------------------------------------
    // DUT — fixed_point_multiply wrapper (not the raw multiply module)
    //-------------------------------------------------------------------------
    fixed_point_multiply #(.D(D), .R(R), .TOP("RTL")) u_dut (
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
        $dumpvars(0, fixed_point_multiply_tb);
    end

    initial begin
        uvm_config_db#(virtual multiply_interface)::set(null, "*", "intf", intf);
        run_test("multiply_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fixed_point_multiply_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fixed_point_multiply_tb] SIMULATION PASS");
        else
            $display("[fixed_point_multiply_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fixed_point_multiply_tb
