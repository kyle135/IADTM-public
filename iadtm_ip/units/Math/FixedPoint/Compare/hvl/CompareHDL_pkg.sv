//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the Compare IP.
//              Includes all UVM class files in dependency order.
//              The CompareInterface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package CompareHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/CompareConfig.svh"
    `include "hvl/SequenceItems/src/CompareSequenceItem.svh"
    `include "hvl/Sequence/src/CompareSequence.svh"
    `include "hvl/Sequencer/src/CompareSequencer.svh"
    `include "hvl/Monitor/src/CompareMonitor.svh"
    `include "hvl/Driver/src/CompareDriver.svh"
    `include "hvl/Agent/src/CompareAgent.svh"
    `include "hvl/ScoreBoard/src/CompareScoreBoard.svh"
    `include "hvl/Environment/src/CompareEnvironment.svh"
    `include "hvl/Test/src/CompareTest.svh"

endpackage : CompareHDL_pkg
