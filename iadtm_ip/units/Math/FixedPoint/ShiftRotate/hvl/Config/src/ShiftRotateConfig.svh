`ifndef __SHIFTROTATECONFIG__SVH
    `define __SHIFTROTATECONFIG__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateConfig                                             ║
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
class ShiftRotateConfig extends uvm_object;
    typedef ShiftRotateConfig this_type_t;
    `uvm_object_utils(ShiftRotateConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string    DUT       = "ShiftRotate";
    integer   D         = 32;
    integer   S         = 5;
    integer   num_tests = 1000;
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ShiftRotateConfig");
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : ShiftRotateConfig
`endif // __SHIFTROTATECONFIG__SVH
