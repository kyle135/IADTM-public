`ifndef __FIFO_TO_AXIS_UVM_TB__SV
    `define __FIFO_TO_AXIS_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the FIFO_To_AXIS bridge IP.
//              Instantiates an AsynchronousFIFO feeding into the FIFO_To_AXIS
//              DUT, connected through a FIFO_To_AXISInterface. Generates
//              independent write and read clocks, applies reset, and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module FIFO_To_AXIS_uvm_tb;
    import uvm_pkg::*;
    import FIFO_To_AXISHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD        = 32;
    parameter int FIFO_DEPTH = 16;   // Small depth for faster simulation

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    FIFO_To_AXISInterface intf();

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
        intf.wrstn = 1'b0;
        intf.rstn  = 1'b0;
        repeat (10) @(posedge intf.wclk);
        intf.wrstn = 1'b1;
        repeat (5) @(posedge intf.clk);
        intf.rstn  = 1'b1;
    end

    //-------------------------------------------------------------------------
    // Internal Signals (FIFO <-> FIFO_To_AXIS bridge)
    //-------------------------------------------------------------------------
    wire             fifo_rena;
    wire [AXD-1:0]   fifo_rdata;
    wire             fifo_empty;

    //-------------------------------------------------------------------------
    // FIFO Instantiation
    //-------------------------------------------------------------------------
    AsynchronousFIFO #(
        .D ( AXD        ),
        .N ( FIFO_DEPTH )
    ) u_fifo (
        .wclk  ( intf.wclk  ),
        .wrstn ( intf.wrstn ),
        .wena  ( intf.wena  ),
        .wdat  ( intf.wdat  ),
        .full  ( intf.full  ),
        .rclk  ( intf.clk   ),
        .rrstn ( intf.rstn  ),
        .rena  ( fifo_rena  ),
        .rdat  ( fifo_rdata ),
        .empty ( fifo_empty )
    );

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    FIFO_To_AXIS #(
        .AXD ( AXD )
    ) u_dut (
        .clk         ( intf.clk         ),
        .rstn        ( intf.rstn        ),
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
        $dumpfile("FIFO_To_AXIS.vcd");
        $dumpvars(0, FIFO_To_AXIS_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual FIFO_To_AXISInterface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("FIFO_To_AXISTest");
    end

endmodule : FIFO_To_AXIS_uvm_tb
`endif // __FIFO_TO_AXIS_UVM_TB__SV
