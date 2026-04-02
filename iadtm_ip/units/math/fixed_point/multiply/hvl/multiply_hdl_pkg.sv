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

    `include "hvl/Config/src/multiply_config.svh"
    `include "hvl/SequenceItems/src/multiply_sequence_item.svh"
    `include "hvl/Sequence/src/multiply_sequence.svh"
    `include "hvl/Sequencer/src/multiply_sequencer.svh"
    `include "hvl/Monitor/src/multiply_monitor.svh"
    `include "hvl/Driver/src/multiply_driver.svh"
    `include "hvl/Agent/src/multiply_agent.svh"
    `include "hvl/ScoreBoard/src/multiply_score_board.svh"
    `include "hvl/Environment/src/multiply_environment.svh"
    `include "hvl/Test/src/multiply_test.svh"

endpackage : multiply_hdl_pkg
