// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_tb                                      ║
// ║ Description : UVM test-bench top for fixed_point_add_subtract module.          ║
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
module fixed_point_add_subtract_tb;
    import uvm_pkg::*;
    import fixed_point_add_subtract_hdl_pkg::*;

    parameter int D = 32;

    fixed_point_add_subtract_interface intf ();

    fixed_point_add_subtract #(
        .D   (D),
        .TOP ("ripple_carry_add")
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
        $dumpvars(0, fixed_point_add_subtract_tb);
    end

    initial begin
        uvm_config_db #(virtual fixed_point_add_subtract_interface)::set(null, "*", "intf", intf);
        run_test("fixed_point_add_subtract_test");
    end
endmodule
