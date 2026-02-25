//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the CountLeading IP.
//              Includes all UVM class files in dependency order.
//              The CountLeadingInterface (SystemVerilog interface) is compiled
//              as a separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package CountLeadingHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/CountLeadingConfig.svh"
    `include "hvl/SequenceItems/src/CountLeadingSequenceItem.svh"
    `include "hvl/Sequence/src/CountLeadingSequence.svh"
    `include "hvl/Sequencer/src/CountLeadingSequencer.svh"
    `include "hvl/Monitor/src/CountLeadingMonitor.svh"
    `include "hvl/Driver/src/CountLeadingDriver.svh"
    `include "hvl/Agent/src/CountLeadingAgent.svh"
    `include "hvl/ScoreBoard/src/CountLeadingScoreBoard.svh"
    `include "hvl/Environment/src/CountLeadingEnvironment.svh"
    `include "hvl/Test/src/CountLeadingTest.svh"

endpackage : CountLeadingHDL_pkg
