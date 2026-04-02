`ifndef __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
    `define __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_config                                  ║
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
class fixed_point_count_leading_config extends uvm_object;
    typedef fixed_point_count_leading_config this_type_t;
    `uvm_object_utils(fixed_point_count_leading_config)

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
    function new(string name = "fixed_point_count_leading_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : fixed_point_count_leading_config
`endif // __FIXEDPOINTCOUNTLEADINGCONFIG__SVH
