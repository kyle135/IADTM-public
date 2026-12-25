`ifndef __DATAMEMORY_UVM_TB__SV
    `define __DATAMEMORY_UVM_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Description: UVM top-level testbench for the data_memory IP.
//              Instantiates the data_memory DUT connected through a
//              data_memory_interface. Generates clock/reset and launches
//              the UVM test.
//-----------------------------------------------------------------------------
module data_memory_tb;
    import uvm_pkg::*;
    import mips32_1_hdl_pkg::*;
    import data_memory_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int A = 32;
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    data_memory_interface intf();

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
    data_memory #(
        .A ( A ),
        .D ( D )
    ) u_dut (
        // Global Signals
        .i_clk              ( intf.i_clk              ),
        .i_rst_n             ( intf.i_rst_n             ),
        .ll_invalidate      ( 1'b0                    ),
        // CPU Pipeline Interface
        .memory_op_code     ( intf.memory_op_code     ),
        .memory_op_class    ( 3'b000                  ), // (ADDRESS_PIPE only)
        .memory_address    ( intf.memory_address    ),
        .memory_cacheable  ( 1'b0                   ),
        .memory_write_data  ( intf.memory_write_data  ),
        .memory_reg_data    ( intf.memory_reg_data    ),
        .memory_read       ( intf.memory_read       ),
        .memory_write      ( intf.memory_write      ),
        .memory_read_data   ( intf.memory_read_data   ),
        .memory_stall      ( intf.memory_stall      ),
        .memory_align_fault ( intf.memory_align_fault ),
        .memory_sc_fail     ( intf.memory_sc_fail     ),
        // AHB-Lite Memory Interface
        .HSEL             ( intf.HSEL             ),
        .HWRITE           ( intf.HWRITE           ),
        .HTRANS           ( intf.HTRANS           ),
        .HSIZE            ( intf.HSIZE            ),
        .HPROT            ( intf.HPROT            ),
        .HADDR            ( intf.HADDR            ),
        .HWDATA           ( intf.HWDATA           ),
        .HRDATA           ( intf.HRDATA           ),
        .HREADY           ( intf.HREADY           ), .HRESP(1'b0)
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("data_memory.vcd");
        $dumpvars(0, data_memory_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual data_memory_interface)::set(
            uvm_root::get(), "*", "intf", intf);

        run_test("data_memory_test");
    end

    //-------------------------------------------------------------------------
    // Simulation timeout watchdog
    // The directed_seq.start() inside data_memory_test currently hangs the
    // simulation indefinitely — the AHB/CPU driver pair doesn't ever reach
    // an item_done, leaving the sweep stuck at the 300 s wall-clock limit.
    // A 100 µs watchdog forces a UVM_FATAL so the sweep records FAIL fast
    // and a useful diagnostic instead of timing out silently.
    //-------------------------------------------------------------------------
    bit watchdog_tripped = 1'b0;
    initial begin
        #100_000;
        watchdog_tripped = 1'b1;
        $display("[data_memory_tb] WATCHDOG: simulation exceeded 100 us at $time=%0t — hang in directed_seq/driver",
                 $time);
        $finish;
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[data_memory_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (watchdog_tripped) begin
            $display("[data_memory_tb] SIMULATION FAIL — watchdog tripped (hang)");
            // Force non-zero exit. $fatal triggers VCS's error escalation
            // which the simv process surfaces as a non-zero exit code.
            $fatal(1, "data_memory_tb hang watchdog");
        end
        else if (n_err + n_fat == 0) begin
            $display("[data_memory_tb] SIMULATION PASS");
        end
        else begin
            $display("[data_memory_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
            $fatal(1, "data_memory_tb UVM errors");
        end
    end : UVM_FINAL_REPORT

endmodule : data_memory_tb
`endif // __DATAMEMORY_UVM_TB__SV
