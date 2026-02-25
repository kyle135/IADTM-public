//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the FixedPointShiftRotate integration
//              wrapper. Reuses the ShiftRotate sub-module UVM infrastructure
//              (ShiftRotateHDL_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner ShiftRotate module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module FixedPointShiftRotate_tb;
    import uvm_pkg::*;
    import ShiftRotateHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int S = $clog2(D);

    //-------------------------------------------------------------------------
    // Interface — reuse ShiftRotate's interface (identical port set)
    //-------------------------------------------------------------------------
    ShiftRotateInterface intf();

    //-------------------------------------------------------------------------
    // DUT — FixedPointShiftRotate wrapper (not the raw ShiftRotate module)
    //-------------------------------------------------------------------------
    FixedPointShiftRotate #(.D(D), .S(S), .TOP("RTL")) u_dut (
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
        $dumpvars(0, FixedPointShiftRotate_tb);
    end

    initial begin
        uvm_config_db#(virtual ShiftRotateInterface)::set(null, "*", "intf", intf);
        run_test("ShiftRotateTest");
    end

endmodule : FixedPointShiftRotate_tb
