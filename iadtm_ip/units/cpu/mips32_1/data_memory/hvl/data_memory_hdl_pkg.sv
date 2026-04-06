//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the data_memory.
//              Includes all UVM class files in dependency order.
//              The data_memory_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package data_memory_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/data_memory_config.svh"
    `include "sequence_items/src/data_memory_cpu_sequence_item.svh"
    `include "sequence_items/src/data_memory_ahb_sequence_item.svh"
    `include "sequence/src/data_memory_sequence.svh"
    `include "monitor/src/data_memory_cpu_monitor.svh"
    `include "monitor/src/data_memory_ahb_monitor.svh"
    `include "driver/src/data_memory_cpu_driver.svh"
    `include "driver/src/data_memory_ahb_driver.svh"
    `include "agent/src/data_memory_cpu_agent.svh"
    `include "agent/src/data_memory_ahb_agent.svh"
    `include "score_board/src/data_memory_score_board.svh"
    `include "environment/src/data_memory_environment.svh"
    `include "test/src/data_memory_test.svh"

endpackage : data_memory_hdl_pkg
