`ifndef __FIFO_READ_BUFFER_UVM_TB__SV
    `define __FIFO_READ_BUFFER_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the FIFO_Read_Buffer IP.
//              Instantiates a SynchronousFIFO feeding into the
//              FIFO_Read_Buffer DUT, connected through a
//              FIFO_Read_BufferInterface. Uses a single clock domain.
//-----------------------------------------------------------------------------
module FIFO_Read_Buffer_uvm_tb;
    import uvm_pkg::*;
    import FIFO_Read_BufferHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD          = 32;
    parameter int FIFO_DEPTH   = 16;     // Upstream FIFO depth
    parameter int BUFFER_DEPTH = 2;      // DUT buffer depth

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    FIFO_Read_BufferInterface intf();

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
    // Internal Signals (SynchronousFIFO <-> FIFO_Read_Buffer)
    //-------------------------------------------------------------------------
    wire              fifo_rena;
    wire [AXD-1:0]    fifo_rdata;
    wire              fifo_empty;

    //-------------------------------------------------------------------------
    // Upstream Synchronous FIFO
    //-------------------------------------------------------------------------
    SynchronousFIFO #(
        .D ( AXD        ),
        .N ( FIFO_DEPTH )
    ) u_fifo (
        .clk        ( intf.clk   ),
        .rstn       ( intf.rstn  ),
        .fifo_wdata ( intf.wdat  ),
        .fifo_wena  ( intf.wena  ),
        .fifo_full  ( intf.full  ),
        .fifo_rdata ( fifo_rdata ),
        .fifo_rena  ( fifo_rena  ),
        .fifo_empty ( fifo_empty )
    );

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    FIFO_Read_Buffer #(
        .AXD          ( AXD          ),
        .BUFFER_DEPTH ( BUFFER_DEPTH )
    ) u_dut (
        .clk             ( intf.clk             ),
        .rstn            ( intf.rstn            ),
        .in_fifo_rena    ( fifo_rena            ),
        .in_fifo_rdata   ( fifo_rdata           ),
        .in_fifo_empty   ( fifo_empty           ),
        .out_fifo_rena   ( intf.out_fifo_rena   ),
        .out_fifo_rdata  ( intf.out_fifo_rdata  ),
        .out_fifo_empty  ( intf.out_fifo_empty  )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("FIFO_Read_Buffer.vcd");
        $dumpvars(0, FIFO_Read_Buffer_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual FIFO_Read_BufferInterface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("FIFO_Read_BufferTest");
    end

endmodule : FIFO_Read_Buffer_uvm_tb
`endif // __FIFO_READ_BUFFER_UVM_TB__SV
