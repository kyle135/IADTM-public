`ifndef __AXIM_TO_AXIS_DMA_CONFIG__SVH
    `define __AXIM_TO_AXIS_DMA_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_to_axis_dma_config
// Description:  UVM Configuration object for axim_to_axis_dma testbench.
//-----------------------------------------------------------------------------
class axim_to_axis_dma_config extends uvm_object;
    typedef axim_to_axis_dma_config this_type_t;
    `uvm_object_utils(axim_to_axis_dma_config)

    //-------------------------------------------------------------------------
    // Configuration Fields
    //-------------------------------------------------------------------------
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_to_axis_dma_config");
        super.new(name);
    endfunction : new

endclass : axim_to_axis_dma_config
`endif // __AXIM_TO_AXIS_DMA_CONFIG__SVH
