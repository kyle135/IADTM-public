`ifndef __COMPARECONFIG__SVH
    `define __COMPARECONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the compare UVM environment.
//-----------------------------------------------------------------------------
class compare_config extends uvm_object;
    typedef compare_config this_type_t;
    `uvm_object_utils(compare_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "compare";
    integer   D         = 32;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "compare_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : compare_config
`endif // __COMPARECONFIG__SVH
