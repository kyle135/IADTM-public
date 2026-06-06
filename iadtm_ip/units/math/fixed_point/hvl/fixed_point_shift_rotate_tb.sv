//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the fixed_point_shift_rotate integration
//              wrapper. Reuses the shift_rotate sub-module UVM infrastructure
//              (shift_rotate_hdl_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner shift_rotate module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module fixed_point_shift_rotate_tb;
    import uvm_pkg::*;
    import shift_rotate_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int S = $clog2(D);

    //-------------------------------------------------------------------------
    // Interface — reuse shift_rotate's interface (identical port set)
    //-------------------------------------------------------------------------
    shift_rotate_interface intf();

    //-------------------------------------------------------------------------
    // DUT — fixed_point_shift_rotate wrapper (not the raw shift_rotate module)
    //-------------------------------------------------------------------------
    fixed_point_shift_rotate #(.D(D), .S(S), .TOP("RTL")) u_dut (
        .a               ( intf.a               ),
        .shift_direction ( intf.shift_direction ),
        .shift_amount    ( intf.shift_amount    ),
        .shift_type      ( intf.shift_type      ),
        .c               ( intf.c               )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, fixed_point_shift_rotate_tb);
    end

    initial begin
        uvm_config_db#(virtual shift_rotate_interface)::set(null, "*", "intf", intf);
        run_test("shift_rotate_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fixed_point_shift_rotate_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fixed_point_shift_rotate_tb] SIMULATION PASS");
        else
            $display("[fixed_point_shift_rotate_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fixed_point_shift_rotate_tb
