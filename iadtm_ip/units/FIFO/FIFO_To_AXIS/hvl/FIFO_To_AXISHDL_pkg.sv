//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the FIFO_To_AXIS.
//              Includes all UVM class files in dependency order.
//              The FIFO_To_AXISInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package FIFO_To_AXISHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/FIFO_To_AXISConfig.svh"
    `include "hvl/SequenceItems/src/FIFO_To_AXISWriteSequenceItem.svh"
    `include "hvl/SequenceItems/src/FIFO_To_AXISReadSequenceItem.svh"
    `include "hvl/Sequence/src/FIFO_To_AXISSequence.svh"
    `include "hvl/Sequencer/src/FIFO_To_AXISSequencer.svh"
    `include "hvl/Monitor/src/FIFO_To_AXISWriteMonitor.svh"
    `include "hvl/Monitor/src/FIFO_To_AXISReadMonitor.svh"
    `include "hvl/Driver/src/FIFO_To_AXISWriteDriver.svh"
    `include "hvl/Driver/src/FIFO_To_AXISReadDriver.svh"
    `include "hvl/Agent/src/FIFO_To_AXISWriteAgent.svh"
    `include "hvl/Agent/src/FIFO_To_AXISReadAgent.svh"
    `include "hvl/ScoreBoard/src/FIFO_To_AXISScoreBoard.svh"
    `include "hvl/Environment/src/FIFO_To_AXISEnvironment.svh"
    `include "hvl/Test/src/FIFO_To_AXISTest.svh"

endpackage : FIFO_To_AXISHDL_pkg
