`ifndef __COUNTLEADINGCONFIG__SVH
    `define __COUNTLEADINGCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the UVM environment.
//              Contains DUT metadata and the capture event used to
//              synchronise the combinational driver -> monitor handshake.
//-----------------------------------------------------------------------------
class count_leading_config extends uvm_object;
    typedef count_leading_config this_type_t;
    `uvm_object_utils(count_leading_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "count_leading";
    integer   D         = 32;
    integer   S         = 5;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "count_leading_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : count_leading_config
`endif // __COUNTLEADINGCONFIG__SVH
