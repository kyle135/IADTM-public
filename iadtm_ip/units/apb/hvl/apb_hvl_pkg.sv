//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     apb_hvl_pkg
// Description:
//---------------------------------------------------------------------------------------
package apb_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_hdl_pkg::*;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

    // `include "hvl/sequence_items/src/apb_sequence_item.svh"
    // `include "hvl/config/src/apb_config.svh"
    // `include "hvl/sequence/src/apb_sequence.svh"
    // `include "hvl/sequencer/src/apb_sequencer.svh"
    // `include "hvl/monitor/src/apb_monitor.svh"
    // `include "hvl/driver/src/apb_driver.svh"
    // `include "hvl/agent/src/apb_agent.svh"

endpackage : apb_hvl_pkg
