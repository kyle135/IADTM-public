`ifndef __FIFO_READ_BUFFERCONFIG__SVH
    `define __FIFO_READ_BUFFERCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the FIFO_Read_Buffer UVM
//              environment.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferConfig extends uvm_object;
    typedef FIFO_Read_BufferConfig this_type_t;
    `uvm_object_utils(FIFO_Read_BufferConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT             = "FIFO_Read_Buffer";
    integer   AXD             = 32;
    integer   BUFFER_DEPTH    = 4;
    integer   FIFO_DEPTH      = 16;
    integer   num_write_tests = 200;
    integer   num_read_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_Read_BufferConfig");
        super.new(name);
    endfunction : new

endclass : FIFO_Read_BufferConfig
`endif // __FIFO_READ_BUFFERCONFIG__SVH
