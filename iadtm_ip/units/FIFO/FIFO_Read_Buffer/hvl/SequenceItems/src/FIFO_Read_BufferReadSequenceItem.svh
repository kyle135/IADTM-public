`ifndef __FIFO_READ_BUFFERREADSEQUENCEITEM__SVH
    `define __FIFO_READ_BUFFERREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Read-side sequence item for the FIFO_Read_Buffer testbench.
//              Captures buffered read data from the DUT output and supports
//              randomized read-enable timing for backpressure testing.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferReadSequenceItem extends uvm_sequence_item;
    typedef FIFO_Read_BufferReadSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [31:0] rdat;
    bit        empty;

    //-------------------------------------------------------------------------
    // Stimulus (driven by driver — controls read timing)
    //-------------------------------------------------------------------------
    rand int unsigned rena_delay;

    constraint c_delay { rena_delay inside {[0:3]}; }

    `uvm_object_utils_begin(FIFO_Read_BufferReadSequenceItem)
        `uvm_field_int(rdat,       UVM_ALL_ON)
        `uvm_field_int(empty,      UVM_ALL_ON)
        `uvm_field_int(rena_delay, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_Read_BufferReadSequenceItem");
        super.new(name);
    endfunction : new

endclass : FIFO_Read_BufferReadSequenceItem
`endif // __FIFO_READ_BUFFERREADSEQUENCEITEM__SVH
