`ifndef __PROGRAM_COUNTER_CONFIG__SVH
    `define __PROGRAM_COUNTER_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_config
// Description:  UVM Configuration object for program_counter testbench.
//-----------------------------------------------------------------------------
class program_counter_config extends uvm_object;
    typedef program_counter_config this_type_t;
    `uvm_object_utils(program_counter_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "program_counter";
    parameter integer A   = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(program_counter_sequence_item) program_counter_sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_config");
        super.new(name);
    endfunction : new

endclass : program_counter_config
`endif // __PROGRAM_COUNTER_CONFIG__SVH
