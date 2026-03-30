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

    `include "hvl/Config/src/add_config.svh"
    `include "hvl/SequenceItems/src/add_sequence_item.svh"
    `include "hvl/Sequence/src/add_sequence.svh"
    `include "hvl/Sequencer/src/add_sequencer.svh"
    `include "hvl/Monitor/src/add_monitor.svh"
    `include "hvl/Driver/src/add_driver.svh"
    `include "hvl/Agent/src/add_agent.svh"
    `include "hvl/ScoreBoard/src/add_score_board.svh"
    `include "hvl/Environment/src/add_environment.svh"
    `include "hvl/Test/src/add_test.svh"

endpackage : add_hdl_pkg
