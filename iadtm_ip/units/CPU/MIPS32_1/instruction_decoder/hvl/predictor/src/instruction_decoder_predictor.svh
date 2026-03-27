//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_predictor
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_PREDICTOR__SVH
    `define __INSTRUCTION_DECODER_PREDICTOR__SVH
class instruction_decoder_predictor extends uvm_subscriber #(instruction_decoder_sequence_item);
    typedef instruction_decoder_predictor this_type_t;
    `uvm_component_utils(instruction_decoder_predictor);
    uvm_analysis_port #(instruction_decoder_sequence_item) expected_port;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    virtual function void write(instruction_decoder_sequence_item t);
    instruction_decoder_sequence_item item;
    // ...existing code...
    endfunction : write

endclass : instruction_decoder_predictor
`endif // __INSTRUCTION_DECODER_PREDICTOR__SVH
