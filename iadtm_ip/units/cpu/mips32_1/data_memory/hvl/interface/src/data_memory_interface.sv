//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the data_memory DUT. Carries the CPU
//              pipeline-side signals and AHB-Lite bus signals.
//-----------------------------------------------------------------------------
interface data_memory_interface;

    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             i_clk;
    logic             i_rst_n;

    //-------------------------------------------------------------------------
    // CPU Pipeline Interface
    //-------------------------------------------------------------------------
    logic [  5:0]     memory_op_code;
    logic [A-1:0]     memory_address;
    logic [D-1:0]     memory_write_data;
    logic [D-1:0]     memory_reg_data;
    logic             memory_read;
    logic             memory_write;
    logic [D-1:0]     memory_read_data;
    logic             memory_stall;
    logic             memory_align_fault;
    logic             memory_sc_fail;

    //-------------------------------------------------------------------------
    // AHB-Lite Memory Interface
    //-------------------------------------------------------------------------
    logic             HSEL;
    logic             HWRITE;
    logic [  1:0]     HTRANS;
    logic [  2:0]     HSIZE;
    logic [  3:0]     HPROT;
    logic [A-1:0]     HADDR;
    logic [D-1:0]     HWDATA;
    logic [D-1:0]     HRDATA;
    logic             HREADY;

    //-------------------------------------------------------------------------
    // Interface Tasks — CPU-side stimulus
    //-------------------------------------------------------------------------
    task drive_cpu_request(
        input logic [  5:0] _opcode,
        input logic [A-1:0] _addr,
        input logic [D-1:0] _wdata,
        input logic [D-1:0] _regdata,
        input logic         _read,
        input logic         _write
    );
        memory_op_code    = _opcode;
        memory_address   = _addr;
        memory_write_data = _wdata;
        memory_reg_data   = _regdata;
        memory_read      = _read;
        memory_write     = _write;
    endtask : drive_cpu_request

    task reset_cpu_inputs();
        memory_op_code    = 6'b0;
        memory_address   = {A{1'b0}};
        memory_write_data = {D{1'b0}};
        memory_reg_data   = {D{1'b0}};
        memory_read      = 1'b0;
        memory_write     = 1'b0;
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

endinterface : data_memory_interface
