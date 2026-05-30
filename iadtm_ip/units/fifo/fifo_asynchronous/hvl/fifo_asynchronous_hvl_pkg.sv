//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the Asynchronous FIFO.
//              Includes all UVM class files in dependency order.
//              The asynchronous_fifo_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package fifo_asynchronous_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/fifo_asynchronous_config.svh"
    `include "sequence_items/src/fifo_asynchronous_write_sequence_item.svh"
    `include "sequence_items/src/fifo_asynchronous_read_sequence_item.svh"
    `include "sequence/src/fifo_asynchronous_sequence.svh"
    `include "sequencer/src/fifo_asynchronous_sequencer.svh"
    `include "monitor/src/fifo_asynchronous_write_monitor.svh"
    `include "monitor/src/fifo_asynchronous_read_monitor.svh"
    `include "driver/src/fifo_asynchronous_write_driver.svh"
    `include "driver/src/fifo_asynchronous_read_driver.svh"
    `include "agent/src/fifo_asynchronous_write_agent.svh"
    `include "agent/src/fifo_asynchronous_read_agent.svh"
    `include "score_board/src/fifo_asynchronous_score_board.svh"
    `include "environment/src/fifo_asynchronous_environment.svh"
    `include "test/src/fifo_asynchronous_test.svh"

endpackage : fifo_asynchronous_hvl_pkg
