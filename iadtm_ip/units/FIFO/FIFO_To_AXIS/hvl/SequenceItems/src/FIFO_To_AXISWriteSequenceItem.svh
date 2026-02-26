`ifndef __FIFO_TO_AXISWRITESEQUENCEITEM__SVH
    `define __FIFO_TO_AXISWRITESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write-side sequence item carrying stimulus data (wdat) and
//              DUT status (full) for the FIFO_To_AXIS testbench. Drives
//              data into the upstream AsynchronousFIFO.
//-----------------------------------------------------------------------------
class FIFO_To_AXISWriteSequenceItem extends uvm_sequence_item;
    typedef FIFO_To_AXISWriteSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] wdat;

    //-------------------------------------------------------------------------
    // DUT Status (filled by monitor)
    //-------------------------------------------------------------------------
    bit             full;

    `uvm_object_utils_begin(FIFO_To_AXISWriteSequenceItem)
        `uvm_field_int(wdat, UVM_ALL_ON)
        `uvm_field_int(full, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_To_AXISWriteSequenceItem");
        super.new(name);
    endfunction : new

endclass : FIFO_To_AXISWriteSequenceItem
`endif // __FIFO_TO_AXISWRITESEQUENCEITEM__SVH
