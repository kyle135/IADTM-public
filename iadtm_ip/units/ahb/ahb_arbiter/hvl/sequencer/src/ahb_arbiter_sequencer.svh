//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Class Name:   ahb_arbiter_sequencer
// Description:  UVM Sequencer for ahb_arbiter. Parameterized by sequence
//               item type. Standard pass-through; no arbitration at this
//               layer (arbitration is the DUT under test).
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_SEQUENCER__SVH
`define __AHB_ARBITER_SEQUENCER__SVH

class ahb_arbiter_sequencer extends uvm_sequencer #(ahb_arbiter_seq_item);
    `uvm_component_utils(ahb_arbiter_sequencer)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

endclass : ahb_arbiter_sequencer

`endif // __AHB_ARBITER_SEQUENCER__SVH
