//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the fifo_synchronous.
//              Includes all UVM class files in dependency order.
//              The fifo_synchronous_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package fifo_synchronous_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/config/src/fifo_synchronous_config.svh"
    `include "hvl/sequence_items/src/fifo_synchronous_write_sequence_item.svh"
    `include "hvl/sequence_items/src/fifo_synchronous_read_sequence_item.svh"
    `include "hvl/sequence/src/fifo_synchronous_sequence.svh"
    `include "hvl/sequencer/src/fifo_synchronous_sequencer.svh"
    `include "hvl/monitor/src/fifo_synchronous_write_monitor.svh"
    `include "hvl/monitor/src/fifo_synchronous_read_monitor.svh"
    `include "hvl/driver/src/fifo_synchronous_write_driver.svh"
    `include "hvl/driver/src/fifo_synchronous_read_driver.svh"
    `include "hvl/agent/src/fifo_synchronous_write_agent.svh"
    `include "hvl/agent/src/fifo_synchronous_read_agent.svh"
    `include "hvl/score_board/src/fifo_synchronous_score_board.svh"
    `include "hvl/environment/src/fifo_synchronous_environment.svh"
    `include "hvl/test/src/fifo_synchronous_test.svh"

endpackage : fifo_synchronous_hvl_pkg
