`ifndef __FIFO_ASYNCHRONOUS_UVM_TB__SV
    `define __FIFO_ASYNCHRONOUS_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the AsynchronousFIFO IP.
//              Instantiates the DUT connected to an asynchronous_fifo_interface,
//              generates independent write and read clocks, applies reset,
//              and launches the UVM test.
//-----------------------------------------------------------------------------
module fifo_asynchronous_uvm_tb;
    import uvm_pkg::*;
    import fifo_asynchronous_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int N = 16;   // Small depth for faster simulation

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    fifo_asynchronous_interface intf();

    //-------------------------------------------------------------------------
    // Clock Generation
    //-------------------------------------------------------------------------
    initial intf.wclk = 1'b0;
    always #5  intf.wclk = ~intf.wclk;   // 100 MHz write clock (10ns period)

    initial intf.rclk = 1'b0;
    always #7  intf.rclk = ~intf.rclk;   // ~71 MHz read clock  (14ns period)

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.wrst_n = 1'b0;
        intf.rrst_n = 1'b0;
        repeat (10) @(posedge intf.wclk);
        intf.wrst_n = 1'b1;
        repeat (5) @(posedge intf.rclk);
        intf.rrst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    fifo_asynchronous #(
        .D ( D ),
        .N ( N )
    ) u_dut (
        .i_wclk         ( intf.wclk   ),
        .i_wrst_n       ( intf.wrst_n ),
        .i_wena         ( intf.wena   ),
        .i_wdat         ( intf.wdat   ),
        .o_full         ( intf.full   ),
        .o_almost_full  (             ),
        .i_rclk         ( intf.rclk   ),
        .i_rrst_n       ( intf.rrst_n ),
        .i_rena         ( intf.rena   ),
        .o_rdat         ( intf.rdat   ),
        .o_empty        ( intf.empty  ),
        .o_almost_empty (             )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("fifo_asynchronous.vcd");
        $dumpvars(0, fifo_asynchronous_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual fifo_asynchronous_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("fifo_asynchronous_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fifo_asynchronous_uvm_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fifo_asynchronous_uvm_tb] SIMULATION PASS");
        else
            $display("[fifo_asynchronous_uvm_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fifo_asynchronous_uvm_tb
`endif // __FIFO_ASYNCHRONOUS_TB__SV
