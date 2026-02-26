`ifndef __SYNCHRONOUSFIFOWRITESEQUENCEITEM__SVH
    `define __SYNCHRONOUSFIFOWRITESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write-side sequence item carrying stimulus data (wdat) and
//              DUT status (full) for the SynchronousFIFO testbench.
//-----------------------------------------------------------------------------
class SynchronousFIFOWriteSequenceItem extends uvm_sequence_item;
    typedef SynchronousFIFOWriteSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] wdat;

    //-------------------------------------------------------------------------
    // DUT Status (filled by monitor)
    //-------------------------------------------------------------------------
    bit             full;

    `uvm_object_utils_begin(SynchronousFIFOWriteSequenceItem)
        `uvm_field_int(wdat, UVM_ALL_ON)
        `uvm_field_int(full, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "SynchronousFIFOWriteSequenceItem");
        super.new(name);
    endfunction : new

endclass : SynchronousFIFOWriteSequenceItem
`endif // __SYNCHRONOUSFIFOWRITESEQUENCEITEM__SVH
