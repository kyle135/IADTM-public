//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the multiply IP.
//              Includes all UVM class files in dependency order.
//              The multiply_interface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package multiply_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/multiply_config.svh"
    `include "sequence_items/src/multiply_sequence_item.svh"
    `include "sequence/src/multiply_sequence.svh"
    `include "sequencer/src/multiply_sequencer.svh"
    `include "monitor/src/multiply_monitor.svh"
    `include "driver/src/multiply_driver.svh"
    `include "agent/src/multiply_agent.svh"
    `include "score_board/src/multiply_score_board.svh"
    `include "environment/src/multiply_environment.svh"
    `include "test/src/multiply_test.svh"

endpackage : multiply_hdl_pkg
