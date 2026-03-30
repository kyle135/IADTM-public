//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the fifo_to_axis.
//              Includes all UVM class files in dependency order.
//              The fifo_to_axis_interface (SystemVerilog interface) is
//              compiled as a separate source file — it cannot live inside
//              a package.
//-----------------------------------------------------------------------------
package fifo_to_axishdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/fifo_to_axis_config.svh"
    `include "hvl/SequenceItems/src/fifo_to_axis_write_sequence_item.svh"
    `include "hvl/SequenceItems/src/fifo_to_axis_read_sequence_item.svh"
    `include "hvl/Sequence/src/fifo_to_axis_sequence.svh"
    `include "hvl/Sequencer/src/fifo_to_axis_sequencer.svh"
    `include "hvl/Monitor/src/fifo_to_axis_write_monitor.svh"
    `include "hvl/Monitor/src/fifo_to_axis_read_monitor.svh"
    `include "hvl/Driver/src/fifo_to_axis_write_driver.svh"
    `include "hvl/Driver/src/fifo_to_axis_read_driver.svh"
    `include "hvl/Agent/src/fifo_to_axis_write_agent.svh"
    `include "hvl/Agent/src/fifo_to_axis_read_agent.svh"
    `include "hvl/ScoreBoard/src/fifo_to_axis_score_board.svh"
    `include "hvl/Environment/src/fifo_to_axis_environment.svh"
    `include "hvl/Test/src/fifo_to_axis_test.svh"

endpackage : fifo_to_axishdl_pkg
