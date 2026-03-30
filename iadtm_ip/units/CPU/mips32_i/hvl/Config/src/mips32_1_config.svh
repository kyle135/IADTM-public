`ifndef __MIPS32_1_CONFIG__SVH
    `define __MIPS32_1_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_config
// Description:  UVM Configuration object for mips32_1 top-level testbench.
//-----------------------------------------------------------------------------
class mips32_1_config extends uvm_object;
    typedef mips32_1_config this_type_t;
    `uvm_object_utils(mips32_1_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "mips32_1";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(mips32_1_sequence_item) mips32_1_sequencer;

    // Reset vector — matches program_counter.sv reset value
    logic [A-1:0] reset_vector = 32'h1FC0_0000;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_config");
        super.new(name);
    endfunction : new

endclass : mips32_1_config
`endif // __MIPS32_1_CONFIG__SVH
