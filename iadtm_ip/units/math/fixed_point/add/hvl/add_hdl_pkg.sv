//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the adder IP.
//              Includes all UVM class files in dependency order.
//              The add_interface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package add_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/add_config.svh"
    `include "sequence_items/src/add_sequence_item.svh"
    `include "sequence/src/add_sequence.svh"
    `include "sequencer/src/add_sequencer.svh"
    `include "monitor/src/add_monitor.svh"
    `include "driver/src/add_driver.svh"
    `include "agent/src/add_agent.svh"
    `include "score_board/src/add_score_board.svh"
    `include "environment/src/add_environment.svh"
    `include "test/src/add_test.svh"

endpackage : add_hdl_pkg
