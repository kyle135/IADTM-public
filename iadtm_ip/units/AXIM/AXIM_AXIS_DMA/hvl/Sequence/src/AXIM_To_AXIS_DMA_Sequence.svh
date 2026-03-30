`ifndef __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
    `define __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_to_axis_dma_sequence
// Description:  Master UVM Sequence for axim_to_axis_dma testbench.
//               Includes and executes all sub-sequences in order:
//               1. SingleBurst — Basic DMA read functionality
//               2. BackToBack  — Consecutive DMA transfers
//               3. Random      — Fully randomized DMA transfers
//-----------------------------------------------------------------------------
class axim_to_axis_dma_sequence extends uvm_sequence #(axim_to_axis_dma_sequence_item);
    typedef axim_to_axis_dma_sequence this_type_t;
    `uvm_object_utils(axim_to_axis_dma_sequence)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_to_axis_dma_sequence");
        super.new(name);
    endfunction : new

    virtual task body();
        `uvm_info("axim_to_axis_dma_sequence", "Starting DMA test sequences...", UVM_LOW)

        //─── Phase 1: Single Burst Tests ─────────────────────────
        `include "hvl/Sequence/src/axim_to_axis_dma_sequence_single_burst.svh"

        //─── Phase 2: Back-to-Back Transfer Tests ────────────────
        `include "hvl/Sequence/src/axim_to_axis_dma_sequence_back_to_back.svh"

        //─── Phase 3: Random Transfer Tests ──────────────────────
        `include "hvl/Sequence/src/axim_to_axis_dma_sequence_random.svh"

        `uvm_info("axim_to_axis_dma_sequence", "All DMA test sequences completed.", UVM_LOW)
    endtask : body

endclass : axim_to_axis_dma_sequence
`endif // __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
