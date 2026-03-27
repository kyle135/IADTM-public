`ifndef __INSTRUCTION_DECODER_CONFIG__SVH
    `define __INSTRUCTION_DECODER_CONFIG__SVH
//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_config
//----------------------------------------------------------------------------- 
class instruction_decoder_config extends uvm_object;
    typedef instruction_decoder_config this_type_t;
    `uvm_object_utils(instruction_decoder_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "instruction_decoder";
    parameter integer D   = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(instruction_decoder_sequence_item) instruction_decoder_sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_config");
        super.new(name);
    endfunction : new

endclass : instruction_decoder_config
`endif // __INSTRUCTION_DECODER_CONFIG__SVH
