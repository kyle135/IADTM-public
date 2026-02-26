`ifndef __FIFOWRITEBUFFERWRITESEQUENCEITEM__SVH
    `define __FIFOWRITEBUFFERWRITESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Upstream write-side sequence item carrying stimulus data
//              (wdata) and DUT status (full) for the FIFO_Write_Buffer TB.
//-----------------------------------------------------------------------------
class FIFOWriteBufferWriteSequenceItem extends uvm_sequence_item;
    typedef FIFOWriteBufferWriteSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [63:0] wdata;

    //-------------------------------------------------------------------------
    // DUT Status (filled by monitor)
    //-------------------------------------------------------------------------
    bit             full;

    `uvm_object_utils_begin(FIFOWriteBufferWriteSequenceItem)
        `uvm_field_int(wdata, UVM_ALL_ON)
        `uvm_field_int(full,  UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FIFOWriteBufferWriteSequenceItem");
        super.new(name);
    endfunction : new

endclass : FIFOWriteBufferWriteSequenceItem
`endif // __FIFOWRITEBUFFERWRITESEQUENCEITEM__SVH
