//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the instruction_memory DUT. Carries the
//              CPU pipeline control signals and AHB-Lite bus signals.
//-----------------------------------------------------------------------------
interface instruction_memory_interface;

    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             i_clk;
    logic             i_rst_n;

    //-------------------------------------------------------------------------
    // CPU Pipeline Control
    //-------------------------------------------------------------------------
    logic             Stall;
    logic             Flush;
    logic [A-1:0]     program_counter;

    //-------------------------------------------------------------------------
    // AHB-Lite instruction Interface (DUT outputs)
    //-------------------------------------------------------------------------
    logic             HSEL;
    logic             HWRITE;
    logic [  1:0]     HTRANS;
    logic [  2:0]     HSIZE;
    logic [  3:0]     HPROT;
    logic [A-1:0]     HADDR;
    logic [D-1:0]     HWDATA;

    //-------------------------------------------------------------------------
    // AHB-Lite instruction Interface (Slave inputs)
    //-------------------------------------------------------------------------
    logic [D-1:0]     HRDATA;
    logic             HREADY;

    //-------------------------------------------------------------------------
    // Pipeline Outputs (DUT outputs)
    //-------------------------------------------------------------------------
    logic             instructionValid;
    logic [D-1:0]     instruction;

    //-------------------------------------------------------------------------
    // Interface Tasks — CPU pipeline stimulus
    //-------------------------------------------------------------------------
    task drive_cpu_request(
        input logic [A-1:0] _pc,
        input logic         _stall,
        input logic         _flush
    );
        program_counter = _pc;
        Stall          = _stall;
        Flush          = _flush;
    endtask : drive_cpu_request

    task reset_cpu_inputs();
        program_counter = {A{1'b0}};
        Stall          = 1'b0;
        Flush          = 1'b0;
    endtask : reset_cpu_inputs

    //-------------------------------------------------------------------------
    // Interface Tasks — AHB-Lite slave-side response
    //-------------------------------------------------------------------------
    task drive_ahb_response(
        input logic [D-1:0] _hrdata,
        input logic         _hready
    );
        HRDATA = _hrdata;
        HREADY = _hready;
    endtask : drive_ahb_response

    task reset_ahb_inputs();
        HRDATA = {D{1'b0}};
        HREADY = 1'b1;
    endtask : reset_ahb_inputs

endinterface : instruction_memory_interface
