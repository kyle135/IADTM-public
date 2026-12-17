//---------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_tb.sv
// Description:  Testbench top for coprocessor_0 UVM verification.
//---------------------------------------------------------------------------
`timescale 1ns / 1ns
module coprocessor_0_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D = 32,
    // CP0 cp0_addr width — 8-bit {rd, sel} composite per MIPS32r2.
    parameter integer O = 8,
    parameter integer N = 16
);
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import coprocessor_0_hdl_pkg::*;
    import coprocessor_0_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit i_clk = 1'b1;

    //-------------------------------------------------------------------------
    // UVM TestBench Components
    //-------------------------------------------------------------------------
    coprocessor_0_config    cp0_cfg;
    coprocessor_0_interface #(
        .D(D),
        .O(O)
    ) cp0_intf(.i_clk(i_clk));

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    coprocessor_0
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .D              ( D  ),                     // Data width in bits
        .O              ( O  ),                     // Address width in bits
        .N              ( N  ))                     // Number of registers
    u_dut
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .i_clk            ( cp0_intf.i_clk         ),   // [I][1]
        .i_rst_n           ( cp0_intf.i_rst_n        ),   // [I][1]
        //-----------------------------------------//----------------------------
        // Control / Data Inputs                   //
        //-----------------------------------------//----------------------------
        .cp0_en         ( cp0_intf.cp0_en      ),   // [I][1]
        .cp0_we         ( cp0_intf.cp0_we      ),   // [I][1]
        .cp0_addr       ( cp0_intf.cp0_addr    ),   // [I][O]
        .cp0_raddr      ( cp0_intf.cp0_addr    ),   // [I][O]
        .cp0_wdata      ( cp0_intf.cp0_wdata   ),   // [I][D]
        //-----------------------------------------//----------------------------
        // Data Outputs                            //
        //-----------------------------------------//----------------------------
        .cp0_rdata      ( cp0_intf.cp0_rdata   ),   // [O][D]
        .cp0_ready      ( cp0_intf.cp0_ready   ),   // [O][1]
        .cp0_usable     ( cp0_intf.cp0_usable  ),   // [O][1]
        //-----------------------------------------//----------------------------
        // TLB Interface                           //
        //-----------------------------------------//----------------------------
        .cp0_tlbop      ( cp0_intf.cp0_tlbop   ),   // [I][3]
        .perf_event(8'h00), .hw_irq         ( 6'b000000            ),   // [I][6]
        .interrupt_pending(                    ),   // [O][1]
        .exception_req  ( 1'b0                 ),   // [I][1]
        .exc_code       ( 5'd0                 ),   // [I][5]
        .exc_ce         ( 2'd0                 ),   // [I][2]
        .exc_epc        ( 32'd0                ),   // [I][D]
        .exc_bd         ( 1'b0                 ),   // [I][1]
        .exc_bad_vaddr_we(1'b0                 ),   // [I][1]
        .exc_bad_vaddr  ( 32'd0                ),   // [I][D]
        .exc_tlb_refill ( 1'b0                 ),   // [I][1]
        .exc_nmi        ( 1'b0                 ),   // [I][1]
        .exc_soft_reset ( 1'b0                 ),   // [I][1]
        .eret_req       ( 1'b0                 ),   // [I][1]
        .exc_ejtag(1'b0), .exc_ejtag_cause(6'd0), .deret_req(1'b0), .o_debug_dm(), .o_debug_sst(), .o_debug_lsnm(), .i_probtrap(1'b0),
        .exception_vector(                     ),   // [O][D]
        .exception_taken(                      ),   // [O][1]
        .tlb_read_entry_hi(32'd0               ),   // [I][32]
        .tlb_read_entry_lo0(32'd0              ),   // [I][32]
        .tlb_read_entry_lo1(32'd0              ),   // [I][32]
        .tlb_read_page_mask(32'd0              ),   // [I][32]
        .tlb_probe_hit  ( 1'b0                 ),   // [I][1]
        .tlb_probe_index( 5'd0                 ),   // [I][5]
        .tlb_we         ( cp0_intf.tlb_we      ),   // [O][1]
        .tlb_index      ( cp0_intf.tlb_index   ),   // [O][5]
        .tlb_entry_hi   ( cp0_intf.tlb_entry_hi),   // [O][32]
        .tlb_entry_lo0  ( cp0_intf.tlb_entry_lo),   // [O][32] EntryLo0
        .tlb_entry_lo1  (                      ),   // [O][32] Unused (MMU input)
        .tlb_page_mask  (                      ),   // [O][32] Unused (MMU input)
        .tlb_asid       ( cp0_intf.tlb_asid    ),   // [O][8]
        .o_status_erl   (                      ),   // [O][1] Unused (MMU input)
        .o_kseg0_cacheable (                   ),   // [O][1] Unused (MMU input)
        .o_user_mode    (                      ),   // [O][1] Unused (core decode)
        .o_status_cu    (                      ),   // [O][2] Unused (core decode)
        .ll_paddr       ( 32'h0000_0000        ),   // [I][32] LLAddr source (FEAT-051 step 5)
        .watch_hit      ( 3'b000               ),   // [I][3] No watch matches here
        .watch_defer    ( 1'b0                 ));  // [I][1]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns i_clk <= ~i_clk;
    initial begin
        cp0_intf.i_rst_n = 1'b0;
        repeat(5) @(posedge i_clk);
        // Release on a negedge: releasing on the posedge raced the DUT's flop,
        // so whether Random decremented on that edge was undefined.
        @(negedge i_clk);
        cp0_intf.i_rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("coprocessor_0.vcd");
        $dumpvars(0, coprocessor_0_tb);
        $dumpon;
        i_clk    = 1'b1;
        cp0_cfg = new("cp0_cfg");
        uvm_config_db#(virtual coprocessor_0_interface)::set(uvm_root::get(), "*", "cp0_intf", cp0_intf);
        uvm_config_db#(coprocessor_0_config)::set(uvm_root::get(), "*", "cp0_cfg", cp0_cfg);
        run_test("coprocessor_0_test");

        #100ns;
        $finish();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[coprocessor_0_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[coprocessor_0_tb] SIMULATION PASS");
        else
            $display("[coprocessor_0_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : coprocessor_0_tb
