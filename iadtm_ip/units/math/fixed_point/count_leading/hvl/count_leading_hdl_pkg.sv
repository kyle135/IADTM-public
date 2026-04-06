//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the count_leading IP.
//              Includes all UVM class files in dependency order.
//              The count_leading_interface (SystemVerilog interface) is compiled
//              as a separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package count_leading_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/count_leading_config.svh"
    `include "sequence_items/src/count_leading_sequence_item.svh"
    `include "sequence/src/count_leading_sequence.svh"
    `include "sequencer/src/count_leading_sequencer.svh"
    `include "monitor/src/count_leading_monitor.svh"
    `include "driver/src/count_leading_driver.svh"
    `include "agent/src/count_leading_agent.svh"
    `include "score_board/src/count_leading_score_board.svh"
    `include "environment/src/count_leading_environment.svh"
    `include "test/src/count_leading_test.svh"

endpackage : count_leading_hdl_pkg
