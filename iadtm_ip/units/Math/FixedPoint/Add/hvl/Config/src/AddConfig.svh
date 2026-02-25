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
class AddConfig extends uvm_object;
    typedef AddConfig this_type_t;
    `uvm_object_utils(AddConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "Add";
    integer   D         = 32;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AddConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : AddConfig
`endif // __ADDCONFIG__SVH
