`ifndef __COPROCESSOR_1_CONFIG__SVH
    `define __COPROCESSOR_1_CONFIG__SVH
//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_config
// Description:  UVM Configuration object for coprocessor_1 testbench.
//---------------------------------------------------------------------------
class coprocessor_1_config extends uvm_object;
    typedef coprocessor_1_config this_type_t;
    `uvm_object_utils(coprocessor_1_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "coprocessor_1";
    parameter integer D   = 32;
    parameter integer O   = 5;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_config");
        super.new(name);
    endfunction : new

endclass : coprocessor_1_config
`endif // __COPROCESSOR_1_CONFIG__SVH
