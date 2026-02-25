//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the Multiply IP.
//              Includes all UVM class files in dependency order.
//              The MultiplyInterface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package MultiplyHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/MultiplyConfig.svh"
    `include "hvl/SequenceItems/src/MultiplySequenceItem.svh"
    `include "hvl/Sequence/src/MultiplySequence.svh"
    `include "hvl/Sequencer/src/MultiplySequencer.svh"
    `include "hvl/Monitor/src/MultiplyMonitor.svh"
    `include "hvl/Driver/src/MultiplyDriver.svh"
    `include "hvl/Agent/src/MultiplyAgent.svh"
    `include "hvl/ScoreBoard/src/MultiplyScoreBoard.svh"
    `include "hvl/Environment/src/MultiplyEnvironment.svh"
    `include "hvl/Test/src/MultiplyTest.svh"

endpackage : MultiplyHDL_pkg
