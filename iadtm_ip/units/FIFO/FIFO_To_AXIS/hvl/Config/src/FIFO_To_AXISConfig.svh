`ifndef __FIFO_TO_AXISCONFIG__SVH
    `define __FIFO_TO_AXISCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the FIFO_To_AXIS UVM
//              environment.
//-----------------------------------------------------------------------------
class FIFO_To_AXISConfig extends uvm_object;
    typedef FIFO_To_AXISConfig this_type_t;
    `uvm_object_utils(FIFO_To_AXISConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT             = "FIFO_To_AXIS";
    integer   AXD             = 32;
    integer   FIFO_DEPTH      = 16;
    integer   num_write_tests = 200;
    integer   num_read_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_To_AXISConfig");
        super.new(name);
    endfunction : new

endclass : FIFO_To_AXISConfig
`endif // __FIFO_TO_AXISCONFIG__SVH
