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
        .i_clk      ( ahb_if.clk      ),
        .i_rst_n     ( ahb_if.rst_n     ),
        .i_m_HSEL   ( ahb_if.m_HSEL   ),
        .i_m_HWRITE ( ahb_if.m_HWRITE ),
        .i_m_HTRANS ( ahb_if.m_HTRANS ),
        .i_m_HSIZE  ( ahb_if.m_HSIZE  ),
        .i_m_HPROT  ( ahb_if.m_HPROT  ),
        .i_m_HADDR  ( ahb_if.m_HADDR  ),
        .i_m_HWDATA ( ahb_if.m_HWDATA ),
        .o_m_HRDATA ( ahb_if.m_HRDATA ),
        .o_m_HREADY ( ahb_if.m_HREADY ),
        .o_s_HSEL   ( ahb_if.s_HSEL   ),
        .o_s_HWRITE ( ahb_if.s_HWRITE ),
        .o_s_HTRANS ( ahb_if.s_HTRANS ),
        .o_s_HSIZE  ( ahb_if.s_HSIZE  ),
        .o_s_HPROT  ( ahb_if.s_HPROT  ),
        .o_s_HADDR  ( ahb_if.s_HADDR  ),
        .o_s_HWDATA ( ahb_if.s_HWDATA ),
        .i_s_HRDATA ( ahb_if.s_HRDATA ),
        .i_s_HREADY ( ahb_if.s_HREADY )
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
