`ifndef __FIFOTOBRAMREADSEQUENCEITEM__SVH
    `define __FIFOTOBRAMREADSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Read-side sequence item capturing BRAM output transactions
//              (address, data, enables). Populated by the BRAM monitor.
//-----------------------------------------------------------------------------
class fifo_to_bram_read_sequence_item extends uvm_sequence_item;
    typedef fifo_to_bram_read_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // DUT Results (filled by BRAM monitor)
    //-------------------------------------------------------------------------
    bit [31:0] bram_addr;
    bit [31:0] bram_wdata;

    `uvm_object_utils_begin(fifo_to_bram_read_sequence_item)
        `uvm_field_int(bram_addr,  UVM_ALL_ON)
        `uvm_field_int(bram_wdata, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_read_sequence_item");
        super.new(name);
    endfunction : new

endclass : fifo_to_bram_read_sequence_item
`endif // __FIFOTOBRAMREADSEQUENCEITEM__SVH
