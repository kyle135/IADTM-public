`ifndef __INSTRUCTION_MEMORY_UVM_TB__SV
    `define __INSTRUCTION_MEMORY_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Description: UVM top-level testbench for the instruction_memory IP.
//              Instantiates the instruction_memory DUT connected through an
//              instruction_memory_interface. Generates clock/reset and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module instruction_memory_tb;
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
    initial intf.i_clk = 1'b0;
    always #5 intf.i_clk = ~intf.i_clk;      // 100 MHz (10 ns period)

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        intf.i_rst_n = 1'b0;
        repeat (10) @(posedge intf.i_clk);
        intf.i_rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    instruction_memory #(
        .A ( A ),
        .D ( D )
    ) u_dut (
        // Global Signals
        .i_clk              ( intf.i_clk              ),
        .i_rst_n             ( intf.i_rst_n             ),
        // Pipeline Control
        .Stall            ( intf.Stall            ),
        .Flush            ( intf.Flush            ),
        .Invalidate       ( 1'b0                  ),
        .Redirect         ( 1'b0                  ),
        .Defer            ( 1'b0                  ),
        .program_counter_cacheable ( 1'b0         ), .program_counter_once(1'b0),
        .program_counter   ( intf.program_counter   ),
        .program_counter_buffer ( intf.program_counter[4] ),
        // AHB-Lite instruction Interface
        .HSEL             ( intf.HSEL             ),
        .HWRITE           ( intf.HWRITE           ),
        .HTRANS           ( intf.HTRANS           ),
        .HSIZE            ( intf.HSIZE            ),
        .HPROT            ( intf.HPROT            ),
        .HADDR            ( intf.HADDR            ),
        .HWDATA           ( intf.HWDATA           ),
        .HRDATA           ( intf.HRDATA           ),
        .HREADY           ( intf.HREADY           ), .HRESP(1'b0),
        // Pipeline Outputs
        .instructionValid ( intf.instructionValid ),
        .instruction      ( intf.instruction      ),
        .pc_hold          (                       ),
        .o_line_req       (                       ),
        .o_line_addr      (                       ),
        .o_line_cacheable (                       ),
        .i_line_hit       ( 1'b0                  ),
        .i_line_data      ( '0                    )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("instruction_memory.vcd");
        $dumpvars(0, instruction_memory_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual instruction_memory_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("instruction_memory_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[instruction_memory_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[instruction_memory_tb] SIMULATION PASS");
        else
            $display("[instruction_memory_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : instruction_memory_tb
`endif // __INSTRUCTION_MEMORY_UVM_TB__SV
