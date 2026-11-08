//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_arbiter_tb
// Description:  UVM dual-top testbench for ahb_arbiter.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
module ahb_arbiter_tb;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import ahb_hdl_pkg::*;
    import ahb_arbiter_hvl_pkg::*;

    localparam int N = AHB_ARB_N;
    localparam int A = AHB_ARB_A;
    localparam int D = AHB_ARB_D;

    logic clk;

    // Free-running clock
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    ahb_arbiter_interface #(
        .N ( N ),
        .A ( A ),
        .D ( D )
    ) ahb_if (
        .clk ( clk )
    );

    // DUT
    ahb_arbiter #(
        .N ( N ),
        .A ( A ),
        .D ( D )
    ) u_dut (
        .clk      ( ahb_if.clk      ),
        .rst_n     ( ahb_if.rst_n     ),
        .m_HSEL   ( ahb_if.m_HSEL   ),
        .m_HWRITE ( ahb_if.m_HWRITE ),
        .m_HTRANS ( ahb_if.m_HTRANS ),
        .m_HSIZE  ( ahb_if.m_HSIZE  ),
        .m_HPROT  ( ahb_if.m_HPROT  ),
        .m_HADDR  ( ahb_if.m_HADDR  ),
        .m_HWDATA ( ahb_if.m_HWDATA ),
        .m_HRDATA ( ahb_if.m_HRDATA ),
        .m_HREADY ( ahb_if.m_HREADY ),
        .s_HSEL   ( ahb_if.s_HSEL   ),
        .s_HWRITE ( ahb_if.s_HWRITE ),
        .s_HTRANS ( ahb_if.s_HTRANS ),
        .s_HSIZE  ( ahb_if.s_HSIZE  ),
        .s_HPROT  ( ahb_if.s_HPROT  ),
        .s_HADDR  ( ahb_if.s_HADDR  ),
        .s_HWDATA ( ahb_if.s_HWDATA ),
        .s_HRDATA ( ahb_if.s_HRDATA ),
        .s_HREADY ( ahb_if.s_HREADY )
    );

    // Reset sequence
    initial begin
        ahb_if.initialize();
        repeat (5) @(posedge clk);
        ahb_if.rst_n = 1'b1;
    end

    // Launch UVM
    initial begin
        uvm_config_db#(virtual ahb_arbiter_interface #(
            .N ( N ),
            .A ( A ),
            .D ( D )))::set(null, "*", "vif", ahb_if);

        // Default test can be overridden with +UVM_TESTNAME
        run_test("ahb_arbiter_smoke_test");
    end

    // UVM pass/fail summary
    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[ahb_arbiter_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[ahb_arbiter_tb] SIMULATION PASS");
        else
            $display("[ahb_arbiter_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : ahb_arbiter_tb
