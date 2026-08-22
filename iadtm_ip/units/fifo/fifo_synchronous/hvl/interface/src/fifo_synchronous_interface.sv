//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the SynchronousFIFO DUT. Carries write
//              and read signals in a single clock domain.
//-----------------------------------------------------------------------------
interface synchronous_fifo_interface;

    parameter int AXD = 32;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rst_n;

    //-------------------------------------------------------------------------
    // FIFO Write Interface
    //-------------------------------------------------------------------------
    logic             wena;
    logic [AXD-1:0]   wdat;
    logic             full;

    //-------------------------------------------------------------------------
    // FIFO Read Interface
    //-------------------------------------------------------------------------
    logic             rena;
    logic [AXD-1:0]   rdat;
    logic             empty;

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
        rena = _rena;
    endtask : drive_read_enable

    task reset_write_inputs();
        wena = 1'b0;
        wdat = {AXD{1'b0}};
    endtask : reset_write_inputs

    task reset_read_inputs();
        rena = 1'b0;
    endtask : reset_read_inputs

endinterface : synchronous_fifo_interface
