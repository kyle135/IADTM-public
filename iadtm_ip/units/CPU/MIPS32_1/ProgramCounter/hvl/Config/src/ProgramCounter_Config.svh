`ifndef __PROGRAMCOUNTER_CONFIG__SVH
    `define __PROGRAMCOUNTER_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Config
// Description:  UVM Configuration object for ProgramCounter testbench.
//-----------------------------------------------------------------------------
class ProgramCounter_Config extends uvm_object;
    typedef ProgramCounter_Config this_type_t;
    `uvm_object_utils(ProgramCounter_Config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "ProgramCounter";
    parameter integer A   = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(ProgramCounter_SequenceItem) ProgramCounter_Sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Config");
        super.new(name);
    endfunction : new

endclass : ProgramCounter_Config
`endif // __PROGRAMCOUNTER_CONFIG__SVH
