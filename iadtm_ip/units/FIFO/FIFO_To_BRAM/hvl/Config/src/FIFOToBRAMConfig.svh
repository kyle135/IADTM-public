`ifndef __FIFOTOBRAMCONFIG__SVH
    `define __FIFOTOBRAMCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Configuration object shared across the FIFO_To_BRAM UVM
//              environment.
//-----------------------------------------------------------------------------
class FIFOToBRAMConfig extends uvm_object;
    typedef FIFOToBRAMConfig this_type_t;
    `uvm_object_utils(FIFOToBRAMConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT              = "FIFO_To_BRAM";
    integer   A                = 32;
    integer   D                = 32;
    integer   N                = 64;       // Small N for faster simulation
    integer   B                = 4;
    integer   num_write_tests  = 200;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMConfig");
        super.new(name);
    endfunction : new

endclass : FIFOToBRAMConfig
`endif // __FIFOTOBRAMCONFIG__SVH
