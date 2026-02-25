`ifndef __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
    `define __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingConfig                                  ║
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
class FixedPointCountLeadingConfig extends uvm_object;
    typedef FixedPointCountLeadingConfig this_type_t;
    `uvm_object_utils(FixedPointCountLeadingConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "FixedPointCountLeading";
    integer   D         = 32;
    integer   C         = 5;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointCountLeadingConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : FixedPointCountLeadingConfig
`endif // __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
