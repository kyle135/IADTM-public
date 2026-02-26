`ifndef __FIFOWRITEBUFFER_UVM_TB__SV
    `define __FIFOWRITEBUFFER_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the FIFO_Write_Buffer IP.
//              Instantiates the FIFO_Write_Buffer DUT connected through a
//              FIFOWriteBufferInterface. Generates clock/reset and launches
//              the UVM test. Single clock domain.
//-----------------------------------------------------------------------------
module FIFO_Write_Buffer_uvm_tb;
    import uvm_pkg::*;
    import FIFOWriteBufferHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int AXD          = 64;
    parameter int BUFFER_DEPTH = 4;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    FIFOWriteBufferInterface intf();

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
    FIFO_Write_Buffer #(
        .AXD          ( AXD          ),
        .BUFFER_DEPTH ( BUFFER_DEPTH )
    ) u_dut (
        .clk            ( intf.clk            ),
        .rstn           ( intf.rstn           ),
        .in_fifo_wena   ( intf.in_fifo_wena   ),
        .in_fifo_wdata  ( intf.in_fifo_wdata  ),
        .in_fifo_full   ( intf.in_fifo_full   ),
        .out_fifo_wena  ( intf.out_fifo_wena  ),
        .out_fifo_wdata ( intf.out_fifo_wdata ),
        .out_fifo_full  ( intf.out_fifo_full  )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("FIFO_Write_Buffer.vcd");
        $dumpvars(0, FIFO_Write_Buffer_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual FIFOWriteBufferInterface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("FIFOWriteBufferTest");
    end

endmodule : FIFO_Write_Buffer_uvm_tb
`endif // __FIFOWRITEBUFFER_UVM_TB__SV
