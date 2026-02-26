//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the InstructionMemory.
//              Includes all UVM class files in dependency order.
//              The InstructionMemoryInterface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package InstructionMemoryHDL_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/InstructionMemoryConfig.svh"
    `include "hvl/SequenceItems/src/InstructionMemoryCPUSequenceItem.svh"
    `include "hvl/SequenceItems/src/InstructionMemoryAHBSequenceItem.svh"
    `include "hvl/Sequence/src/InstructionMemorySequence.svh"
    `include "hvl/Monitor/src/InstructionMemoryCPUMonitor.svh"
    `include "hvl/Monitor/src/InstructionMemoryAHBMonitor.svh"
    `include "hvl/Driver/src/InstructionMemoryCPUDriver.svh"
    `include "hvl/Driver/src/InstructionMemoryAHBDriver.svh"
    `include "hvl/Agent/src/InstructionMemoryCPUAgent.svh"
    `include "hvl/Agent/src/InstructionMemoryAHBAgent.svh"
    `include "hvl/ScoreBoard/src/InstructionMemoryScoreBoard.svh"
    `include "hvl/Environment/src/InstructionMemoryEnvironment.svh"
    `include "hvl/Test/src/InstructionMemoryTest.svh"

endpackage : InstructionMemoryHDL_pkg
