//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the instruction_memory.
//              Includes all UVM class files in dependency order.
//              The instruction_memory_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package instruction_memory_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/instruction_memory_config.svh"
    `include "hvl/SequenceItems/src/instruction_memory_cpu_sequence_item.svh"
    `include "hvl/SequenceItems/src/instruction_memory_ahb_sequence_item.svh"
    `include "hvl/Sequence/src/instruction_memory_sequence.svh"
    `include "hvl/Monitor/src/instruction_memory_cpu_monitor.svh"
    `include "hvl/Monitor/src/instruction_memory_ahb_monitor.svh"
    `include "hvl/Driver/src/instruction_memory_cpu_driver.svh"
    `include "hvl/Driver/src/instruction_memory_ahb_driver.svh"
    `include "hvl/Agent/src/instruction_memory_cpu_agent.svh"
    `include "hvl/Agent/src/instruction_memory_ahb_agent.svh"
    `include "hvl/ScoreBoard/src/instruction_memory_score_board.svh"
    `include "hvl/Environment/src/instruction_memory_environment.svh"
    `include "hvl/Test/src/instruction_memory_test.svh"

endpackage : instruction_memory_hdl_pkg
