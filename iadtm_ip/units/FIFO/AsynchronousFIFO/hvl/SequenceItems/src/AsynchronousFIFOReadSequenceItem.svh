`ifndef __ASYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
    `define __ASYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Read-side sequence item for the AsynchronousFIFO testbench.
//              The sequence item is a simple read request; the actual read
//              data (rdat) is captured by the monitor and published to the
//              scoreboard.
//-----------------------------------------------------------------------------
class AsynchronousFIFOReadSequenceItem extends uvm_sequence_item;
    typedef AsynchronousFIFOReadSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [31:0] rdat;
    bit        empty;

    `uvm_object_utils_begin(AsynchronousFIFOReadSequenceItem)
        `uvm_field_int(rdat,  UVM_ALL_ON)
        `uvm_field_int(empty, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "AsynchronousFIFOReadSequenceItem");
        super.new(name);
    endfunction : new

endclass : AsynchronousFIFOReadSequenceItem
`endif // __ASYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
