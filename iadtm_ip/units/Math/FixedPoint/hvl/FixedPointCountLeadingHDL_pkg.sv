// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingHDL_pkg                                 ║
// ║ Description : UVM verification-environment package for the                  ║
// ║               FixedPointCountLeading IP. Includes all UVM class files in    ║
// ║               dependency order. The FixedPointCountLeadingInterface         ║
// ║               (SystemVerilog interface) is compiled as a separate source    ║
// ║               file — it cannot live inside a package.                       ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
package FixedPointCountLeadingHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/FixedPointCountLeadingConfig.svh"
    `include "hvl/SequenceItems/src/FixedPointCountLeadingSequenceItem.svh"
    `include "hvl/Sequence/src/FixedPointCountLeadingSequence.svh"
    `include "hvl/Sequencer/src/FixedPointCountLeadingSequencer.svh"
    `include "hvl/Monitor/src/FixedPointCountLeadingMonitor.svh"
    `include "hvl/Driver/src/FixedPointCountLeadingDriver.svh"
    `include "hvl/Agent/src/FixedPointCountLeadingAgent.svh"
    `include "hvl/ScoreBoard/src/FixedPointCountLeadingScoreBoard.svh"
    `include "hvl/Environment/src/FixedPointCountLeadingEnvironment.svh"
    `include "hvl/Test/src/FixedPointCountLeadingTest.svh"

endpackage : FixedPointCountLeadingHDL_pkg
