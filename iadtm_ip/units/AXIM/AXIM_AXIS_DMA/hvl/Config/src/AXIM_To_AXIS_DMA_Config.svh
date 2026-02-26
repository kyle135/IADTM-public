`ifndef __AXIM_TO_AXIS_DMA_CONFIG__SVH
    `define __AXIM_TO_AXIS_DMA_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Config
// Description:  UVM Configuration object for AXIM_To_AXIS_DMA testbench.
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Config extends uvm_object;
    typedef AXIM_To_AXIS_DMA_Config this_type_t;
    `uvm_object_utils(AXIM_To_AXIS_DMA_Config)

    //-------------------------------------------------------------------------
    // Configuration Fields
    //-------------------------------------------------------------------------
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Config");
        super.new(name);
    endfunction : new

endclass : AXIM_To_AXIS_DMA_Config
`endif // __AXIM_TO_AXIS_DMA_CONFIG__SVH
