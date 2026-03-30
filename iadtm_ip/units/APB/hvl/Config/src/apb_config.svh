`ifndef __APBCONFIG__SVH
    `define __APBCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf
// Module Name: apb_config
// Description: Configuration Object for APB Test
//-----------------------------------------------------------------------------
class apb_config extends uvm_object;
   typedef apb_config this_type_t;
    `uvm_object_utils(apb_config);

    //-------------------------------------------------------------------------
    // Class Parametrs
    //-------------------------------------------------------------------------
    parameter string  DUT = "APB";      // Name of DUT
    parameter integer N   = 32;         // Data path bit width   

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "apb_config");
        super.new(name);
    endfunction : new
 
 endclass : apb_config
`endif // __APBCONFIG__SVH
