`ifndef __FIXEDPOINTADDSUBTRACTCONFIG__SVH
    `define __FIXEDPOINTADDSUBTRACTCONFIG__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractConfig                                   ║
// ║ Description : Configuration object shared across the UVM environment.       ║
// ║               Contains DUT metadata and the capture event used to           ║
// ║               synchronise the combinational driver → monitor handshake.     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointAddSubtractConfig extends uvm_object;
    typedef FixedPointAddSubtractConfig this_type_t;
    `uvm_object_utils(FixedPointAddSubtractConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "FixedPointAddSubtract";
    integer   D         = 32;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointAddSubtractConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : FixedPointAddSubtractConfig
`endif // __FIXEDPOINTADDSUBTRACTCONFIG__SVH
