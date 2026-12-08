`ifndef __ALU_CONFIG__SVH
    `define __ALU_CONFIG__SVH
//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:        Kyle D. Gilsdorf
// Module Name:     alu_config
// Description:     Configuration Object for alu Test
//-------------------------------------------------------------------------------------------------
class alu_config extends uvm_object;
   typedef alu_config this_type_t;
    `uvm_object_utils(alu_config);

    //---------------------------------------------------------------------------------------------
    // Class Parametrs
    //---------------------------------------------------------------------------------------------   
    parameter string  DUT = "alu";      // Name of DUT
    parameter integer D   = 32;         // Data path bit width   

    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    typedef uvm_sequencer #(alu_sequence_item)  alu_sequencer; //
    
    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "alu_config");
        super.new(name);
    endfunction : new
 
 endclass : alu_config
`endif // __ALU_CONFIG__SVH
