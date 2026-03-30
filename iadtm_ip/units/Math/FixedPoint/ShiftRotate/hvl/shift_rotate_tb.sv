// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_tb                                                ║
// ║ Description : UVM test-bench top for shift_rotate module.                    ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
`timescale 1ns/1ps
`include "uvm_macros.svh"
module shift_rotate_tb;
    import uvm_pkg::*;
    import shift_rotate_hdl_pkg::*;

    parameter int D = 32;
    parameter int S = $clog2(D);

    shift_rotate_interface #(.D(D), .S(S)) intf ();

    shift_rotate #(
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
        $dumpvars(0, shift_rotate_tb);
    end

    initial begin
        uvm_config_db #(virtual shift_rotate_interface)::set(null, "*", "intf", intf);
        run_test("shift_rotate_test");
    end
endmodule