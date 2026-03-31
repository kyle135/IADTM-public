`ifndef __FIFOTOBRAMWRITESEQUENCEITEM__SVH
    `define __FIFOTOBRAMWRITESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write-side sequence item that models data presented on the
//              FIFO read port (fifo_rdata/fifo_empty). The driver uses this
//              to emulate an upstream FIFO providing data to the DUT.
//-----------------------------------------------------------------------------
class fifo_to_bram_write_sequence_item extends uvm_sequence_item;
    typedef fifo_to_bram_write_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus
    //-------------------------------------------------------------------------
    rand bit [31:0] rdata;

    `uvm_object_utils_begin(fifo_to_bram_write_sequence_item)
        `uvm_field_int(rdata, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_write_sequence_item");
        super.new(name);
    endfunction : new

endclass : fifo_to_bram_write_sequence_item
`endif // __FIFOTOBRAMWRITESEQUENCEITEM__SVH
