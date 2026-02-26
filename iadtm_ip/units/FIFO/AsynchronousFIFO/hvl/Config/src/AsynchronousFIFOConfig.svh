`ifndef __ASYNCHRONOUSFIFOCONFIG__SVH
    `define __ASYNCHRONOUSFIFOCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the AsynchronousFIFO UVM
//              environment.
//-----------------------------------------------------------------------------
class AsynchronousFIFOConfig extends uvm_object;
    typedef AsynchronousFIFOConfig this_type_t;
    `uvm_object_utils(AsynchronousFIFOConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT             = "AsynchronousFIFO";
    integer   D               = 32;
    integer   N               = 16;
    integer   A               = $clog2(16);
    integer   P               = $clog2(16) + 1;
    integer   num_write_tests = 200;
    integer   num_read_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AsynchronousFIFOConfig");
        super.new(name);
    endfunction : new

endclass : AsynchronousFIFOConfig
`endif // __ASYNCHRONOUSFIFOCONFIG__SVH
