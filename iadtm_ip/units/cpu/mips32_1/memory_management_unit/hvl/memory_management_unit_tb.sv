
//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     memory_management_unit_tb
// Description:     SystemVerilog top module for the MIPS32 MMU UVM testbench.
//
//   This is the only non-package SystemVerilog file in the testbench.  Its jobs:
//     1. Generate the clock (100 MHz, 10 ns period).
//     2. Instantiate the DUT (memory_management_unit) and the interface.
//     3. Connect DUT ports to the interface via the dut_mp modport.
//     4. Push the virtual interface handle into uvm_config_db.
//     5. Call run_test() to hand control to the UVM factory.
//
//   The test class to run is selected at simulation time via:
//     +UVM_TESTNAME=mmu_tlb_load_test
//     +UVM_TESTNAME=mmu_kseg_test
//     +UVM_TESTNAME=mmu_tlb_miss_test
//     +UVM_TESTNAME=mmu_tlb_invalid_test
//     +UVM_TESTNAME=mmu_tlb_modified_test
//     +UVM_TESTNAME=mmu_random_test
//---------------------------------------------------------------------------------------

`timescale 1ns/1ps

import uvm_pkg::*;
`include "uvm_macros.svh"

import memory_management_unit_hvl_pkg::*;

module memory_management_unit_tb;

    // ── Clock generation ──────────────────────────────────────────────────────
    logic i_clk  = 1'b0;
    always #5 i_clk = ~i_clk;   // 100 MHz, 10 ns period

    // ── Interface instance ────────────────────────────────────────────────────
    // i_rst_n lives inside the interface (driven via driver_cb by mmu_*_test's
    // reset_phase). See interface header for rationale.
    memory_management_unit_if #(.A(32)) dut_if (.i_clk(i_clk));

    // ── DUT ───────────────────────────────────────────────────────────────────
    memory_management_unit #(
        .A (32),
        .N (16)
    ) u_dut (
        .i_clk              ( i_clk                     ),
        .i_rst_n            ( dut_if.i_rst_n            ),
        .vaddr              ( dut_if.vaddr              ),
        .vaddr_valid        ( dut_if.vaddr_valid        ),
        .is_store           ( dut_if.is_store           ),
        .i_erl              ( 1'b0                      ), // TLB path only; ERL is checked in mips32_1_exception_tb
        .i_kseg0_cacheable  ( 1'b1                      ), // Config.K0 = 3 (reset)
        .i_user             ( 1'b0                      ), // Kernel mode; user-mode address errors: mips32_1_exception_tb
        .asid               ( dut_if.asid               ),
        .i_asid_we          ( 1'b0                      ),   // read with ASID_PIPE only
        .i_asid_d           ( 8'd0                      ),
        .i_esp              ( 1'b0                      ), // SMALL_PAGES = 0; 1 KB pages: mips32_1_tlb_tb
        .paddr              ( dut_if.paddr              ),
        .paddr_valid        ( dut_if.paddr_valid        ),
        .paddr_cacheable    ( dut_if.paddr_cacheable    ),
        .addr_error         (                           ), // Unused: always 0 in kernel mode
        .tlb_miss           ( dut_if.tlb_miss           ),
        .tlb_invalid        ( dut_if.tlb_invalid        ),
        .tlb_modified       ( dut_if.tlb_modified       ),
        .tlb_re             ( dut_if.tlb_re             ),
        .tlb_probe          ( dut_if.tlb_probe          ),
        .tlb_read_entry_hi  ( dut_if.tlb_read_entry_hi  ),
        .tlb_read_entry_lo0 ( dut_if.tlb_read_entry_lo0 ),
        .tlb_read_entry_lo1 ( dut_if.tlb_read_entry_lo1 ),
        .tlb_read_page_mask ( dut_if.tlb_read_page_mask ),
        .tlb_probe_hit      ( dut_if.tlb_probe_hit      ),
        .tlb_probe_index    ( dut_if.tlb_probe_index    ),
        .o_tlb_wdup         ( dut_if.tlb_wdup           ),
        .tlb_we             ( dut_if.tlb_we             ),
        .tlb_index          ( dut_if.tlb_index          ),
        .tlb_entry_hi       ( dut_if.tlb_entry_hi       ),
        .tlb_entry_lo0      ( dut_if.tlb_entry_lo0      ),
        .tlb_entry_lo1      ( dut_if.tlb_entry_lo1      ),
        .tlb_page_mask      ( dut_if.tlb_page_mask      )
    );


    // ── Push the virtual interface into config_db ─────────────────────────────
    // Every UVM component fetches it with:
    //   uvm_config_db #(virtual memory_management_unit_if)::get(this, "", "vif", vif)
    initial begin
        uvm_config_db #(virtual memory_management_unit_if)
            ::set(null, "uvm_test_top", "vif", dut_if);
        uvm_config_db #(virtual memory_management_unit_if)
            ::set(null, "uvm_test_top.*", "vif", dut_if);
        if ($test$plusargs("UVM_TESTNAME"))
            run_test();
        else
            run_test("mmu_all_test");
    end

    // ── Simulation timeout guard ──────────────────────────────────────────────
    initial begin
        #500_000;
        `uvm_fatal("TIMEOUT",
            "memory_management_unit_tb: simulation exceeded 500 us — possible hang")
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[memory_management_unit_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[memory_management_unit_tb] SIMULATION PASS");
        else
            $display("[memory_management_unit_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : memory_management_unit_tb
