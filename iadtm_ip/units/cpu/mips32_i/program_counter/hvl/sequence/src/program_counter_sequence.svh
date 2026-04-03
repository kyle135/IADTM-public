//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_sequence
// Description:  UVM Sequence for program_counter verification.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SEQUENCE__SVH
    `define __PROGRAM_COUNTER_SEQUENCE__SVH
class program_counter_sequence extends uvm_sequence #(program_counter_sequence_item);
    typedef program_counter_sequence this_type_t;
    `uvm_object_utils(program_counter_sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_sequence");
        super.new(name);
    endfunction : new

    task body();
    program_counter_sequence_item item;
    begin
        super.body();
        item = program_counter_sequence_item::type_id::create("item");

        `include "program_counter_sequence_sequential.svh"
        `include "program_counter_sequence_branch.svh"
        `include "program_counter_sequence_jump.svh"
        `include "program_counter_sequence_random.svh"
    end
    endtask : body

endclass : program_counter_sequence
`endif // __PROGRAM_COUNTER_SEQUENCE__SVH
