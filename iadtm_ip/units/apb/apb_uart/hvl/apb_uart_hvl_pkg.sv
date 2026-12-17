// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB UART verification package
//---------------------------------------------------------------------------------------
`default_nettype none
package apb_uart_hvl_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import apb_hdl_pkg::*;

    parameter int D = 32;
    parameter int A = 8;
    parameter int O = 1;

    typedef virtual apb_uart_interface #(D, A, O) apb_uart_vif_t;

    `include "apb_uart_seq_item.sv"
    `include "apb_uart_sequences.sv"
    `include "apb_uart_sequencer.sv"
    `include "apb_uart_driver.sv"
    `include "apb_uart_monitor.sv"
    `include "apb_uart_agent.sv"
    `include "apb_uart_env.sv"
    `include "apb_uart_test.sv"

endpackage : apb_uart_hvl_pkg
`default_nettype wire
