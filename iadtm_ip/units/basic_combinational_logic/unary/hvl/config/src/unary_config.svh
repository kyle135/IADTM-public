//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Configuration Object
//-----------------------------------------------------------------------------
`ifndef __UNARY_CONFIG_SVH__
    `define __UNARY_CONFIG_SVH__

class unary_config extends uvm_object;
    typedef unary_config this_type_t;
    `uvm_object_utils(unary_config);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    // DUT selects which unary reduction operator the scoreboard will check
    // against. Expected values match the HDL module suffix:
    //   "unary_and", "unary_nand", "unary_or", "unary_nor",
    //   "unary_xor", "unary_xnor", "unary_nxor"
    string    dut = "unknown_module_name";
    // Bit-width of the input vector. Default matches Makefile WIDTH.
    integer   n   = 32;
    // Event used to synchronise driver and monitor for combinational DUTs
    // (there is no clock to align against).
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name = "unary_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : unary_config

`endif // __UNARY_CONFIG_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Carries DUT selector,
//                                   bit-width, and driver/monitor sync event.
//-----------------------------------------------------------------------------
