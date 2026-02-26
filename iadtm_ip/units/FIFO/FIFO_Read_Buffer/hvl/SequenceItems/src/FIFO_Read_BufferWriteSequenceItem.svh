`ifndef __FIFO_READ_BUFFERWRITESEQUENCEITEM__SVH
    `define __FIFO_READ_BUFFERWRITESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write-side sequence item carrying stimulus data (wdat) and
//              DUT status (full) for the FIFO_Read_Buffer testbench. Drives
//              data into the upstream SynchronousFIFO.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferWriteSequenceItem extends uvm_sequence_item;
    typedef FIFO_Read_BufferWriteSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] wdat;

    //-------------------------------------------------------------------------
    // DUT Status (filled by monitor)
    //-------------------------------------------------------------------------
    bit             full;

    `uvm_object_utils_begin(FIFO_Read_BufferWriteSequenceItem)
        `uvm_field_int(wdat, UVM_ALL_ON)
        `uvm_field_int(full, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_Read_BufferWriteSequenceItem");
        super.new(name);
    endfunction : new

endclass : FIFO_Read_BufferWriteSequenceItem
`endif // __FIFO_READ_BUFFERWRITESEQUENCEITEM__SVH
