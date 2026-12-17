// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_tb                                                ║
// ║ Description : UVM test-bench top for shift_rotate module.                    ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
// ╚══════════════════════════════════════════════════════════════════════════════╝
`timescale 1ns/1ps
`include "uvm_macros.svh"
module shift_rotate_tb;
    import uvm_pkg::*;
    import shift_rotate_hdl_pkg::*;

    parameter int D = 32;
    parameter int S = $clog2(D);

    // The UVM classes take the interface at its default D and S; overriding them here
    // makes Verilator reject the virtual interface handle.
    shift_rotate_interface intf ();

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

    // UVM pass/fail summary
    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[shift_rotate_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[shift_rotate_tb] SIMULATION PASS");
        else
            $display("[shift_rotate_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : shift_rotate_tb