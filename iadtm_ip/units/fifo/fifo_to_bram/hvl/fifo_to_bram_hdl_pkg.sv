//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM package for the fifo_to_bram testbench. Includes all
//              UVM classes in dependency order.
//-----------------------------------------------------------------------------
`include "uvm_macros.svh"

package fifo_to_bramhdl_pkg;
    import uvm_pkg::*;

    // ── Configuration ───────────────────────────────────────────
    `include "Config/src/fifo_to_bram_config.svh"

    // ── Sequence Items ──────────────────────────────────────────
    `include "SequenceItems/src/fifo_to_bram_write_sequence_item.svh"
    `include "SequenceItems/src/fifo_to_bram_read_sequence_item.svh"

    // ── Sequences ───────────────────────────────────────────────
    `include "Sequence/src/fifo_to_bram_sequence.svh"

    // ── Sequencer ───────────────────────────────────────────────
    `include "Sequencer/src/fifo_to_bram_sequencer.svh"

    // ── Drivers ─────────────────────────────────────────────────
    `include "Driver/src/fifo_to_bram_write_driver.svh"

    // ── Monitors ────────────────────────────────────────────────
    `include "Monitor/src/fifo_to_bram_write_monitor.svh"
    `include "Monitor/src/fifo_to_bram_read_monitor.svh"

    // ── Agents ──────────────────────────────────────────────────
    `include "Agent/src/fifo_to_bram_write_agent.svh"
    `include "Agent/src/fifo_to_bram_read_agent.svh"

    // ── ScoreBoard ──────────────────────────────────────────────
    `include "ScoreBoard/src/fifo_to_bram_score_board.svh"

    // ── Environment ─────────────────────────────────────────────
    `include "Environment/src/fifo_to_bram_environment.svh"

    // ── Test ────────────────────────────────────────────────────
    `include "Test/src/fifo_to_bram_test.svh"

endpackage : fifo_to_bramhdl_pkg
