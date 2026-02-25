//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the Divide IP.
//              Includes all UVM class files in dependency order.
//              The DivideInterface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package DivideHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/DivideConfig.svh"
    `include "hvl/SequenceItems/src/DivideSequenceItem.svh"
    `include "hvl/Sequence/src/DivideSequence.svh"
    `include "hvl/Sequencer/src/DivideSequencer.svh"
    `include "hvl/Monitor/src/DivideMonitor.svh"
    `include "hvl/Driver/src/DivideDriver.svh"
    `include "hvl/Agent/src/DivideAgent.svh"
    `include "hvl/ScoreBoard/src/DivideScoreBoard.svh"
    `include "hvl/Environment/src/DivideEnvironment.svh"
    `include "hvl/Test/src/DivideTest.svh"

endpackage : DivideHDL_pkg
