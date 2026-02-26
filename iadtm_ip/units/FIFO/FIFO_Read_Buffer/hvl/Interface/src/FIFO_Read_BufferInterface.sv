//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the FIFO_Read_Buffer DUT. Carries the
//              upstream FIFO write signals, plus the downstream buffered
//              read signals. All signals share a single clock domain.
//-----------------------------------------------------------------------------
interface FIFO_Read_BufferInterface;

    parameter int AXD = 32;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rstn;

    //-------------------------------------------------------------------------
    // Upstream FIFO Write Interface (stimulus ingress)
    //-------------------------------------------------------------------------
    logic             wena;
    logic [AXD-1:0]   wdat;
    logic             full;

    //-------------------------------------------------------------------------
    // Downstream Buffered Read Interface (DUT output)
    //-------------------------------------------------------------------------
    logic             out_fifo_rena;
    logic [AXD-1:0]   out_fifo_rdata;
    logic             out_fifo_empty;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_write(
        input logic             _wena,
        input logic [AXD-1:0]   _wdat
    );
        wena = _wena;
        wdat = _wdat;
    endtask : drive_write

    task drive_read_enable(
        input logic _rena
    );
        out_fifo_rena = _rena;
    endtask : drive_read_enable

    task reset_write_inputs();
        wena = 1'b0;
        wdat = {AXD{1'b0}};
    endtask : reset_write_inputs

    task reset_read_inputs();
        out_fifo_rena = 1'b0;
    endtask : reset_read_inputs

endinterface : FIFO_Read_BufferInterface
