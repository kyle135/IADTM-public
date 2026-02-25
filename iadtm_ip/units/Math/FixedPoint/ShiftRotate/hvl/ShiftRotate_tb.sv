// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotate_tb                                                ║
// ║ Description : UVM test-bench top for ShiftRotate module.                    ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
`timescale 1ns/1ps
`include "uvm_macros.svh"
module ShiftRotate_tb;
    import uvm_pkg::*;
    import ShiftRotateHDL_pkg::*;

    parameter int D = 32;
    parameter int S = $clog2(D);

    ShiftRotateInterface #(.D(D), .S(S)) intf ();

    ShiftRotate #(
        .D   (D),
        .S   (S),
        .TOP ("RTL")
    ) u_dut (
        .a               (intf.a),
        .shift_direction (intf.shift_direction),
        .shift_amount    (intf.shift_amount),
        .shift_type      (intf.shift_type),
        .c               (intf.c)
    );

    initial begin
        $dumpfile("testbench.vcd");
        $dumpvars(0, ShiftRotate_tb);
    end

    initial begin
        uvm_config_db #(virtual ShiftRotateInterface)::set(null, "*", "intf", intf);
        run_test("ShiftRotateTest");
    end
endmodule