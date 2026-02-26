`ifndef __FIFOWRITEBUFFERCONFIG__SVH
    `define __FIFOWRITEBUFFERCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the FIFO_Write_Buffer UVM
//              environment.
//-----------------------------------------------------------------------------
class FIFOWriteBufferConfig extends uvm_object;
    typedef FIFOWriteBufferConfig this_type_t;
    `uvm_object_utils(FIFOWriteBufferConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT              = "FIFO_Write_Buffer";
    integer   AXD              = 64;
    integer   BUFFER_DEPTH     = 4;
    integer   num_write_tests  = 200;
    integer   num_read_tests   = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOWriteBufferConfig");
        super.new(name);
    endfunction : new

endclass : FIFOWriteBufferConfig
`endif // __FIFOWRITEBUFFERCONFIG__SVH
