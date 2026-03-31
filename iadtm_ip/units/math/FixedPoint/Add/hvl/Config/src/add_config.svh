`ifndef __ADDCONFIG__SVH
    `define __ADDCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the UVM environment.
//              Contains DUT metadata and the capture event used to
//              synchronise the combinational driver → monitor handshake.
//-----------------------------------------------------------------------------
class add_config extends uvm_object;
    typedef add_config this_type_t;
    `uvm_object_utils(add_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "add";
    integer   D         = 32;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "add_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : add_config
`endif // __ADDCONFIG__SVH
