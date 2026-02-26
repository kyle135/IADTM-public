//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM package for the FIFO_To_BRAM testbench. Includes all
//              UVM classes in dependency order.
//-----------------------------------------------------------------------------
`include "uvm_macros.svh"

package FIFOToBRAMHDL_pkg;
    import uvm_pkg::*;

    // ── Configuration ───────────────────────────────────────────
    `include "Config/src/FIFOToBRAMConfig.svh"

    // ── Sequence Items ──────────────────────────────────────────
    `include "SequenceItems/src/FIFOToBRAMWriteSequenceItem.svh"
    `include "SequenceItems/src/FIFOToBRAMReadSequenceItem.svh"

    // ── Sequences ───────────────────────────────────────────────
    `include "Sequence/src/FIFOToBRAMSequence.svh"

    // ── Sequencer ───────────────────────────────────────────────
    `include "Sequencer/src/FIFOToBRAMSequencer.svh"

    // ── Drivers ─────────────────────────────────────────────────
    `include "Driver/src/FIFOToBRAMWriteDriver.svh"

    // ── Monitors ────────────────────────────────────────────────
    `include "Monitor/src/FIFOToBRAMWriteMonitor.svh"
    `include "Monitor/src/FIFOToBRAMReadMonitor.svh"

    // ── Agents ──────────────────────────────────────────────────
    `include "Agent/src/FIFOToBRAMWriteAgent.svh"
    `include "Agent/src/FIFOToBRAMReadAgent.svh"

    // ── ScoreBoard ──────────────────────────────────────────────
    `include "ScoreBoard/src/FIFOToBRAMScoreBoard.svh"

    // ── Environment ─────────────────────────────────────────────
    `include "Environment/src/FIFOToBRAMEnvironment.svh"

    // ── Test ────────────────────────────────────────────────────
    `include "Test/src/FIFOToBRAMTest.svh"

endpackage : FIFOToBRAMHDL_pkg
