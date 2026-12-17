// Author: Kyle D. Gilsdorf
// cache_tb_pkg — single compilation unit for the entire UVM environment.
//
// Compile this file (and only this file) after the design package and
// interface to get the complete testbench.  The `include order matches
// the UVM class hierarchy: base types first, then drivers/monitors, then
// agents, then env, then tests.
//
// SystemVerilog compilation order:
//   1. packages/cache_controller_pkg.sv   (design parameters + types)
//   2. hvl/cache_if.sv                    (interface — NOT inside a package)
//   3. hvl/cache_tb_pkg.sv                (this file)
//   4. hdl/cache_controller.sv            (DUT)
//   5. hvl/tb_top.sv                      (top module)

package cache_tb_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import cache_controller_pkg::*;

    // ── Transaction types ─────────────────────────────────────────────────────
    `include "cache_seq_item.sv"
    `include "cache_mem_model.sv"

    // ── Sequences ─────────────────────────────────────────────────────────────
    `include "sequences/cache_base_seq.sv"
    `include "sequences/cache_directed_seqs.sv"
    `include "sequences/cache_random_seq.sv"

    // ── CPU agent components ──────────────────────────────────────────────────
    `include "cpu_driver.sv"
    `include "cpu_monitor.sv"
    `include "cpu_agent.sv"

    // ── Memory agent components ───────────────────────────────────────────────
    `include "mem_responder.sv"
    `include "mem_monitor.sv"
    `include "mem_agent.sv"

    // ── Checking and coverage ─────────────────────────────────────────────────
    // cache_scoreboard.sv declares `uvm_analysis_imp_decl(_cpu) internally,
    // which generates the uvm_analysis_imp_cpu class at package scope.
    `include "cache_scoreboard.sv"
    `include "cache_coverage.sv"

    // ── Environment ───────────────────────────────────────────────────────────
    `include "cache_env.sv"

    // ── Tests ─────────────────────────────────────────────────────────────────
    `include "tests/cache_base_test.sv"
    `include "tests/cache_directed_test.sv"
    `include "tests/cache_random_test.sv"

endpackage : cache_tb_pkg
