`ifndef __AXIM_AXIS_DMA_CONFIG__SVH
    `define __AXIM_AXIS_DMA_CONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2025 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_axis_dma_config
// Description:  UVM Configuration object for axim_axis_dma testbench.
//-----------------------------------------------------------------------------
class axim_axis_dma_config extends uvm_object;
    typedef axim_axis_dma_config this_type_t;
    `uvm_object_utils(axim_axis_dma_config)

    //-------------------------------------------------------------------------
    // Configuration Fields
    //-------------------------------------------------------------------------
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_axis_dma_config");
        super.new(name);
    endfunction : new

endclass : axim_axis_dma_config
`endif // __AXIM_AXIS_DMA_CONFIG__SVH
