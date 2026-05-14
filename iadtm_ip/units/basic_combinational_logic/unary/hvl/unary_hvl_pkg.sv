//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Package Name: unary_hvl_pkg
// Description:  UVM package collecting every verification class for the
//               n-bit unary reduction operators.
//-----------------------------------------------------------------------------
package unary_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "config/src/unary_config.svh"
    `include "sequence_items/src/unary_sequence_item.svh"
    `include "sequence/src/unary_sequence.svh"
    `include "sequencer/src/unary_sequencer.svh"
    `include "monitor/src/unary_monitor.svh"
    `include "driver/src/unary_driver.svh"
    `include "agent/src/unary_agent.svh"
    `include "score_board/src/unary_scoreboard.svh"
    `include "environment/src/unary_environment.svh"
    `include "test/src/unary_test.svh"
endpackage : unary_hvl_pkg

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Aggregates config,
//                                   sequence_item, sequence, sequencer,
//                                   driver, monitor, agent, scoreboard,
//                                   environment, and test classes.
//-----------------------------------------------------------------------------
