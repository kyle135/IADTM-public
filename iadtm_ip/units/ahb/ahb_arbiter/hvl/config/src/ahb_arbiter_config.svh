//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_config
// Description:  UVM Configuration object for ahb_arbiter testbench.
//               Holds testbench parameters and virtual interface handle.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_CONFIG__SVH
`define __AHB_ARBITER_CONFIG__SVH

class ahb_arbiter_config extends uvm_object;
    `uvm_object_utils(ahb_arbiter_config)

    //-------------------------------------------------------------------------
    // Virtual interface handle
    //-------------------------------------------------------------------------
    virtual ahb_arbiter_interface #(
        .N ( AHB_ARB_N ),
        .A ( AHB_ARB_A ),
        .D ( AHB_ARB_D )
    ) vif;

    //-------------------------------------------------------------------------
    // Testbench knobs
    //-------------------------------------------------------------------------
    int unsigned num_transfers  = 32;  // Default number of transfers per test
    int unsigned max_wait_states = 4;  // Maximum slave wait cycles

    function new(string name = "ahb_arbiter_config");
        super.new(name);
    endfunction : new

endclass : ahb_arbiter_config

`endif // __AHB_ARBITER_CONFIG__SVH
