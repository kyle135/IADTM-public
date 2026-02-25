// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtract_tb                                      ║
// ║ Description : UVM test-bench top for FixedPointAddSubtract module.          ║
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
module FixedPointAddSubtract_tb;
    import uvm_pkg::*;
    import FixedPointAddSubtractHDL_pkg::*;

    parameter int D = 32;

    FixedPointAddSubtractInterface intf ();

    FixedPointAddSubtract #(
        .D   (D),
        .TOP ("RippleCarryAdd")
    ) u_dut (
        .subtract        (intf.subtract),
        .a               (intf.a),
        .b               (intf.b),
        .ci              (intf.ci),
        .signed_unsigned (intf.signed_unsigned),
        .c               (intf.c),
        .co              (intf.co)
    );

    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, FixedPointAddSubtract_tb);
    end

    initial begin
        uvm_config_db #(virtual FixedPointAddSubtractInterface)::set(null, "*", "intf", intf);
        run_test("FixedPointAddSubtractTest");
    end
endmodule
