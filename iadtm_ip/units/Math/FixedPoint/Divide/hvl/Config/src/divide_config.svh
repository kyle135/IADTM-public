`ifndef __DIVIDECONFIG__SVH
    `define __DIVIDECONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the divide UVM environment.
//              Contains DUT metadata and the capture event used to
//              synchronise the combinational driver -> monitor handshake.
//-----------------------------------------------------------------------------
class divide_config extends uvm_object;
    typedef divide_config this_type_t;
    `uvm_object_utils(divide_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "divide";
    integer   D         = 32;
    integer   R         = 64;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "divide_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : divide_config
`endif // __DIVIDECONFIG__SVH
