//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_config.svh
// Description:  UVM Configuration object for coprocessor_0 testbench.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_CONFIG__SVH
    `define __COPROCESSOR_0_CONFIG__SVH
class coprocessor_0_config extends uvm_object;
    typedef coprocessor_0_config this_type_t;
    `uvm_object_utils(coprocessor_0_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "coprocessor_0";
    parameter integer D   = 32;
    parameter integer O   = 5;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_config");
        super.new(name);
    endfunction : new

endclass : coprocessor_0_config
`endif // __COPROCESSOR_0_CONFIG__SVH
