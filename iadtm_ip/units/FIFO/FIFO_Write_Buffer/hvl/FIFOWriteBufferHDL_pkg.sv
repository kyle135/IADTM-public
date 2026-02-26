//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the FIFO_Write_Buffer.
//              Includes all UVM class files in dependency order.
//              The FIFOWriteBufferInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package FIFOWriteBufferHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/FIFOWriteBufferConfig.svh"
    `include "hvl/SequenceItems/src/FIFOWriteBufferWriteSequenceItem.svh"
    `include "hvl/SequenceItems/src/FIFOWriteBufferReadSequenceItem.svh"
    `include "hvl/Sequence/src/FIFOWriteBufferSequence.svh"
    `include "hvl/Sequencer/src/FIFOWriteBufferSequencer.svh"
    `include "hvl/Monitor/src/FIFOWriteBufferWriteMonitor.svh"
    `include "hvl/Monitor/src/FIFOWriteBufferReadMonitor.svh"
    `include "hvl/Driver/src/FIFOWriteBufferWriteDriver.svh"
    `include "hvl/Driver/src/FIFOWriteBufferReadDriver.svh"
    `include "hvl/Agent/src/FIFOWriteBufferWriteAgent.svh"
    `include "hvl/Agent/src/FIFOWriteBufferReadAgent.svh"
    `include "hvl/ScoreBoard/src/FIFOWriteBufferScoreBoard.svh"
    `include "hvl/Environment/src/FIFOWriteBufferEnvironment.svh"
    `include "hvl/Test/src/FIFOWriteBufferTest.svh"

endpackage : FIFOWriteBufferHDL_pkg
