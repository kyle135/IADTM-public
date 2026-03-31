`ifndef __APBMEMORYINTERFACE_CONFIG__SVH
    `define __APBMEMORYINTERFACE_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_config
// Description:  UVM Configuration object for apb_memory_interface testbench.
//-----------------------------------------------------------------------------
class apb_memory_interface_config extends uvm_object;
    typedef apb_memory_interface_config this_type_t;
    `uvm_object_utils(apb_memory_interface_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "apb_memory_interface";
    parameter integer D   = 32;
    parameter integer N   = 1024;
    parameter integer A   = 10;
    parameter integer B   = 4;
    parameter integer O   = 1;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    typedef uvm_sequencer #(apb_memory_interface_sequence_item) apb_memory_interface_sequencer;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_config");
        super.new(name);
    endfunction : new

endclass : apb_memory_interface_config
`endif // __APBMEMORYINTERFACE_CONFIG__SVH
