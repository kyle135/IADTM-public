//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the FIFO_Write_Buffer DUT. Carries
//              upstream write signals and downstream write signals through
//              a single clock domain.
//-----------------------------------------------------------------------------
interface FIFOWriteBufferInterface;

    parameter int AXD = 64;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rstn;

    //-------------------------------------------------------------------------
    // Input (Upstream) Write Interface
    //-------------------------------------------------------------------------
    logic             in_fifo_wena;
    logic [AXD-1:0]   in_fifo_wdata;
    logic             in_fifo_full;

    //-------------------------------------------------------------------------
    // Output (Downstream) Write Interface
    //-------------------------------------------------------------------------
    logic             out_fifo_wena;
    logic [AXD-1:0]   out_fifo_wdata;
    logic             out_fifo_full;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_upstream_write(
        input logic             _wena,
        input logic [AXD-1:0]   _wdata
    );
        in_fifo_wena  = _wena;
        in_fifo_wdata = _wdata;
    endtask : drive_upstream_write

    task drive_downstream_full(
        input logic _full
    );
        out_fifo_full = _full;
    endtask : drive_downstream_full

    task reset_upstream_inputs();
        in_fifo_wena  = 1'b0;
        in_fifo_wdata = {AXD{1'b0}};
    endtask : reset_upstream_inputs

    task reset_downstream_inputs();
        out_fifo_full = 1'b0;
    endtask : reset_downstream_inputs

endinterface : FIFOWriteBufferInterface
