//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_sequence
// Description:  UVM Sequence for apb_memory_interface verification.
//               Includes sub-sequences for different test scenarios:
//               WriteRead, ByteStrobe, and Random.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_SEQUENCE__SVH
    `define __APBMEMORYINTERFACE_SEQUENCE__SVH
class apb_memory_interface_sequence extends uvm_sequence #(apb_memory_interface_sequence_item);
    typedef apb_memory_interface_sequence this_type_t;
    `uvm_object_utils(apb_memory_interface_sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 1024;         // Memory depth
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_sequence");
        super.new(name);
    endfunction : new

    task body();
    apb_memory_interface_sequence_item item;
    begin
        super.body();
        item = apb_memory_interface_sequence_item::type_id::create("item");

        `include "hvl/Sequence/src/apb_memory_interface_sequence_write_read.svh"
        `include "hvl/Sequence/src/apb_memory_interface_sequence_byte_strobe.svh"
        `include "hvl/Sequence/src/apb_memory_interface_sequence_random.svh"
    end
    endtask : body

endclass : apb_memory_interface_sequence
`endif // __APBMEMORYINTERFACE_SEQUENCE__SVH
