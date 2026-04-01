`ifndef __FIFO_TO_AXISREADSEQUENCEITEM__SVH
    `define __FIFO_TO_AXISREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Read-side (AXI-Stream) sequence item for the fifo_to_axis
//              testbench. Captured transfer data (tdata) is published by the
//              monitor to the scoreboard.
//-----------------------------------------------------------------------------
class fifo_to_axis_read_sequence_item extends uvm_sequence_item;
    typedef fifo_to_axis_read_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor on handshake)
    //-------------------------------------------------------------------------
    bit [31:0] tdata;

    //-------------------------------------------------------------------------
    // Stimulus (driven by driver — controls backpressure)
    //-------------------------------------------------------------------------
    rand bit         tready;
    rand int unsigned tready_delay;

    constraint c_ready { tready dist { 1 := 80, 0 := 20 }; }
    constraint c_delay { tready_delay inside {[0:3]}; }

    `uvm_object_utils_begin(fifo_to_axis_read_sequence_item)
        `uvm_field_int(tdata,        UVM_ALL_ON)
        `uvm_field_int(tready,       UVM_ALL_ON)
        `uvm_field_int(tready_delay, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_axis_read_sequence_item");
        super.new(name);
    endfunction : new

endclass : fifo_to_axis_read_sequence_item
`endif // __FIFO_TO_AXISREADSEQUENCEITEM__SVH
