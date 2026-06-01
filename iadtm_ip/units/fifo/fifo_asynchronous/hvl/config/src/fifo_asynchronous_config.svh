`ifndef __FIFO_ASYNCHRONOUS_CONFIG__SVH
    `define __FIFO_ASYNCHRONOUS_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the AsynchronousFIFO UVM
//              environment.
//-----------------------------------------------------------------------------
class fifo_asynchronous_config extends uvm_object;
    typedef fifo_asynchronous_config this_type_t;
    `uvm_object_utils(fifo_asynchronous_config)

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
    function new(string name = "fifo_asynchronous_config");
        super.new(name);
    endfunction : new

endclass : fifo_asynchronous_config
`endif // __FIFO_ASYNCHRONOUS_CONFIG__SVH
