// Author: Kyle D. Gilsdorf
`ifndef __LOGICALCONFIG__SVH
    `define __LOGICALCONFIG__SVH
//-----------------------------------------------------------------------------
// Configuration Object
//-----------------------------------------------------------------------------
class logical_config extends uvm_object;
    typedef logical_config this_type_t;
    `uvm_object_utils(logical_config);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    // We use the module_name to tell us what function we should use to compare
    // against the DUT.
    string    dut = "unknown_module_name";
    // This is a fixed value. Probably need to make this better.
    integer   n   = 32;
    // We need an event so that we cna test combinational logic (no clock).
    uvm_event capture;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new (string name = "logical_config" );
        super.new(name);
        capture = new("capture");
    endfunction : new

endclass : logical_config
`endif // __LOGICALCONFIG__SVH