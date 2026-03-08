//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  APBMemoryInterface_Sequence
// Description:  UVM Sequence for APBMemoryInterface verification.
//               Includes sub-sequences for different test scenarios:
//               WriteRead, ByteStrobe, and Random.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_SEQUENCE__SVH
    `define __APBMEMORYINTERFACE_SEQUENCE__SVH
class APBMemoryInterface_Sequence extends uvm_sequence #(APBMemoryInterface_SequenceItem);
    typedef APBMemoryInterface_Sequence this_type_t;
    `uvm_object_utils(APBMemoryInterface_Sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 1024;         // Memory depth
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "APBMemoryInterface_Sequence");
        super.new(name);
    endfunction : new

    task body();
    APBMemoryInterface_SequenceItem item;
    begin
        super.body();
        item = APBMemoryInterface_SequenceItem::type_id::create("item");

        `include "hvl/Sequence/src/APBMemoryInterface_Sequence_WriteRead.svh"
        `include "hvl/Sequence/src/APBMemoryInterface_Sequence_ByteStrobe.svh"
        `include "hvl/Sequence/src/APBMemoryInterface_Sequence_Random.svh"
    end
    endtask : body

endclass : APBMemoryInterface_Sequence
`endif // __APBMEMORYINTERFACE_SEQUENCE__SVH
