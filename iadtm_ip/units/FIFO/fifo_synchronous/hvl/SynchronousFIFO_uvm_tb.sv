`ifndef __SYNCHRONOUSFIFO_UVM_TB__SV
    `define __SYNCHRONOUSFIFO_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the SynchronousFIFO IP.
//              Instantiates the SynchronousFIFO DUT connected through a
//              SynchronousFIFOInterface. Generates clock/reset and launches
//              the UVM test. Single clock domain.
//-----------------------------------------------------------------------------
module SynchronousFIFO_uvm_tb;
    import uvm_pkg::*;
    import SynchronousFIFOHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD        = 32;
    parameter int FIFO_DEPTH = 16;   // Small depth for faster simulation

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    SynchronousFIFOInterface intf();

    //-------------------------------------------------------------------------
    // Clock Generation (single domain)
    //-------------------------------------------------------------------------
    initial intf.clk = 1'b0;
    always #5 intf.clk = ~intf.clk;      // 100 MHz (10 ns period)

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.rstn = 1'b0;
        repeat (10) @(posedge intf.clk);
        intf.rstn = 1'b1;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    SynchronousFIFO #(
        .D ( AXD        ),
        .N ( FIFO_DEPTH )
    ) u_dut (
        .clk        ( intf.clk   ),
        .rstn       ( intf.rstn  ),
        .fifo_wdata ( intf.wdat  ),
        .fifo_wena  ( intf.wena  ),
        .fifo_full  ( intf.full  ),
        .fifo_rdata ( intf.rdat  ),
        .fifo_rena  ( intf.rena  ),
        .fifo_empty ( intf.empty )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("SynchronousFIFO.vcd");
        $dumpvars(0, SynchronousFIFO_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual SynchronousFIFOInterface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("SynchronousFIFOTest");
    end

endmodule : SynchronousFIFO_uvm_tb
`endif // __SYNCHRONOUSFIFO_UVM_TB__SV
