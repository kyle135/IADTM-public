//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_sequence
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_SEQUENCE__SVH
    `define __INSTRUCTION_DECODER_SEQUENCE__SVH
class instruction_decoder_sequence extends uvm_sequence #(instruction_decoder_sequence_item);
    typedef instruction_decoder_sequence this_type_t;
    `uvm_object_utils(instruction_decoder_sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_sequence");
        super.new(name);
    endfunction : new

    task body();
    instruction_decoder_sequence_item item;
    begin
        // No super.body(): uvm_sequence_base::body() only prints the
        // "Body definition undefined" warning (VER-040).
        item = instruction_decoder_sequence_item::type_id::create("item");

        `include "instruction_decoder_sequence_r_type.svh"
        `include "instruction_decoder_sequence_i_type.svh"
        `include "instruction_decoder_sequence_j_type.svh"
        `include "instruction_decoder_sequence_branch.svh"
        `include "instruction_decoder_sequence_pipeline.svh"
    end
    endtask : body

endclass : instruction_decoder_sequence
`endif // __INSTRUCTION_DECODER_SEQUENCE__SVH
