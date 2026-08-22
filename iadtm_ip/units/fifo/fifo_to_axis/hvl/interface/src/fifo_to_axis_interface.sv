//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the fifo_to_axis DUT. Carries write-domain
//              FIFO signals and the AXI-Stream output signals. The FIFO read
//              domain and AXI-Stream share the same clock (clk/rst_n).
//-----------------------------------------------------------------------------
interface fifo_to_axis_interface;

    parameter int AXD = 32;

    //-------------------------------------------------------------------------
    // Write Domain (FIFO ingress)
    //-------------------------------------------------------------------------
    logic             wclk;
    logic             wrst_n;
    logic             wena;
    logic [AXD-1:0]   wdat;
    logic             full;

    //-------------------------------------------------------------------------
    // Read / AXI-Stream Domain
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rst_n;
    logic             axis_tready;
    logic             axis_tvalid;
    logic [AXD-1:0]   axis_tdata;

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

    task drive_axis_tready(
        input logic _tready
    );
        axis_tready = _tready;
    endtask : drive_axis_tready

    task reset_write_inputs();
        wena = 1'b0;
        wdat = {AXD{1'b0}};
    endtask : reset_write_inputs

    task reset_read_inputs();
        axis_tready = 1'b0;
    endtask : reset_read_inputs

endinterface : fifo_to_axis_interface
