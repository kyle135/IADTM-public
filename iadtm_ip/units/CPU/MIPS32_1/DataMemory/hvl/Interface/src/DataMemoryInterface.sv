//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the DataMemory DUT. Carries the CPU
//              pipeline-side signals and AHB-Lite bus signals.
//-----------------------------------------------------------------------------
interface DataMemoryInterface;

    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    logic             clk;
    logic             rstn;

    //-------------------------------------------------------------------------
    // CPU Pipeline Interface
    //-------------------------------------------------------------------------
    logic [  5:0]     MemoryOpCode;
    logic [A-1:0]     MemoryAddress;
    logic [D-1:0]     MemoryWriteData;
    logic [D-1:0]     MemoryRegData;
    logic             MemoryRead;
    logic             MemoryWrite;
    logic [D-1:0]     MemoryReadData;
    logic             MemoryStall;
    logic             MemoryAlignFault;
    logic             MemorySCFail;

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
        MemoryOpCode    = _opcode;
        MemoryAddress   = _addr;
        MemoryWriteData = _wdata;
        MemoryRegData   = _regdata;
        MemoryRead      = _read;
        MemoryWrite     = _write;
    endtask : drive_cpu_request

    task reset_cpu_inputs();
        MemoryOpCode    = 6'b0;
        MemoryAddress   = {A{1'b0}};
        MemoryWriteData = {D{1'b0}};
        MemoryRegData   = {D{1'b0}};
        MemoryRead      = 1'b0;
        MemoryWrite     = 1'b0;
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

endinterface : DataMemoryInterface
