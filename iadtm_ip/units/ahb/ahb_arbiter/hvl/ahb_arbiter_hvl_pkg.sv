//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_arbiter_hvl_pkg
// Description:  HVL package for ahb_arbiter UVM verification.
//-----------------------------------------------------------------------------
package ahb_arbiter_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import ahb_hdl_pkg::*;
    import ahb_hvl_pkg::*;

    parameter int AHB_ARB_N = 4;
    parameter int AHB_ARB_A = 32;
    parameter int AHB_ARB_D = 32;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    // Include UVM components in dependency order.
    `include "sequence_item/src/ahb_arbiter_seq_item.svh"
    `include "config/src/ahb_arbiter_config.svh"
    `include "sequencer/src/ahb_arbiter_sequencer.svh"
    `include "driver/src/ahb_arbiter_driver.svh"
    `include "monitor/src/ahb_arbiter_monitor.svh"
    `include "predictor/src/ahb_arbiter_predictor.svh"
    `include "score_board/src/ahb_arbiter_score_board.svh"
    `include "agent/src/ahb_arbiter_agent.svh"
    `include "environment/src/ahb_arbiter_environment.svh"
    `include "sequence/src/ahb_arbiter_sequence.svh"
    `include "test/src/ahb_arbiter_test.svh"

endpackage : ahb_arbiter_hvl_pkg
