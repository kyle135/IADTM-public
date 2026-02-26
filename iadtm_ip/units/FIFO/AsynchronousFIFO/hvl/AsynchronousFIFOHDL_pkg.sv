//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the AsynchronousFIFO.
//              Includes all UVM class files in dependency order.
//              The AsynchronousFIFOInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package AsynchronousFIFOHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/AsynchronousFIFOConfig.svh"
    `include "hvl/SequenceItems/src/AsynchronousFIFOWriteSequenceItem.svh"
    `include "hvl/SequenceItems/src/AsynchronousFIFOReadSequenceItem.svh"
    `include "hvl/Sequence/src/AsynchronousFIFOSequence.svh"
    `include "hvl/Sequencer/src/AsynchronousFIFOSequencer.svh"
    `include "hvl/Monitor/src/AsynchronousFIFOWriteMonitor.svh"
    `include "hvl/Monitor/src/AsynchronousFIFOReadMonitor.svh"
    `include "hvl/Driver/src/AsynchronousFIFOWriteDriver.svh"
    `include "hvl/Driver/src/AsynchronousFIFOReadDriver.svh"
    `include "hvl/Agent/src/AsynchronousFIFOWriteAgent.svh"
    `include "hvl/Agent/src/AsynchronousFIFOReadAgent.svh"
    `include "hvl/ScoreBoard/src/AsynchronousFIFOScoreBoard.svh"
    `include "hvl/Environment/src/AsynchronousFIFOEnvironment.svh"
    `include "hvl/Test/src/AsynchronousFIFOTest.svh"

endpackage : AsynchronousFIFOHDL_pkg
