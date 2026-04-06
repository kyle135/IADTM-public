//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the divide IP.
//              Includes all UVM class files in dependency order.
//              The divide_interface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package divide_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/divide_config.svh"
    `include "sequence_items/src/divide_sequence_item.svh"
    `include "sequence/src/divide_sequence.svh"
    `include "sequencer/src/divide_sequencer.svh"
    `include "monitor/src/divide_monitor.svh"
    `include "driver/src/divide_driver.svh"
    `include "agent/src/divide_agent.svh"
    `include "score_board/src/divide_score_board.svh"
    `include "environment/src/divide_environment.svh"
    `include "test/src/divide_test.svh"

endpackage : divide_hdl_pkg
