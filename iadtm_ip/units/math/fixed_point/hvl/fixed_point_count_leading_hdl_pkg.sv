// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_hdl_pkg                                 ║
// ║ Description : UVM verification-environment package for the                  ║
// ║               fixed_point_count_leading IP. Includes all UVM class files in    ║
// ║               dependency order. The fixed_point_count_leading_interface         ║
// ║               (SystemVerilog interface) is compiled as a separate source    ║
// ║               file — it cannot live inside a package.                       ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
package fixed_point_count_leading_hdl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "hvl/Config/src/fixed_point_count_leading_config.svh"
    `include "hvl/SequenceItems/src/fixed_point_count_leading_sequence_item.svh"
    `include "hvl/Sequence/src/fixed_point_count_leading_sequence.svh"
    `include "hvl/Sequencer/src/fixed_point_count_leading_sequencer.svh"
    `include "hvl/Monitor/src/fixed_point_count_leading_monitor.svh"
    `include "hvl/Driver/src/fixed_point_count_leading_driver.svh"
    `include "hvl/Agent/src/fixed_point_count_leading_agent.svh"
    `include "hvl/ScoreBoard/src/fixed_point_count_leading_score_board.svh"
    `include "hvl/Environment/src/fixed_point_count_leading_environment.svh"
    `include "hvl/Test/src/fixed_point_count_leading_test.svh"

endpackage : fixed_point_count_leading_hdl_pkg
