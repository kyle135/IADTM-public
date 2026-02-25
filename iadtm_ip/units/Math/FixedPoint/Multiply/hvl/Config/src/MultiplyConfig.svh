`ifndef __MULTIPLYCONFIG__SVH
    `define __MULTIPLYCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the Multiply UVM environment.
//-----------------------------------------------------------------------------
class MultiplyConfig extends uvm_object;
    typedef MultiplyConfig this_type_t;
    `uvm_object_utils(MultiplyConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "Multiply";
    integer   D         = 32;
    integer   R         = 64;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MultiplyConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : MultiplyConfig
`endif // __MULTIPLYCONFIG__SVH
