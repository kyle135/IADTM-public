// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractHDL_pkg                                  ║
// ║ Description : UVM verification-environment package for the                  ║
// ║               FixedPointAddSubtract IP. Includes all UVM class files in     ║
// ║               dependency order. The FixedPointAddSubtractInterface          ║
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
package FixedPointAddSubtractHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/FixedPointAddSubtractConfig.svh"
    `include "hvl/SequenceItems/src/FixedPointAddSubtractSequenceItem.svh"
    `include "hvl/Sequence/src/FixedPointAddSubtractSequence.svh"
    `include "hvl/Sequencer/src/FixedPointAddSubtractSequencer.svh"
    `include "hvl/Monitor/src/FixedPointAddSubtractMonitor.svh"
    `include "hvl/Driver/src/FixedPointAddSubtractDriver.svh"
    `include "hvl/Agent/src/FixedPointAddSubtractAgent.svh"
    `include "hvl/ScoreBoard/src/FixedPointAddSubtractScoreBoard.svh"
    `include "hvl/Environment/src/FixedPointAddSubtractEnvironment.svh"
    `include "hvl/Test/src/FixedPointAddSubtractTest.svh"

endpackage : FixedPointAddSubtractHDL_pkg
