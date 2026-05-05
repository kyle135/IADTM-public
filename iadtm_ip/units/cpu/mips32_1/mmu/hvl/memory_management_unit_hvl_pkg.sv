
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Package Name:    memory_management_unit_hvl_pkg
// Description:     Single compilation unit for the MIPS32 MMU UVM environment.
//
//   Compile this package (and only this package) after the design HDL and the
//   interface to obtain the complete testbench.  The `include order follows the
//   UVM class hierarchy: shared types first, then drivers/monitors, then agents,
//   then scoreboard/coverage, then env, then tests.
//
//   SystemVerilog compilation order:
//     1. iadtm_ip/units/cpu/mips32_1/coprocessor_0/hdl/tlb.sv
//        (tlb_hdl_pkg — EntryHi/EntryLo types)
//     2. iadtm_ip/.../mmu/hdl/memory_management_unit.sv  (DUT)
//     3. iadtm_ip/.../mmu/hvl/interface/src/memory_management_unit_if.sv
//        (interface — NOT inside a package)
//     4. iadtm_ip/.../mmu/hvl/memory_management_unit_hvl_pkg.sv  (this file)
//     5. iadtm_ip/.../mmu/hvl/memory_management_unit_tb.sv  (top module)
//---------------------------------------------------------------------------------------
package memory_management_unit_hvl_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // ── Shared enumeration types ──────────────────────────────────────────────
    // trans_type used by seq_item, driver, monitor, scoreboard, and coverage.
    typedef enum bit [0:0] {
        MMU_TLB_WRITE = 1'b0,
        MMU_TRANSLATE = 1'b1
    } mmu_trans_type_e;

    // ── Transaction type ──────────────────────────────────────────────────────
    `include "memory_management_unit_seq_item.sv"

    // ── Sequences ─────────────────────────────────────────────────────────────
    `include "memory_management_unit_sequences.sv"

    // ── Agent components ──────────────────────────────────────────────────────
    `include "memory_management_unit_driver.sv"
    `include "memory_management_unit_monitor.sv"
    `include "memory_management_unit_agent.sv"

    // ── Checking and coverage ─────────────────────────────────────────────────
    // memory_management_unit_scoreboard.sv declares `uvm_analysis_imp_decl(_mmu)
    // at package scope — include it before coverage.
    `include "memory_management_unit_scoreboard.sv"
    `include "memory_management_unit_coverage.sv"

    // ── Environment ───────────────────────────────────────────────────────────
    `include "memory_management_unit_env.sv"

    // ── Tests ─────────────────────────────────────────────────────────────────
    `include "memory_management_unit_tests.sv"

endpackage : memory_management_unit_hvl_pkg
