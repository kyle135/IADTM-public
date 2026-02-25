// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateHDL_pkg                                            ║
// ║ Description : UVM verification-environment package for the ShiftRotate IP.  ║
// ║               Includes all UVM class files in dependency order.             ║
// ║               The ShiftRotateInterface (SystemVerilog interface) is compiled ║
// ║               as a separate source file — it cannot live inside a package.  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
package ShiftRotateHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/ShiftRotateConfig.svh"
    `include "hvl/SequenceItems/src/ShiftRotateSequenceItem.svh"
    `include "hvl/Sequence/src/ShiftRotateSequence.svh"
    `include "hvl/Sequencer/src/ShiftRotateSequencer.svh"
    `include "hvl/Monitor/src/ShiftRotateMonitor.svh"
    `include "hvl/Driver/src/ShiftRotateDriver.svh"
    `include "hvl/Agent/src/ShiftRotateAgent.svh"
    `include "hvl/ScoreBoard/src/ShiftRotateScoreBoard.svh"
    `include "hvl/Environment/src/ShiftRotateEnvironment.svh"
    `include "hvl/Test/src/ShiftRotateTest.svh"

endpackage : ShiftRotateHDL_pkg
