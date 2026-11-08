`ifndef __FIFO_TO_AXIS_UVM_TB__SV
    `define __FIFO_TO_AXIS_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the fifo_to_axis bridge IP.
//              Instantiates an AsynchronousFIFO feeding into the fifo_to_axis
//              DUT, connected through a fifo_to_axis_interface. Generates
//              independent write and read clocks, applies reset, and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module fifo_to_axis_uvm_tb;
    import uvm_pkg::*;
    import fifo_to_axishdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD        = 32;
    parameter int FIFO_DEPTH = 16;   // Small depth for faster simulation

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    fifo_to_axis_interface intf();

    //-------------------------------------------------------------------------
    // Clock Generation
    //-------------------------------------------------------------------------
    initial intf.wclk = 1'b0;
    always #4  intf.wclk = ~intf.wclk;   // 125 MHz write clock (8ns period)

    initial intf.clk = 1'b0;
    always #5  intf.clk = ~intf.clk;     // 100 MHz read/AXIS clock (10ns period)

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.wrst_n = 1'b0;
        intf.rst_n  = 1'b0;
        repeat (10) @(posedge intf.wclk);
        intf.wrst_n = 1'b1;
        repeat (5) @(posedge intf.clk);
        intf.rst_n  = 1'b1;
    end

    //-------------------------------------------------------------------------
    // Internal Signals (FIFO <-> fifo_to_axis bridge)
    //-------------------------------------------------------------------------
    wire             fifo_rena;
    wire [AXD-1:0]   fifo_rdata;
    wire             fifo_empty;

    //-------------------------------------------------------------------------
    // FIFO Instantiation
    //-------------------------------------------------------------------------
    fifo_asynchronous #(
        .D ( AXD        ),
        .N ( FIFO_DEPTH )
    ) u_fifo (
        .i_wclk  ( intf.wclk  ),
        .i_wrst_n( intf.wrst_n ),
        .i_wena  ( intf.wena  ),
        .i_wdat  ( intf.wdat  ),
        .o_full  ( intf.full  ),
        .i_rclk  ( intf.clk   ),
        .i_rrst_n( intf.rst_n  ),
        .i_rena  ( fifo_rena  ),
        .o_rdat  ( fifo_rdata ),
        .o_empty ( fifo_empty )
    );

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    fifo_to_axis #(
        .AXD ( AXD )
    ) u_dut (
        .clk         ( intf.clk         ),
        .rst_n        ( intf.rst_n        ),
        .fifo_rena   ( fifo_rena        ),
        .fifo_rdata  ( fifo_rdata       ),
        .fifo_empty  ( fifo_empty       ),
        .axis_tready ( intf.axis_tready ),
        .axis_tvalid ( intf.axis_tvalid ),
        .axis_tdata  ( intf.axis_tdata  )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("fifo_to_axis.vcd");
        $dumpvars(0, fifo_to_axis_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual fifo_to_axis_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("fifo_to_axis_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fifo_to_axis_uvm_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[fifo_to_axis_uvm_tb] SIMULATION PASS");
        else
            $display("[fifo_to_axis_uvm_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : fifo_to_axis_uvm_tb
`endif // __FIFO_TO_AXIS_UVM_TB__SV
