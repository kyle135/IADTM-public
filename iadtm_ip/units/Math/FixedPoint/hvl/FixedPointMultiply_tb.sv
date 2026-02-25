//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the FixedPointMultiply integration
//              wrapper. Reuses the Multiply sub-module UVM infrastructure
//              (MultiplyHDL_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner Multiply module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module FixedPointMultiply_tb;
    import uvm_pkg::*;
    import MultiplyHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int R = 2*D;

    //-------------------------------------------------------------------------
    // Interface — reuse Multiply's interface (identical port set)
    //-------------------------------------------------------------------------
    MultiplyInterface intf();

    //-------------------------------------------------------------------------
    // DUT — FixedPointMultiply wrapper (not the raw Multiply module)
    //-------------------------------------------------------------------------
    FixedPointMultiply #(.D(D), .R(R), .TOP("RTL")) u_dut (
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
        $dumpvars(0, FixedPointMultiply_tb);
    end

    initial begin
        uvm_config_db#(virtual MultiplyInterface)::set(null, "*", "intf", intf);
        run_test("MultiplyTest");
    end

endmodule : FixedPointMultiply_tb
