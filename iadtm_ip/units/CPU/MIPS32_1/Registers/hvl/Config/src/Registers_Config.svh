`ifndef __REGISTERS_CONFIG__SVH
    `define __REGISTERS_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Config
// Description:  UVM Configuration object for Registers testbench.
//-----------------------------------------------------------------------------
class Registers_Config extends uvm_object;
    typedef Registers_Config this_type_t;
    `uvm_object_utils(Registers_Config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "Registers";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(Registers_SequenceItem) Registers_Sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Config");
        super.new(name);
    endfunction : new

endclass : Registers_Config
`endif // __REGISTERS_CONFIG__SVH
