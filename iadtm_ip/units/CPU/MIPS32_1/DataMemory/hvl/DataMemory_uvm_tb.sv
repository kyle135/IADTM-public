`ifndef __DATAMEMORY_UVM_TB__SV
    `define __DATAMEMORY_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the DataMemory IP.
//              Instantiates the DataMemory DUT connected through a
//              DataMemoryInterface. Generates clock/reset and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module DataMemory_uvm_tb;
    import uvm_pkg::*;
    import MIPS32_1_hdl_pkg::*;
    import DataMemoryHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    DataMemoryInterface intf();

    //-------------------------------------------------------------------------
    // Clock Generation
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
    DataMemory #(
        .A ( A ),
        .D ( D )
    ) u_dut (
        // Global Signals
        .clk              ( intf.clk              ),
        .rstn             ( intf.rstn             ),
        // CPU Pipeline Interface
        .MemoryOpCode     ( intf.MemoryOpCode     ),
        .MemoryAddress    ( intf.MemoryAddress    ),
        .MemoryWriteData  ( intf.MemoryWriteData  ),
        .MemoryRegData    ( intf.MemoryRegData    ),
        .MemoryRead       ( intf.MemoryRead       ),
        .MemoryWrite      ( intf.MemoryWrite      ),
        .MemoryReadData   ( intf.MemoryReadData   ),
        .MemoryStall      ( intf.MemoryStall      ),
        .MemoryAlignFault ( intf.MemoryAlignFault ),
        .MemorySCFail     ( intf.MemorySCFail     ),
        // AHB-Lite Memory Interface
        .HSEL             ( intf.HSEL             ),
        .HWRITE           ( intf.HWRITE           ),
        .HTRANS           ( intf.HTRANS           ),
        .HSIZE            ( intf.HSIZE            ),
        .HPROT            ( intf.HPROT            ),
        .HADDR            ( intf.HADDR            ),
        .HWDATA           ( intf.HWDATA           ),
        .HRDATA           ( intf.HRDATA           ),
        .HREADY           ( intf.HREADY           )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("DataMemory.vcd");
        $dumpvars(0, DataMemory_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual DataMemoryInterface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("DataMemoryTest");
    end

endmodule : DataMemory_uvm_tb
`endif // __DATAMEMORY_UVM_TB__SV
