`ifndef __APBMEMORYINTERFACE_CONFIG__SVH
    `define __APBMEMORYINTERFACE_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  APBMemoryInterface_Config
// Description:  UVM Configuration object for APBMemoryInterface testbench.
//-----------------------------------------------------------------------------
class APBMemoryInterface_Config extends uvm_object;
    typedef APBMemoryInterface_Config this_type_t;
    `uvm_object_utils(APBMemoryInterface_Config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "APBMemoryInterface";
    parameter integer D   = 32;
    parameter integer N   = 1024;
    parameter integer A   = 10;
    parameter integer B   = 4;
    parameter integer O   = 1;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(APBMemoryInterface_SequenceItem) APBMemoryInterface_Sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "APBMemoryInterface_Config");
        super.new(name);
    endfunction : new

endclass : APBMemoryInterface_Config
`endif // __APBMEMORYINTERFACE_CONFIG__SVH
