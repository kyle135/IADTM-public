//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the SynchronousFIFO.
//              Includes all UVM class files in dependency order.
//              The SynchronousFIFOInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package SynchronousFIFOHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/SynchronousFIFOConfig.svh"
    `include "hvl/SequenceItems/src/SynchronousFIFOWriteSequenceItem.svh"
    `include "hvl/SequenceItems/src/SynchronousFIFOReadSequenceItem.svh"
    `include "hvl/Sequence/src/SynchronousFIFOSequence.svh"
    `include "hvl/Sequencer/src/SynchronousFIFOSequencer.svh"
    `include "hvl/Monitor/src/SynchronousFIFOWriteMonitor.svh"
    `include "hvl/Monitor/src/SynchronousFIFOReadMonitor.svh"
    `include "hvl/Driver/src/SynchronousFIFOWriteDriver.svh"
    `include "hvl/Driver/src/SynchronousFIFOReadDriver.svh"
    `include "hvl/Agent/src/SynchronousFIFOWriteAgent.svh"
    `include "hvl/Agent/src/SynchronousFIFOReadAgent.svh"
    `include "hvl/ScoreBoard/src/SynchronousFIFOScoreBoard.svh"
    `include "hvl/Environment/src/SynchronousFIFOEnvironment.svh"
    `include "hvl/Test/src/SynchronousFIFOTest.svh"

endpackage : SynchronousFIFOHDL_pkg
