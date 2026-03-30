`ifndef __SHIFTROTATECONFIG__SVH
    `define __SHIFTROTATECONFIG__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_config                                             ║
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
class shift_rotate_config extends uvm_object;
    typedef shift_rotate_config this_type_t;
    `uvm_object_utils(shift_rotate_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "shift_rotate";
    integer   D         = 32;
    integer   S         = 5;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "shift_rotate_config");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : shift_rotate_config
`endif // __SHIFTROTATECONFIG__SVH
