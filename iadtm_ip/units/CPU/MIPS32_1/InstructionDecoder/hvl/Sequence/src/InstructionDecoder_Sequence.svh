//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  UVM Sequence for InstructionDecoder
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_SEQUENCE__SVH
    `define __INSTRUCTIONDECODER_SEQUENCE__SVH
class InstructionDecoder_Sequence extends uvm_sequence #(InstructionDecoder_SequenceItem);
    typedef InstructionDecoder_Sequence this_type_t;
    `uvm_object_utils(InstructionDecoder_Sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Sequence");
        super.new(name);
    endfunction : new

    task body();
    InstructionDecoder_SequenceItem item;
    begin
        super.body();
        item = InstructionDecoder_SequenceItem::type_id::create("item");

        `include "InstructionDecoder_Sequence_RType.svh"
        `include "InstructionDecoder_Sequence_IType.svh"
        `include "InstructionDecoder_Sequence_JType.svh"
        `include "InstructionDecoder_Sequence_Branch.svh"
        `include "InstructionDecoder_Sequence_Pipeline.svh"
    end
    endtask : body

endclass : InstructionDecoder_Sequence
`endif // __INSTRUCTIONDECODER_SEQUENCE__SVH
