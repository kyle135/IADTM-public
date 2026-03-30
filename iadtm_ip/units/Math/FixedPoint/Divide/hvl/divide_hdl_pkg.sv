//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM verification-environment package for the divide IP.
//              Includes all UVM class files in dependency order.
//              The divide_interface (SystemVerilog interface) is compiled as a
//              separate source file — it cannot live inside a package.
//-----------------------------------------------------------------------------
package divide_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/divide_config.svh"
    `include "hvl/SequenceItems/src/divide_sequence_item.svh"
    `include "hvl/Sequence/src/divide_sequence.svh"
    `include "hvl/Sequencer/src/divide_sequencer.svh"
    `include "hvl/Monitor/src/divide_monitor.svh"
    `include "hvl/Driver/src/divide_driver.svh"
    `include "hvl/Agent/src/divide_agent.svh"
    `include "hvl/ScoreBoard/src/divide_score_board.svh"
    `include "hvl/Environment/src/divide_environment.svh"
    `include "hvl/Test/src/divide_test.svh"

endpackage : divide_hdl_pkg
