// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB PS/2 controller verification package
//---------------------------------------------------------------------------------------
`default_nettype none
package apb_ps2_controller_hvl_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import apb_hdl_pkg::*;

    parameter int D = 32;
    parameter int A = 8;
    parameter int O = 1;

    typedef virtual apb_ps2_controller_interface #(D, A, O) apb_ps2_vif_t;

    `include "apb_ps2_controller_seq_item.sv"
    `include "apb_ps2_controller_sequencer.sv"
    `include "apb_ps2_controller_driver.sv"
    `include "apb_ps2_controller_monitor.sv"
    `include "apb_ps2_controller_agent.sv"
    `include "apb_ps2_controller_env.sv"
    `include "apb_ps2_controller_sequences.sv"
    `include "apb_ps2_controller_test.sv"

endpackage : apb_ps2_controller_hvl_pkg
`default_nettype wire