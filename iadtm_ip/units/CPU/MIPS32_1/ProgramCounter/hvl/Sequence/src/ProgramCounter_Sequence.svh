//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Sequence
// Description:  UVM Sequence for ProgramCounter verification.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_SEQUENCE__SVH
    `define __PROGRAMCOUNTER_SEQUENCE__SVH
class ProgramCounter_Sequence extends uvm_sequence #(ProgramCounter_SequenceItem);
    typedef ProgramCounter_Sequence this_type_t;
    `uvm_object_utils(ProgramCounter_Sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Sequence");
        super.new(name);
    endfunction : new

    task body();
    ProgramCounter_SequenceItem item;
    begin
        super.body();
        item = ProgramCounter_SequenceItem::type_id::create("item");

        `include "ProgramCounter_Sequence_Sequential.svh"
        `include "ProgramCounter_Sequence_Branch.svh"
        `include "ProgramCounter_Sequence_Jump.svh"
        `include "ProgramCounter_Sequence_Random.svh"
    end
    endtask : body

endclass : ProgramCounter_Sequence
`endif // __PROGRAMCOUNTER_SEQUENCE__SVH
