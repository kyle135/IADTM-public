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

    `include "config/src/fixed_point_count_leading_config.svh"
    `include "sequence_items/src/fixed_point_count_leading_sequence_item.svh"
    `include "sequence/src/fixed_point_count_leading_sequence.svh"
    `include "sequencer/src/fixed_point_count_leading_sequencer.svh"
    `include "monitor/src/fixed_point_count_leading_monitor.svh"
    `include "driver/src/fixed_point_count_leading_driver.svh"
    `include "agent/src/fixed_point_count_leading_agent.svh"
    `include "score_board/src/fixed_point_count_leading_score_board.svh"
    `include "environment/src/fixed_point_count_leading_environment.svh"
    `include "test/src/fixed_point_count_leading_test.svh"

endpackage : fixed_point_count_leading_hdl_pkg
