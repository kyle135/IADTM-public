//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the adder IP.
//              Includes all UVM class files in dependency order.
//              The AddInterface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package AddHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/AddConfig.svh"
    `include "hvl/SequenceItems/src/AddSequenceItem.svh"
    `include "hvl/Sequence/src/AddSequence.svh"
    `include "hvl/Sequencer/src/AddSequencer.svh"
    `include "hvl/Monitor/src/AddMonitor.svh"
    `include "hvl/Driver/src/AddDriver.svh"
    `include "hvl/Agent/src/AddAgent.svh"
    `include "hvl/ScoreBoard/src/AddScoreBoard.svh"
    `include "hvl/Environment/src/AddEnvironment.svh"
    `include "hvl/Test/src/AddTest.svh"

endpackage : AddHDL_pkg
