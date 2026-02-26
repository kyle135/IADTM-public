`ifndef __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
    `define __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Sequence
// Description:  Master UVM Sequence for AXIM_To_AXIS_DMA testbench.
//               Includes and executes all sub-sequences in order:
//               1. SingleBurst — Basic DMA read functionality
//               2. BackToBack  — Consecutive DMA transfers
//               3. Random      — Fully randomized DMA transfers
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Sequence extends uvm_sequence #(AXIM_To_AXIS_DMA_SequenceItem);
    typedef AXIM_To_AXIS_DMA_Sequence this_type_t;
    `uvm_object_utils(AXIM_To_AXIS_DMA_Sequence)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Sequence");
        super.new(name);
    endfunction : new

    virtual task body();
        `uvm_info("AXIM_To_AXIS_DMA_Sequence", "Starting DMA test sequences...", UVM_LOW)

        //─── Phase 1: Single Burst Tests ─────────────────────────
        `include "hvl/Sequence/src/AXIM_To_AXIS_DMA_Sequence_SingleBurst.svh"

        //─── Phase 2: Back-to-Back Transfer Tests ────────────────
        `include "hvl/Sequence/src/AXIM_To_AXIS_DMA_Sequence_BackToBack.svh"

        //─── Phase 3: Random Transfer Tests ──────────────────────
        `include "hvl/Sequence/src/AXIM_To_AXIS_DMA_Sequence_Random.svh"

        `uvm_info("AXIM_To_AXIS_DMA_Sequence", "All DMA test sequences completed.", UVM_LOW)
    endtask : body

endclass : AXIM_To_AXIS_DMA_Sequence
`endif // __AXIM_TO_AXIS_DMA_SEQUENCE__SVH
