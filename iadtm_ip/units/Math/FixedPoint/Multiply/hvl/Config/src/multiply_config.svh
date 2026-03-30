`ifndef __MULTIPLYCONFIG__SVH
    `define __MULTIPLYCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the multiply UVM environment.
//-----------------------------------------------------------------------------
class multiply_config extends uvm_object;
    typedef multiply_config this_type_t;
    `uvm_object_utils(multiply_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "multiply";
    integer   D         = 32;
    integer   R         = 64;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "multiply_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : multiply_config
`endif // __MULTIPLYCONFIG__SVH
