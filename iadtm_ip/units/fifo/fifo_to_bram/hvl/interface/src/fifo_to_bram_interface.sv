//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the fifo_to_bram DUT. Carries FIFO read,
//              BRAM write, and control signals in a single clock domain.
//-----------------------------------------------------------------------------
interface fifo_to_bram_interface;

    parameter int A = 32;
    parameter int D = 32;
    parameter int B = D / 8;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rst_n;

    //-------------------------------------------------------------------------
    // Configuration Interface
    //-------------------------------------------------------------------------
    logic             arm;
    logic             done;

    //-------------------------------------------------------------------------
    // FIFO Read Interface (DUT is master — drives rena)
    //-------------------------------------------------------------------------
    logic             fifo_rena;
    logic [D-1:0]     fifo_rdata;
    logic             fifo_empty;

    //-------------------------------------------------------------------------
    // BRAM Interface (DUT is master — drives addr/data/enables)
    //-------------------------------------------------------------------------
    logic [A-1:0]     bram_addr;
    logic [D-1:0]     bram_wdata;
    logic [D-1:0]     bram_rdata;
    logic             bram_ena;
    logic [B-1:0]     bram_wena;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_fifo(
        input logic [D-1:0] _rdata,
        input logic         _empty
    );
        fifo_rdata = _rdata;
        fifo_empty = _empty;
    endtask : drive_fifo

    task drive_arm(
        input logic _arm
    );
        arm = _arm;
    endtask : drive_arm

    task reset_fifo_inputs();
        fifo_rdata = {D{1'b0}};
        fifo_empty = 1'b1;
    endtask : reset_fifo_inputs

    task reset_control_inputs();
        arm        = 1'b0;
        bram_rdata = {D{1'b0}};
    endtask : reset_control_inputs

endinterface : fifo_to_bram_interface
