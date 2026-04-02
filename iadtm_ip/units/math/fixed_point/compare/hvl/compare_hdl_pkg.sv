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

    `include "hvl/Config/src/compare_config.svh"
    `include "hvl/SequenceItems/src/compare_sequence_item.svh"
    `include "hvl/Sequence/src/compare_sequence.svh"
    `include "hvl/Sequencer/src/compare_sequencer.svh"
    `include "hvl/Monitor/src/compare_monitor.svh"
    `include "hvl/Driver/src/compare_driver.svh"
    `include "hvl/Agent/src/compare_agent.svh"
    `include "hvl/ScoreBoard/src/compare_score_board.svh"
    `include "hvl/Environment/src/compare_environment.svh"
    `include "hvl/Test/src/compare_test.svh"

endpackage : compare_hdl_pkg
