`ifndef __FIFOWRITEBUFFERREADSEQUENCEITEM__SVH
    `define __FIFOWRITEBUFFERREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Downstream read-side sequence item for the FIFO_Write_Buffer
//              testbench. Controls out_fifo_full (backpressure) and captures
//              output data from the DUT.
//-----------------------------------------------------------------------------
class FIFOWriteBufferReadSequenceItem extends uvm_sequence_item;
    typedef FIFOWriteBufferReadSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor on valid output)
    //-------------------------------------------------------------------------
    bit [63:0] wdata;

    //-------------------------------------------------------------------------
    // Stimulus (driven by driver — controls downstream backpressure)
    //-------------------------------------------------------------------------
    rand bit          full;
    rand int unsigned full_delay;

    constraint c_full  { full dist { 0 := 80, 1 := 20 }; }
    constraint c_delay { full_delay inside {[0:3]}; }

    `uvm_object_utils_begin(FIFOWriteBufferReadSequenceItem)
        `uvm_field_int(wdata,      UVM_ALL_ON)
        `uvm_field_int(full,       UVM_ALL_ON)
        `uvm_field_int(full_delay, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FIFOWriteBufferReadSequenceItem");
        super.new(name);
    endfunction : new

endclass : FIFOWriteBufferReadSequenceItem
`endif // __FIFOWRITEBUFFERREADSEQUENCEITEM__SVH
