//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the SynchronousFIFO.
//              Includes all UVM class files in dependency order.
//              The synchronous_fifo_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package synchronous_fifohdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/synchronous_fifo_config.svh"
    `include "hvl/SequenceItems/src/synchronous_fifo_write_sequence_item.svh"
    `include "hvl/SequenceItems/src/synchronous_fifo_read_sequence_item.svh"
    `include "hvl/Sequence/src/synchronous_fifo_sequence.svh"
    `include "hvl/Sequencer/src/synchronous_fifo_sequencer.svh"
    `include "hvl/Monitor/src/synchronous_fifo_write_monitor.svh"
    `include "hvl/Monitor/src/synchronous_fifo_read_monitor.svh"
    `include "hvl/Driver/src/synchronous_fifo_write_driver.svh"
    `include "hvl/Driver/src/synchronous_fifo_read_driver.svh"
    `include "hvl/Agent/src/synchronous_fifo_write_agent.svh"
    `include "hvl/Agent/src/synchronous_fifo_read_agent.svh"
    `include "hvl/ScoreBoard/src/synchronous_fifo_score_board.svh"
    `include "hvl/Environment/src/synchronous_fifo_environment.svh"
    `include "hvl/Test/src/synchronous_fifo_test.svh"

endpackage : synchronous_fifohdl_pkg
