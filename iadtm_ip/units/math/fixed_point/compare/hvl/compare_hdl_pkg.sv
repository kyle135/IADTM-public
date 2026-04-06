//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the compare IP.
//              Includes all UVM class files in dependency order.
//              The compare_interface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package compare_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/compare_config.svh"
    `include "sequence_items/src/compare_sequence_item.svh"
    `include "sequence/src/compare_sequence.svh"
    `include "sequencer/src/compare_sequencer.svh"
    `include "monitor/src/compare_monitor.svh"
    `include "driver/src/compare_driver.svh"
    `include "agent/src/compare_agent.svh"
    `include "score_board/src/compare_score_board.svh"
    `include "environment/src/compare_environment.svh"
    `include "test/src/compare_test.svh"

endpackage : compare_hdl_pkg
