//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM testbench top for the FixedPointCompare integration
//              wrapper. Reuses the Compare sub-module UVM infrastructure
//              (CompareHDL_pkg) to verify that the wrapper correctly
//              passes parameters and ports to the inner Compare module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"
module FixedPointCompare_tb;
    import uvm_pkg::*;
    import CompareHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface — reuse Compare's interface (identical port set)
    //-------------------------------------------------------------------------
    CompareInterface intf();

    //-------------------------------------------------------------------------
    // DUT — FixedPointCompare wrapper (not the raw Compare module)
    //-------------------------------------------------------------------------
    FixedPointCompare #(.D(D)) u_dut (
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
        $dumpvars(0, FixedPointCompare_tb);
    end

    initial begin
        uvm_config_db#(virtual CompareInterface)::set(null, "*", "intf", intf);
        run_test("CompareTest");
    end

endmodule : FixedPointCompare_tb
