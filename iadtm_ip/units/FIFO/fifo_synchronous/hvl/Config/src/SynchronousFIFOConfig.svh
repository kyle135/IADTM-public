`ifndef __SYNCHRONOUSFIFOCONFIG__SVH
    `define __SYNCHRONOUSFIFOCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the SynchronousFIFO UVM
//              environment.
//-----------------------------------------------------------------------------
class SynchronousFIFOConfig extends uvm_object;
    typedef SynchronousFIFOConfig this_type_t;
    `uvm_object_utils(SynchronousFIFOConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT             = "SynchronousFIFO";
    integer   AXD             = 32;
    integer   FIFO_DEPTH      = 16;
    integer   num_write_tests = 200;
    integer   num_read_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "SynchronousFIFOConfig");
        super.new(name);
    endfunction : new

endclass : SynchronousFIFOConfig
`endif // __SYNCHRONOUSFIFOCONFIG__SVH
