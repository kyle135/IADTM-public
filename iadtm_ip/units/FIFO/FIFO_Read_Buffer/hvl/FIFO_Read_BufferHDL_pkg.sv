//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the FIFO_Read_Buffer.
//              Includes all UVM class files in dependency order.
//              The FIFO_Read_BufferInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package FIFO_Read_BufferHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/FIFO_Read_BufferConfig.svh"
    `include "hvl/SequenceItems/src/FIFO_Read_BufferWriteSequenceItem.svh"
    `include "hvl/SequenceItems/src/FIFO_Read_BufferReadSequenceItem.svh"
    `include "hvl/Sequence/src/FIFO_Read_BufferSequence.svh"
    `include "hvl/Sequencer/src/FIFO_Read_BufferSequencer.svh"
    `include "hvl/Monitor/src/FIFO_Read_BufferWriteMonitor.svh"
    `include "hvl/Monitor/src/FIFO_Read_BufferReadMonitor.svh"
    `include "hvl/Driver/src/FIFO_Read_BufferWriteDriver.svh"
    `include "hvl/Driver/src/FIFO_Read_BufferReadDriver.svh"
    `include "hvl/Agent/src/FIFO_Read_BufferWriteAgent.svh"
    `include "hvl/Agent/src/FIFO_Read_BufferReadAgent.svh"
    `include "hvl/ScoreBoard/src/FIFO_Read_BufferScoreBoard.svh"
    `include "hvl/Environment/src/FIFO_Read_BufferEnvironment.svh"
    `include "hvl/Test/src/FIFO_Read_BufferTest.svh"

endpackage : FIFO_Read_BufferHDL_pkg
