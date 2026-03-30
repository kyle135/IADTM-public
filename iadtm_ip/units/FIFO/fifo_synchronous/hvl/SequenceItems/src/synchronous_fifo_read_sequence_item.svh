`ifndef __SYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
    `define __SYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Read-side sequence item for the SynchronousFIFO testbench.
//              Captured read data (rdat) is published by the monitor to the
//              scoreboard. rena and rena_delay control backpressure.
//-----------------------------------------------------------------------------
class synchronous_fifo_read_sequence_item extends uvm_sequence_item;
    typedef synchronous_fifo_read_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor on valid read)
    //-------------------------------------------------------------------------
    bit [31:0] rdat;

    //-------------------------------------------------------------------------
    // Stimulus (driven by driver — controls read backpressure)
    //-------------------------------------------------------------------------
    rand bit         rena;
    rand int unsigned rena_delay;

    constraint c_rena  { rena dist { 1 := 80, 0 := 20 }; }
    constraint c_delay { rena_delay inside {[0:3]}; }

    `uvm_object_utils_begin(synchronous_fifo_read_sequence_item)
        `uvm_field_int(rdat,       UVM_ALL_ON)
        `uvm_field_int(rena,       UVM_ALL_ON)
        `uvm_field_int(rena_delay, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "synchronous_fifo_read_sequence_item");
        super.new(name);
    endfunction : new

endclass : synchronous_fifo_read_sequence_item
`endif // __SYNCHRONOUSFIFOREADSEQUENCEITEM__SVH
