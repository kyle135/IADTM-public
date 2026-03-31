`ifndef __FIFOTOBRAMCONFIG__SVH
    `define __FIFOTOBRAMCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the fifo_to_bram UVM
//              environment.
//-----------------------------------------------------------------------------
class fifo_to_bram_config extends uvm_object;
    typedef fifo_to_bram_config this_type_t;
    `uvm_object_utils(fifo_to_bram_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT              = "fifo_to_bram";
    integer   A                = 32;
    integer   D                = 32;
    integer   N                = 64;       // Small N for faster simulation
    integer   B                = 4;
    integer   num_write_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_config");
        super.new(name);
    endfunction : new

endclass : fifo_to_bram_config
`endif // __FIFOTOBRAMCONFIG__SVH
