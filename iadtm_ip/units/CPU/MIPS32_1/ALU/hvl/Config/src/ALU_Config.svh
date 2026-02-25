`ifndef __ALU_CONFIG__SVH
    `define __ALU_CONFIG__SVH
//-------------------------------------------------------------------------------------------------
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     ALU_Config
// Description:     Configuration Object for ALU Test
//-------------------------------------------------------------------------------------------------
class ALU_Config extends uvm_object;
   typedef ALU_Config this_type_t;
    `uvm_object_utils(ALU_Config);

    //---------------------------------------------------------------------------------------------
    // Class Parametrs
    //---------------------------------------------------------------------------------------------   
    parameter string  DUT = "ALU";      // Name of DUT
    parameter integer D   = 32;         // Data path bit width   

    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    typedef uvm_sequencer #(ALU_SequenceItem)  ALU_Sequencer; //
    
    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "ALU_Config");
        super.new(name);
    endfunction : new
 
 endclass : ALU_Config
`endif // __ALU_CONFIG__SVH
