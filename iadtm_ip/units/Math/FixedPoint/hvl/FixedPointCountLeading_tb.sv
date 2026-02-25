// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeading_tb                                     ║
// ║ Description : UVM top-level testbench for the FixedPointCountLeading IP.    ║
// ║               Instantiates both FixedPointCountLeadingZeros and             ║
// ║               FixedPointCountLeadingOnes in parallel, sharing the same      ║
// ║               stimulus interface. A single UVM environment drives           ║
// ║               stimulus, captures all outputs, and checks correctness via    ║
// ║               the scoreboard.                                               ║
// ║                                                                             ║
// ║               Modules under test:                                           ║
// ║                 [0] FixedPointCountLeadingZeros                              ║
// ║                 [1] FixedPointCountLeadingOnes                               ║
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
module FixedPointCountLeading_tb;
    import uvm_pkg::*;
    import FixedPointCountLeadingHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int C = $clog2(D);

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    FixedPointCountLeadingInterface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiations — both share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] FixedPointCountLeadingZeros
    FixedPointCountLeadingZeros #(.D(D)) u_clz (
        .a ( intf.a     ),
        .c ( intf.c_clz )
    );

    // [1] FixedPointCountLeadingOnes
    FixedPointCountLeadingOnes #(.D(D)) u_clo (
        .a ( intf.a     ),
        .c ( intf.c_clo )
    );

    //-------------------------------------------------------------------------
    // VCD Waveform Dump
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, FixedPointCountLeading_tb);
    end

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        uvm_config_db#(virtual FixedPointCountLeadingInterface)::set(null, "*", "intf", intf);
        run_test("FixedPointCountLeadingTest");
    end

endmodule : FixedPointCountLeading_tb
