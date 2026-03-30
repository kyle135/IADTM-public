`ifndef __REGISTERS_CONFIG__SVH
    `define __REGISTERS_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_config
// Description:  UVM Configuration object for registers testbench.
//-----------------------------------------------------------------------------
class registers_config extends uvm_object;
    typedef registers_config this_type_t;
    `uvm_object_utils(registers_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "registers";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(registers_sequence_item) registers_sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_config");
        super.new(name);
    endfunction : new

endclass : registers_config
`endif // __REGISTERS_CONFIG__SVH
