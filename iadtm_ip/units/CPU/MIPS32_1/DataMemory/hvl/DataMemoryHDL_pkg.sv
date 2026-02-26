//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the DataMemory.
//              Includes all UVM class files in dependency order.
//              The DataMemoryInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package DataMemoryHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/DataMemoryConfig.svh"
    `include "hvl/SequenceItems/src/DataMemoryCPUSequenceItem.svh"
    `include "hvl/SequenceItems/src/DataMemoryAHBSequenceItem.svh"
    `include "hvl/Sequence/src/DataMemorySequence.svh"
    `include "hvl/Monitor/src/DataMemoryCPUMonitor.svh"
    `include "hvl/Monitor/src/DataMemoryAHBMonitor.svh"
    `include "hvl/Driver/src/DataMemoryCPUDriver.svh"
    `include "hvl/Driver/src/DataMemoryAHBDriver.svh"
    `include "hvl/Agent/src/DataMemoryCPUAgent.svh"
    `include "hvl/Agent/src/DataMemoryAHBAgent.svh"
    `include "hvl/ScoreBoard/src/DataMemoryScoreBoard.svh"
    `include "hvl/Environment/src/DataMemoryEnvironment.svh"
    `include "hvl/Test/src/DataMemoryTest.svh"

endpackage : DataMemoryHDL_pkg
