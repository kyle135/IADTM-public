`ifndef __FIFO_SYNCHRONOUS_CONFIG__SVH
    `define __FIFO_SYNCHRONOUS_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the fifo_synchronous UVM
//              environment.
//-----------------------------------------------------------------------------
class fifo_synchronous_config extends uvm_object;
    typedef fifo_synchronous_config this_type_t;
    `uvm_object_utils(fifo_synchronous_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT             = "fifo_synchronous";
    integer   AXD             = 32;
    integer   FIFO_DEPTH      = 16;
    integer   num_write_tests = 200;
    integer   num_read_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_synchronous_config");
        super.new(name);
    endfunction : new

endclass : fifo_synchronous_config
`endif // __FIFO_SYNCHRONOUS_CONFIG__SVH
