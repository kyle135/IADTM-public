`ifndef __MIPS32_1_CONFIG__SVH
    `define __MIPS32_1_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Config
// Description:  UVM Configuration object for MIPS32_1 top-level testbench.
//-----------------------------------------------------------------------------
class MIPS32_1_Config extends uvm_object;
    typedef MIPS32_1_Config this_type_t;
    `uvm_object_utils(MIPS32_1_Config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "MIPS32_1";
    parameter integer D   = 32;
    parameter integer A   = 32;
    parameter integer I   = 16;
    parameter integer T   = 26;
    parameter integer R   = 32;
    parameter integer O   = $clog2(R);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(MIPS32_1_SequenceItem) MIPS32_1_Sequencer;

    // Reset vector — matches ProgramCounter.sv reset value
    logic [A-1:0] reset_vector = 32'h1FC0_0000;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Config");
        super.new(name);
    endfunction : new

endclass : MIPS32_1_Config
`endif // __MIPS32_1_CONFIG__SVH
