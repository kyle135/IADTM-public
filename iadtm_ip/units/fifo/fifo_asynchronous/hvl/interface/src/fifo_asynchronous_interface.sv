//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the AsynchronousFIFO DUT. Carries all
//              write-domain and read-domain signals including clocks and
//              resets. Provides convenience tasks for driving stimulus.
//-----------------------------------------------------------------------------
interface fifo_asynchronous_interface;

    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Clocks and Resets (driven from TB top)
    //-------------------------------------------------------------------------
    logic         wclk;
    logic         rclk;
    logic         wrst_n;
    logic         rrst_n;

    //-------------------------------------------------------------------------
    // Write Interface
    //-------------------------------------------------------------------------
    logic         wena;
    logic [D-1:0] wdat;
    logic         full;

    //-------------------------------------------------------------------------
    // Read Interface
    //-------------------------------------------------------------------------
    logic         rena;
    logic [D-1:0] rdat;
    logic         empty;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_write(
        input logic         _wena,
        input logic [D-1:0] _wdat
    );
        wena = _wena;
        wdat = _wdat;
    endtask : drive_write

    task drive_read(
        input logic _rena
    );
        rena = _rena;
    endtask : drive_read

    task reset_write_inputs();
        wena = 1'b0;
        wdat = {32{1'b0}}; // QuestaSim: repetition multiplier must be constant
    endtask : reset_write_inputs

    task reset_read_inputs();
        rena = 1'b0;
    endtask : reset_read_inputs

endinterface : fifo_asynchronous_interface
