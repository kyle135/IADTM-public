`ifndef __INSTRUCTION_MEMORY_UVM_TB__SV
    `define __INSTRUCTION_MEMORY_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the instruction_memory IP.
//              Instantiates the instruction_memory DUT connected through an
//              instruction_memory_interface. Generates clock/reset and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module instruction_memory_uvm_tb;
    import uvm_pkg::*;
    import instruction_memory_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    instruction_memory_interface intf();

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
    instruction_memory #(
        .A ( A ),
        .D ( D )
    ) u_dut (
        // Global Signals
        .clk              ( intf.clk              ),
        .rstn             ( intf.rstn             ),
        // Pipeline Control
        .Stall            ( intf.Stall            ),
        .Flush            ( intf.Flush            ),
        .program_counter   ( intf.program_counter   ),
        // AHB-Lite instruction Interface
        .HSEL             ( intf.HSEL             ),
        .HWRITE           ( intf.HWRITE           ),
        .HTRANS           ( intf.HTRANS           ),
        .HSIZE            ( intf.HSIZE            ),
        .HPROT            ( intf.HPROT            ),
        .HADDR            ( intf.HADDR            ),
        .HWDATA           ( intf.HWDATA           ),
        .HRDATA           ( intf.HRDATA           ),
        .HREADY           ( intf.HREADY           ),
        // Pipeline Outputs
        .instructionValid ( intf.instructionValid ),
        .instruction      ( intf.instruction      )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("instruction_memory.vcd");
        $dumpvars(0, instruction_memory_uvm_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual instruction_memory_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("instruction_memory_test");
    end

endmodule : instruction_memory_uvm_tb
`endif // __INSTRUCTION_MEMORY_UVM_TB__SV
