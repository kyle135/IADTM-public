//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the FixedPointDivide integration
//              wrapper. Reuses the Divide sub-module UVM infrastructure
//              (DivideHDL_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner Divide module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module FixedPointDivide_tb;
    import uvm_pkg::*;
    import DivideHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int R = 2*D;

    //-------------------------------------------------------------------------
    // Interface — reuse Divide's interface (identical port set)
    //-------------------------------------------------------------------------
    DivideInterface intf();

    //-------------------------------------------------------------------------
    // DUT — FixedPointDivide wrapper (not the raw Divide module)
    //-------------------------------------------------------------------------
    FixedPointDivide #(.D(D), .R(R), .TOP("RTL")) u_dut (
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
        $dumpvars(0, FixedPointDivide_tb);
    end

    initial begin
        uvm_config_db#(virtual DivideInterface)::set(null, "*", "intf", intf);
        run_test("DivideTest");
    end

endmodule : FixedPointDivide_tb
