`ifndef __DIVIDECONFIG__SVH
    `define __DIVIDECONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the Divide UVM environment.
//              Contains DUT metadata and the capture event used to
//              synchronise the combinational driver -> monitor handshake.
//-----------------------------------------------------------------------------
class DivideConfig extends uvm_object;
    typedef DivideConfig this_type_t;
    `uvm_object_utils(DivideConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "Divide";
    integer   D         = 32;
    integer   R         = 64;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "DivideConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : DivideConfig
`endif // __DIVIDECONFIG__SVH
