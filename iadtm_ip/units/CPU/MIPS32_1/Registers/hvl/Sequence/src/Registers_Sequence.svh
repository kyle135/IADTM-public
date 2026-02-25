//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Sequence
// Description:  UVM Sequence for Registers verification. Includes
//               sub-sequence files for each verification category.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SEQUENCE__SVH
    `define __REGISTERS_SEQUENCE__SVH
class Registers_Sequence extends uvm_sequence #(Registers_SequenceItem);
    typedef Registers_Sequence this_type_t;
    `uvm_object_utils(Registers_Sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Sequence");
        super.new(name);
    endfunction : new

    task body();
    Registers_SequenceItem item;
    begin
        super.body();
        item = Registers_SequenceItem::type_id::create("item");

        `include "Registers_Sequence_GPRWriteRead.svh"
        `include "Registers_Sequence_HiLoWriteRead.svh"
        `include "Registers_Sequence_RegisterZero.svh"
        `include "Registers_Sequence_ByteSelect.svh"
        `include "Registers_Sequence_Pipeline.svh"
        `include "Registers_Sequence_StallFlush.svh"
        `include "Registers_Sequence_Random.svh"
    end
    endtask : body

endclass : Registers_Sequence
`endif // __REGISTERS_SEQUENCE__SVH
