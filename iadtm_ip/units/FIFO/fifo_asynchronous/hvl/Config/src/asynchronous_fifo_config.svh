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
class asynchronous_fifo_config extends uvm_object;
    typedef asynchronous_fifo_config this_type_t;
    `uvm_object_utils(asynchronous_fifo_config)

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
    function new(string name = "asynchronous_fifo_config");
        super.new(name);
    endfunction : new

endclass : asynchronous_fifo_config
`endif // __ASYNCHRONOUSFIFOCONFIG__SVH
