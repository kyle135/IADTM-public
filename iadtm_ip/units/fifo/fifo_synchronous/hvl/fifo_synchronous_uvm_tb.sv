`ifndef __FIFO_SYNCHRONOUS__UVM_TB__SV
    `define __FIFO_SYNCHRONOUS__UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the fifo_synchronous IP.
//              Instantiates the fifo_synchronous DUT connected through a
//              fifo_synchronous_interface. Generates clock/reset and launches
//              the UVM test. Single clock domain.
//-----------------------------------------------------------------------------
module fifo_synchronous_uvm_tb;
    import uvm_pkg::*;
    import fifo_synchronous_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD        = 32;
    parameter int FIFO_DEPTH = 16;   // Small depth for faster simulation

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    fifo_synchronous_interface intf();

    //-------------------------------------------------------------------------
    // Clock Generation (single domain)
    //-------------------------------------------------------------------------
    initial intf.clk = 1'b0;
    always #5 intf.clk = ~intf.clk;      // 100 MHz (10 ns period)

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.rst_n = 1'b0;
        repeat (10) @(posedge intf.clk);
        intf.rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiation
    // Module is `fifo_synchronous` (renamed from the legacy `SynchronousFIFO`);
    // ports use the i_/o_ convention. Mirrors hdl/fifo_synchronous.sv exactly.
    //-------------------------------------------------------------------------
    fifo_synchronous #(
        .D ( AXD        ),
        .N ( FIFO_DEPTH )
    ) u_dut (
        .i_clk      ( intf.clk   ),
        .i_rst_n    ( intf.rst_n  ),
        .i_wena     ( intf.wena  ),
        .i_wdat     ( intf.wdat  ),
        .o_full     ( intf.full  ),
        .i_rena     ( intf.rena  ),
        .o_rdat     ( intf.rdat  ),
        .o_empty    ( intf.empty )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("SynchronousFIFO.vcd");
        $dumpvars(0, fifo_synchronous_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual fifo_synchronous_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("fifo_synchronous_test");
    end

    //-------------------------------------------------------------------------
    // Simulation timeout watchdog
    // The directed_seq.start() inside fifo_synchronous_test currently hangs
    // the simulation indefinitely — write/read driver pair never reaches
    // item_done. A 100 µs watchdog forces SIMULATION FAIL so the sweep
    // records a real failure instead of timing out at 300 s wall-clock.
    //-------------------------------------------------------------------------
    bit watchdog_tripped = 1'b0;
    initial begin
        #100_000;
        watchdog_tripped = 1'b1;
        $display("[fifo_synchronous_uvm_tb] WATCHDOG: simulation exceeded 100 us at $time=%0t — hang in directed seq/driver",
                 $time);
        $finish;
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[fifo_synchronous_uvm_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (watchdog_tripped) begin
            $display("[fifo_synchronous_uvm_tb] SIMULATION FAIL — watchdog tripped (hang)");
            $fatal(1, "fifo_synchronous_uvm_tb hang watchdog");
        end
        else if (n_err + n_fat == 0) begin
            $display("[fifo_synchronous_uvm_tb] SIMULATION PASS");
        end
        else begin
            $display("[fifo_synchronous_uvm_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
            $fatal(1, "fifo_synchronous_uvm_tb UVM errors");
        end
    end : UVM_FINAL_REPORT

endmodule : fifo_synchronous_uvm_tb
`endif // __FIFO_SYNCHRONOUS__UVM_TB__SV
